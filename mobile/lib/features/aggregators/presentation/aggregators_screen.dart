import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';

class AggregatorsScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialStores;
  final List<Map<String, dynamic>>? initialOrders;

  const AggregatorsScreen({
    super.key,
    this.initialStores,
    this.initialOrders,
  });

  @override
  State<AggregatorsScreen> createState() => _AggregatorsScreenState();
}

class _AggregatorsScreenState extends State<AggregatorsScreen> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  List<Map<String, dynamic>> _stores = [];
  List<Map<String, dynamic>> _orders = [];
  String _providerFilter = 'All'; // All, swiggy, zomato, magicpin
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    if (widget.initialStores != null || widget.initialOrders != null) {
      _stores = widget.initialStores ?? [];
      _orders = widget.initialOrders ?? [];
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    super.dispose();
  }

  void _scheduleRealtimeReload() {
    // Non-resetting coalescing timer so continuous event streams still refresh regularly.
    if (_rtDebounce?.isActive ?? false) return;
    _rtDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_loadAll(silent: true));
    });
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('aggregators_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'aggregator_orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'aggregator_stores',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[AggregatorsScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> storeRows = [];
    List<Map<String, dynamic>> orderRows = [];

    var sOk = false;
    var oOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final sRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('aggregator_stores')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('provider'),
            );
            storeRows = List<Map<String, dynamic>>.from(sRes);
            sOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('aggregator_stores', rid, storeRows)
                  .catchError((Object e) {
                debugPrint('[AggregatorsScreen] stores cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[AggregatorsScreen] stores load error: $e');
          }
        }(),
        () async {
          try {
            final oRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('aggregator_orders')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false)
                  .limit(80),
            );
            orderRows = List<Map<String, dynamic>>.from(oRes);
            oOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('aggregator_orders', rid, orderRows)
                  .catchError((Object e) {
                debugPrint('[AggregatorsScreen] orders cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[AggregatorsScreen] orders load error: $e');
          }
        }(),
      ]);
      if (sOk || oOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!sOk) {
      storeRows = await OfflineSyncManager().loadSnapshot('aggregator_stores', rid);
    }
    if (!oOk) {
      orderRows = await OfflineSyncManager().loadSnapshot('aggregator_orders', rid);
    }

    storeRows = await OfflineSyncManager()
        .mergeWithMirrors('aggregator_stores', rid, storeRows);
    orderRows = await OfflineSyncManager()
        .mergeWithMirrors('aggregator_orders', rid, orderRows);

    if (!mounted) return;
    setState(() {
      _stores = storeRows;
      _orders = orderRows;
      _loading = false;
    });
  }

  Future<void> _toggleStoreOnline(Map<String, dynamic> store) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final nextOpen = !(store['is_store_open'] as bool? ?? true);
    final id = store['id'].toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'is_store_open': nextOpen,
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('aggregator_stores')
            .update({'is_store_open': nextOpen, 'updated_at': nowIso})
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager()
        .upsertLocalMirror('aggregator_stores', rid, {...store, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'aggregator_store',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) {
      setState(() => store['is_store_open'] = nextOpen);
    }
  }

  Future<void> _advanceAggregatorOrder(
    Map<String, dynamic> order,
    String action,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final aggOrderId = order['aggregator_order_id']?.toString() ?? '';
    final linkedOrderId = order['order_id']?.toString();
    final nextChannel = action == 'accept'
        ? 'preparing'
        : (action == 'food_ready' ? 'food_ready' : 'cancelled');
    final nextPos = action == 'accept'
        ? 'preparing'
        : (action == 'food_ready' ? 'ready' : 'cancelled');
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final aggPayload = {
      'id': order['id']?.toString() ?? aggOrderId,
      'restaurant_id': rid,
      'aggregator_order_id': aggOrderId,
      'channel_status': nextChannel,
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('aggregator_orders')
            .update({'channel_status': nextChannel, 'updated_at': nowIso})
            .eq('aggregator_order_id', aggOrderId);
        if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
          await SupabaseConfig.client
              .from('orders')
              .update({'status': nextPos, 'updated_at': nowIso})
              .eq('id', linkedOrderId);
          await SupabaseConfig.client
              .from('kitchen_orders')
              .update({'status': nextPos})
              .eq('order_id', linkedOrderId);
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager()
        .upsertLocalMirror('aggregator_orders', rid, {...order, ...aggPayload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'aggregator_order',
        operation: 'update',
        payload: aggPayload,
      );
    }
    if (mounted) {
      setState(() => order['channel_status'] = nextChannel);
    }
  }

  Future<void> _printAggregatorKot(Map<String, dynamic> order) async {
    final rawItems = order['items'];
    final items = <Map<String, dynamic>>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        if (entry is Map) {
          items.add({
            'name': entry['name'] ?? entry['item_name'] ?? 'Item',
            'quantity': entry['quantity'] ?? entry['qty'] ?? 1,
            'notes': entry['notes'] ?? '',
          });
        }
      }
    }
    final provider = (order['provider'] ?? 'Online').toString().toUpperCase();
    final bytes = ThermalPrinterService().buildKOTBytes(
      tableName: '$provider #${order['display_order_id'] ?? ''}',
      serverName: 'Delivery Hub',
      orderType: 'delivery',
      roundNumber: 1,
      items: items,
    );
    final ok = await ThermalPrinterService().printBuffer(bytes: bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'KOT printed' : 'Connect printer in Settings to print KOT'),
        backgroundColor: ok ? AppColors.success : AppColors.warning,
      ),
    );
  }

  Color _providerColor(String provider) {
    final p = provider.toLowerCase();
    if (p.contains('swiggy')) return const Color(0xFFEA580C);
    if (p.contains('zomato')) return const Color(0xFFDC2626);
    if (p.contains('magicpin')) return const Color(0xFF7C3AED);
    return AppColors.info;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _orders.where((o) {
      if (_providerFilter == 'All') return true;
      return (o['provider'] ?? '')
          .toString()
          .toLowerCase()
          .contains(_providerFilter.toLowerCase());
    }).toList();

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Online Aggregators',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadAll,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          if (_stores.isNotEmpty)
            Container(
              height: 68,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: context.cardColor,
                border: Border(bottom: BorderSide(color: context.borderColor)),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _stores.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, idx) {
                  final s = _stores[idx];
                  final prov = (s['provider'] ?? 'Channel').toString();
                  final isOpen = s['is_store_open'] as bool? ?? true;
                  final accent = _providerColor(prov);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isOpen ? accent : context.borderColor,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          prov.toUpperCase(),
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          value: isOpen,
                          onChanged: (_) => _toggleStoreOnline(s),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['All', 'Swiggy', 'Zomato', 'magicpin'].map((p) {
                  final sel = _providerFilter == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(p),
                      selected: sel,
                      onSelected: (_) => setState(() => _providerFilter = p),
                      selectedColor: AppColors.primary,
                      labelStyle: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: sel ? Colors.white : context.textColor,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No aggregator orders yet.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: context.mutedTextColor,
                          ),
                        ),
                      )
                    : ResponsiveMasonryList<Map<String, dynamic>>(
                        items: filtered,
                        minTileWidth: 330,
                        maxColumns: 3,
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                        itemBuilder: (ctx, order) {
                          final provider = (order['provider'] ?? 'Aggregator').toString();
                          final chStatus =
                              (order['channel_status'] ?? 'placed').toString();
                          final color = _providerColor(provider);
                          final items = order['items'] is List
                              ? (order['items'] as List)
                              : const [];

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ctx.cardColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: ctx.borderColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        provider.toUpperCase(),
                                        style: GoogleFonts.inter(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: color,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '#${order['display_order_id'] ?? order['aggregator_order_id']}',
                                        style: GoogleFonts.poppins(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: ctx.textColor,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Print KOT',
                                      onPressed: () => _printAggregatorKot(order),
                                      icon: const Icon(LucideIcons.printer, size: 17),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${order['customer_name'] ?? 'Guest'} • Status: ${chStatus.toUpperCase()}',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: ctx.mutedTextColor,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${items.length} item(s) • Payout: ${_currency.format(order['net_payout'] ?? order['gross_amount'] ?? 0)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ctx.textColor,
                                  ),
                                ),
                                if (order['rider_name'] != null)
                                  Text(
                                    'Rider: ${order['rider_name']} (${order['rider_status'] ?? 'assigned'})',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      color: AppColors.info,
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    if (chStatus == 'placed' || chStatus == 'acknowledged')
                                      ElevatedButton(
                                        onPressed: () =>
                                            _advanceAggregatorOrder(order, 'accept'),
                                        child: const Text('Accept & Prep'),
                                      ),
                                    if (chStatus == 'preparing')
                                      ElevatedButton(
                                        onPressed: () =>
                                            _advanceAggregatorOrder(order, 'food_ready'),
                                        child: const Text('Mark Ready'),
                                      ),
                                    if (chStatus == 'placed' || chStatus == 'acknowledged')
                                      OutlinedButton(
                                        onPressed: () =>
                                            _advanceAggregatorOrder(order, 'reject'),
                                        child: const Text('Reject'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
