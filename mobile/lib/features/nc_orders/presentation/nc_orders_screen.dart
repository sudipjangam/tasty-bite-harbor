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
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/theme/app_theme.dart';

class NCOrdersScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialOrders;

  const NCOrdersScreen({super.key, this.initialOrders});

  @override
  State<NCOrdersScreen> createState() => _NCOrdersScreenState();
}

class _NCOrdersScreenState extends State<NCOrdersScreen> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  List<Map<String, dynamic>> _orders = [];
  String _period = '30d'; // today, 7d, 30d, all
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    if (widget.initialOrders != null) {
      _orders = widget.initialOrders!;
    } else {
      _loadOrders();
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

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('nc_orders_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) {
              // Non-resetting coalescing timer so continuous streams cannot starve refreshes.
              if (_rtDebounce?.isActive ?? false) return;
              _rtDebounce = Timer(const Duration(milliseconds: 500), () {
                if (mounted) unawaited(_loadOrders(silent: true));
              });
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('[NCOrdersScreen] Realtime note: $e');
    }
  }

  Future<void> _loadOrders({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> rows = [];
    var loadedOk = false;
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('orders')
              .select()
              .eq('restaurant_id', rid)
              .or(
                'order_type.in.(non-chargeable,nc),payment_status.eq.nc,payment_method.eq.nc,nc_reason.not.is.null',
              )
              .order('created_at', ascending: false)
              .limit(200),
        );
        rows = List<Map<String, dynamic>>.from(res);
        loadedOk = true;
        // Dedicated key so NC-limit fetch does not overwrite OrdersScreen cache
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('nc_orders', rid, rows)
              .catchError((Object e) {
            debugPrint('[NCOrdersScreen] snapshot note: $e');
          }),
        );
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[NCOrdersScreen] load error: $e');
        if (SupabaseConfig.isTransientNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    if (!loadedOk) {
      rows = await OfflineSyncManager().loadSnapshot('nc_orders', rid);
      if (rows.isEmpty) {
        rows = await OfflineSyncManager().loadSnapshot('orders', rid);
      }
    }
    rows = await OfflineSyncManager().mergeWithMirrors('orders', rid, rows);

    final ncOnly = rows.where(_isNcOrder).toList();
    if (!mounted) return;
    setState(() {
      _orders = ncOnly;
      _loading = false;
    });
  }

  static bool _isNcOrder(Map<String, dynamic> o) {
    final ot = (o['order_type'] ?? '').toString().toLowerCase();
    final ps = (o['payment_status'] ?? '').toString().toLowerCase();
    final pm = (o['payment_method'] ?? '').toString().toLowerCase();
    final reason = (o['nc_reason'] ?? '').toString().trim();
    return ot == 'non-chargeable' ||
        ot == 'nc' ||
        ps == 'nc' ||
        pm == 'nc' ||
        reason.isNotEmpty;
  }

  double _estimatedOrderValue(Map<String, dynamic> o) {
    final orig = (o['original_subtotal'] as num?)?.toDouble();
    if (orig != null && orig > 0) return orig;
    final items = OrderPayloadHelper.parseOrderItems(o);
    double sum = 0;
    for (final i in items) {
      sum += ((i['price'] as num?)?.toDouble() ?? 0.0) *
          ((i['quantity'] as num?)?.toInt() ?? 1);
    }
    return sum > 0 ? sum : ((o['discount_amount'] as num?)?.toDouble() ?? 0.0);
  }

  List<Map<String, dynamic>> get _filteredOrders {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return _orders.where((o) {
      if (!_isNcOrder(o)) return false;
      if (_period == 'all') return true;
      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
      if (dt == null) return true;
      if (_period == 'today') return !dt.isBefore(todayStart);
      if (_period == '7d') {
        return !dt.isBefore(todayStart.subtract(const Duration(days: 6)));
      }
      return !dt.isBefore(todayStart.subtract(const Duration(days: 29)));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final orders = _filteredOrders;
    final estValue =
        orders.fold<double>(0.0, (sum, o) => sum + _estimatedOrderValue(o));
    final reasonCounts = <String, int>{};
    for (final o in orders) {
      final r = (o['nc_reason']?.toString().trim().isNotEmpty == true)
          ? o['nc_reason'].toString().trim()
          : 'Complimentary';
      reasonCounts[r] = (reasonCounts[r] ?? 0) + 1;
    }

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Non-Chargeable (NC)',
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
            tooltip: 'Print NC Report',
            onPressed: () async {
              final access = AccessController();
              final bytes = ThermalPrinterService().buildDailySummaryReceiptBytes(
                restaurantName: access.restaurantName ?? 'Swadeshi POS',
                title: 'NC ORDERS AUDIT',
                periodLabel: _period.toUpperCase(),
                totalOrders: orders.length,
                ncOrders: orders.length,
                grossSales: estValue,
                discountTotal: estValue,
                netRevenue: 0,
              );
              await ThermalPrinterService().printBuffer(bytes: bytes);
            },
            icon: const Icon(LucideIcons.printer, size: 19),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadOrders,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final p in const [
                    ('today', 'Today'),
                    ('7d', '7 Days'),
                    ('30d', '30 Days'),
                    ('all', 'All Time'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(p.$2),
                        selected: _period == p.$1,
                        onSelected: (_) => setState(() => _period = p.$1),
                        selectedColor: AppColors.primary,
                        labelStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _period == p.$1 ? Colors.white : context.textColor,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: _NcKpi(
                    label: 'NC Orders',
                    value: '${orders.length}',
                    color: AppColors.warning,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _NcKpi(
                    label: 'Est. Retail Value',
                    value: _currency.format(estValue),
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
          ),
          if (reasonCounts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: reasonCounts.entries
                      .map((e) => Chip(label: Text('${e.key}: ${e.value}')))
                      .toList(),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : orders.isEmpty
                    ? Center(
                        child: Text(
                          'No NC orders in selected period.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: context.mutedTextColor,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: orders.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final o = orders[idx];
                          final items = OrderPayloadHelper.parseOrderItems(o);
                          final createdAt = DateTime.tryParse(
                                  o['created_at']?.toString() ?? '')
                              ?.toLocal();
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.cardColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '#${o['order_number'] ?? '--'} • ${o['customer_name'] ?? 'Guest'}',
                                        style: GoogleFonts.poppins(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: context.textColor,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _currency.format(_estimatedOrderValue(o)),
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.warning,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Reason: ${o['nc_reason'] ?? 'Complimentary'}'
                                  '${createdAt != null ? ' • ${DateFormat('dd MMM hh:mm a').format(createdAt)}' : ''}',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                                if (items.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    items
                                        .map((i) => '${i['quantity']}x ${i['name']}')
                                        .join(', '),
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: context.textColor,
                                    ),
                                  ),
                                ],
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

class _NcKpi extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _NcKpi({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
