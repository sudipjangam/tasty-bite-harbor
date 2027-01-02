import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';

class FranchiseScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialOutlets;

  const FranchiseScreen({super.key, this.initialOutlets});

  @override
  State<FranchiseScreen> createState() => _FranchiseScreenState();
}

class _FranchiseScreenState extends State<FranchiseScreen> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  List<Map<String, dynamic>> _outlets = [];
  Map<String, double> _todayRevenueByOutlet = {};
  bool _loading = false;
  RealtimeChannel? _channel;
  Timer? _rtDebounce;

  @override
  void initState() {
    super.initState();
    if (widget.initialOutlets != null) {
      _outlets = widget.initialOutlets!;
    } else {
      _loadOutlets();
      _subscribeRealtime();
    }
  }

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
          .channel('franchise_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'restaurants',
            callback: (_) {
              _rtDebounce?.cancel();
              _rtDebounce = Timer(const Duration(milliseconds: 1200), () {
                if (mounted) unawaited(_loadOutlets(silent: true));
              });
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('[FranchiseScreen] Realtime note: $e');
    }
  }

  Future<void> _loadOutlets({bool silent = false}) async {
    final access = AccessController();
    final uid = access.userId;
    final rid = access.restaurantId ?? 'default';
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> rows = [];
    final revMap = <String, double>{};

    if (ConnectivityService().isOnline.value && uid != null && uid.isNotEmpty) {
      try {
        final idsRes = await SupabaseConfig.runRead(
          () => SupabaseConfig.client.rpc(
            'get_user_accessible_restaurants',
            params: {'p_user_id': uid},
          ),
        );
        final ids = idsRes is List
            ? idsRes.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
            : <String>[];

        if (ids.isNotEmpty) {
          final now = DateTime.now();
          final dayStart = DateTime(now.year, now.month, now.day)
              .toUtc()
              .toIso8601String();
          final restFuture = SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurants')
                .select('id, name, address, city, phone, gstin')
                .inFilter('id', ids)
                .order('name'),
          );
          Future<void> loadRevenues() async {
            try {
              final rpcRes = await SupabaseConfig.runRead(
                () => SupabaseConfig.client.rpc(
                  'get_franchise_today_revenue',
                  params: {
                    'p_restaurant_ids': ids,
                    'p_start_utc': dayStart,
                  },
                ),
              );
              if (rpcRes is List) {
                for (final r in rpcRes) {
                  if (r is Map) {
                    final oid = r['restaurant_id']?.toString() ?? '';
                    if (oid.isNotEmpty) {
                      revMap[oid] = (r['today_revenue'] as num?)?.toDouble() ??
                          double.tryParse('${r['today_revenue']}') ??
                          0.0;
                    }
                  }
                }
                return;
              }
            } catch (rpcErr) {
              final msg = rpcErr.toString().toLowerCase();
              final missingRpc = msg.contains('pgrst202') ||
                  msg.contains('42883') ||
                  msg.contains('could not find the function') ||
                  msg.contains('does not exist');
              if (!missingRpc) {
                debugPrint('[FranchiseScreen] revenue rpc note: $rpcErr');
                return;
              }
            }
            try {
              final revRows = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('orders')
                    .select('restaurant_id, total, status')
                    .inFilter('restaurant_id', ids)
                    .gte('created_at', dayStart),
              );
              for (final o in List<Map<String, dynamic>>.from(revRows)) {
                final st = (o['status'] ?? '').toString().toLowerCase();
                if (st == 'cancelled' || st == 'deleted') continue;
                final oid = o['restaurant_id']?.toString() ?? '';
                revMap[oid] = (revMap[oid] ?? 0.0) +
                    ((o['total'] as num?)?.toDouble() ?? 0.0);
              }
            } catch (e) {
              debugPrint('[FranchiseScreen] revenue query note: $e');
            }
          }

          final results = await Future.wait<dynamic>([
            restFuture,
            loadRevenues(),
          ]);
          rows = List<Map<String, dynamic>>.from(results[0] as List);
        } else if (rid != 'default') {
          final single = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurants')
                .select('id, name, address, city, phone, gstin')
                .eq('id', rid),
          );
          rows = List<Map<String, dynamic>>.from(single);
        }

        unawaited(
          OfflineSyncManager().saveSnapshot('franchise_outlets', rid, rows),
        );
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[FranchiseScreen] fetch note: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot('franchise_outlets', rid);
    }

    if (!mounted) return;
    setState(() {
      _outlets = rows;
      _todayRevenueByOutlet = revMap;
      _loading = false;
    });
  }

  Future<void> _selectOutlet(Map<String, dynamic> outlet) async {
    final id = outlet['id']?.toString() ?? '';
    final name = outlet['name']?.toString() ?? 'Outlet';
    if (id.isEmpty) return;

    await AccessController().switchRestaurant(id, restaurantName: name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Switched active outlet to $name'),
        backgroundColor: AppColors.success,
      ),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final activeId = AccessController().restaurantId;

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Franchise & Outlets',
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
            onPressed: _loadOutlets,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _outlets.isEmpty
                    ? Center(
                        child: Text(
                          'No accessible outlets found.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: context.mutedTextColor,
                          ),
                        ),
                      )
                    : ResponsiveMasonryList<Map<String, dynamic>>(
                        items: _outlets,
                        minTileWidth: 320,
                        maxColumns: 3,
                        padding: const EdgeInsets.all(12),
                        itemBuilder: (ctx, outlet) {
                          final id = outlet['id']?.toString() ?? '';
                          final isCurrent = id == activeId;
                          final rev = _todayRevenueByOutlet[id] ?? 0.0;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ctx.cardColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isCurrent
                                    ? AppColors.primary
                                    : ctx.borderColor,
                                width: isCurrent ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(LucideIcons.building2,
                                        size: 18, color: AppColors.primary),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        outlet['name']?.toString() ?? 'Outlet',
                                        style: GoogleFonts.poppins(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: ctx.textColor,
                                        ),
                                      ),
                                    ),
                                    if (isCurrent)
                                      Chip(
                                        label: const Text('ACTIVE'),
                                        backgroundColor: AppColors.success
                                            .withValues(alpha: 0.14),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    outlet['address']?.toString() ?? '',
                                    outlet['city']?.toString() ?? '',
                                  ].where((s) => s.isNotEmpty).join(', '),
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: ctx.mutedTextColor,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Today: ${_currency.format(rev)}',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.success,
                                      ),
                                    ),
                                    if (!isCurrent)
                                      ElevatedButton(
                                        onPressed: () => _selectOutlet(outlet),
                                        child: const Text('Switch Outlet'),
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
