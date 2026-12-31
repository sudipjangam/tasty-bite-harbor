import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/responsive/responsive_layout.dart';

class DashboardScreen extends StatefulWidget {
  final VoidCallback? onNavigateToPos;
  final VoidCallback? onNavigateToKitchen;
  final VoidCallback? onNavigateToCheckTables;

  const DashboardScreen({
    super.key,
    this.onNavigateToPos,
    this.onNavigateToKitchen,
    this.onNavigateToCheckTables,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _isLoading = false;
  String _chartPeriod = 'today'; // today, yesterday, 7d
  final currencyFormatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  // Dashboard Stats (live from Supabase + offline cache/mirrors)
  double _todayRevenue = 0;
  int _totalOrders = 0;
  int _activeTables = 0;
  int _totalTables = 0;
  int _kitchenPending = 0;

  List<Map<String, dynamic>> _recentOrders = [];
  List<FlSpot> _liveTodaySpots = const [FlSpot(9, 0), FlSpot(23, 0)];
  String? _loadedRestaurantId;

  @override
  void initState() {
    super.initState();
    _loadedRestaurantId = AccessController().restaurantId;
    AccessController().addListener(_handleAccessChanged);
    _loadDashboardData();
  }

  @override
  void dispose() {
    AccessController().removeListener(_handleAccessChanged);
    super.dispose();
  }

  void _handleAccessChanged() {
    if (!mounted) return;
    final nextRid = AccessController().restaurantId;
    if (nextRid != null && nextRid.isNotEmpty && nextRid != _loadedRestaurantId) {
      _loadedRestaurantId = nextRid;
      _loadDashboardData();
    } else {
      setState(() {});
    }
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);

    final restaurantId = AccessController().restaurantId;
    if (restaurantId != null && restaurantId.isNotEmpty) {
      final now = DateTime.now();
      final startTodayUtc =
          DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
      List<Map<String, dynamic>> todayOrders = [];
      List<Map<String, dynamic>> tables = [];
      List<Map<String, dynamic>> tickets = [];

      var ordersOk = false;
      var tablesOk = false;
      var ticketsOk = false;
      Object? firstError;

      if (ConnectivityService().isOnline.value) {

        await Future.wait<void>([
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('orders')
                    .select(
                      'id, order_number, customer_name, status, total, created_at, order_type, source',
                    )
                    .eq('restaurant_id', restaurantId)
                    .gte('created_at', startTodayUtc)
                    .order('created_at', ascending: false),
              );
              todayOrders = List<Map<String, dynamic>>.from(res);
              ordersOk = true;
              // Use dedicated snapshot key so trimmed dashboard rows never overwrite full POS/Orders cache
              unawaited(
                OfflineSyncManager()
                    .saveSnapshot('dashboard_orders', restaurantId, todayOrders)
                    .catchError((Object e) {
                  debugPrint('[DashboardScreen] orders cache note: $e');
                }),
              );
            } catch (e) {
              firstError ??= e;
            }
          }(),
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('restaurant_tables')
                    .select('id, name, status')
                    .eq('restaurant_id', restaurantId),
              );
              tables = List<Map<String, dynamic>>.from(res);
              tablesOk = true;
              unawaited(
                OfflineSyncManager()
                    .saveSnapshot('dashboard_tables', restaurantId, tables)
                    .catchError((Object e) {
                  debugPrint('[DashboardScreen] tables cache note: $e');
                }),
              );
            } catch (e) {
              firstError ??= e;
            }
          }(),
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('kitchen_orders')
                    .select('id, status')
                    .eq('restaurant_id', restaurantId)
                    .inFilter(
                      'status',
                      ['new', 'pending', 'cooking', 'preparing'],
                    ),
              );
              tickets = List<Map<String, dynamic>>.from(res);
              ticketsOk = true;
              unawaited(
                OfflineSyncManager()
                    .saveSnapshot(
                      'dashboard_kitchen_orders',
                      restaurantId,
                      tickets,
                    )
                    .catchError((Object e) {
                  debugPrint('[DashboardScreen] tickets cache note: $e');
                }),
              );
            } catch (e) {
              firstError ??= e;
            }
          }(),
        ]);

        if (ordersOk || tablesOk || ticketsOk) {
          ConnectivityService().reportNetworkSuccess();
        } else if (firstError != null) {
          debugPrint('[DashboardScreen] Supabase fetch fallback: $firstError');
          if (SupabaseConfig.isTransientNetworkError(firstError!)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      // Fall back to cache ONLY when a read failed/ran offline; a successful empty response is authoritative
      await Future.wait<void>([
        () async {
          if (!ordersOk) {
            todayOrders = await OfflineSyncManager()
                .loadSnapshot('dashboard_orders', restaurantId);
            if (todayOrders.isEmpty) {
              todayOrders = await OfflineSyncManager()
                  .loadSnapshot('orders', restaurantId);
            }
          }
          todayOrders = await OfflineSyncManager().mergeWithMirrors(
            'orders',
            restaurantId,
            todayOrders,
          );
        }(),
        () async {
          if (!tablesOk) {
            tables = await OfflineSyncManager()
                .loadSnapshot('dashboard_tables', restaurantId);
            if (tables.isEmpty) {
              tables = await OfflineSyncManager()
                  .loadSnapshot('restaurant_tables', restaurantId);
            }
          }
        }(),
        () async {
          if (!ticketsOk) {
            tickets = await OfflineSyncManager()
                .loadSnapshot('dashboard_kitchen_orders', restaurantId);
            if (tickets.isEmpty) {
              tickets = await OfflineSyncManager()
                  .loadSnapshot('kitchen_orders', restaurantId);
            }
          }
          tickets = await OfflineSyncManager().mergeWithMirrors(
            'kitchen_orders',
            restaurantId,
            tickets,
          );
        }(),
      ]);

      final validRevenueOrders = todayOrders.where((o) {
        final s = (o['status'] ?? '').toString().toLowerCase();
        final type = (o['order_type'] ?? '').toString().toLowerCase();
        return s != 'cancelled' && type != 'nc' && type != 'non-chargeable';
      }).toList();

      final computedTotal = validRevenueOrders.fold<double>(0.0, (acc, item) {
        final t = item['total'];
        return acc +
            ((t is num)
                ? t.toDouble()
                : double.tryParse(t?.toString() ?? '0') ?? 0.0);
      });

      // Build live cumulative hourly curve (9 AM -> 11 PM)
      final sortedAsc = List<Map<String, dynamic>>.from(validRevenueOrders)
        ..sort((a, b) => (a['created_at'] ?? '')
            .toString()
            .compareTo((b['created_at'] ?? '').toString()));
      final spots = <FlSpot>[];
      double running = 0;
      for (final h in [9, 11, 13, 15, 17, 19, 21, 23]) {
        for (final o in sortedAsc) {
          final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')
              ?.toLocal();
          if (dt != null && dt.hour <= h && dt.hour > h - 2) {
            final t = o['total'];
            running += (t is num) ? t.toDouble() : 0.0;
          }
        }
        spots.add(FlSpot(h.toDouble(), running));
      }

      if (mounted) {
        setState(() {
          _recentOrders = todayOrders.take(6).toList();
          _todayRevenue = computedTotal;
          _totalOrders = todayOrders.length;
          _totalTables = tables.length;
          _activeTables = tables
              .where((t) =>
                  (t['status'] ?? '').toString().toLowerCase() == 'occupied')
              .length;
          _kitchenPending = tickets
              .where((k) {
                final st = (k['status'] ?? '').toString().toLowerCase();
                return st == 'new' ||
                    st == 'pending' ||
                    st == 'cooking' ||
                    st == 'preparing';
              })
              .length;
          _liveTodaySpots = spots;
          _isLoading = false;
        });
        return;
      }
    }

    if (_recentOrders.isEmpty && kDebugMode) {
      _todayRevenue = 48250;
      _totalOrders = 128;
      _activeTables = 8;
      _totalTables = 12;
      _kitchenPending = 5;
      _recentOrders = [
        {
          'id': 'TB-2041',
          'customer_name': 'Aarav Patel',
          'order_type': 'dine_in',
          'source': 'T-01',
          'total': 840,
          'status': 'preparing',
          'created_at': DateTime.now()
              .subtract(const Duration(minutes: 6))
              .toIso8601String(),
        },
        {
          'id': 'TB-2040',
          'customer_name': 'Pooja Sharma',
          'order_type': 'dine_in',
          'source': 'T-03',
          'total': 1850,
          'status': 'billed',
          'created_at': DateTime.now()
              .subtract(const Duration(minutes: 18))
              .toIso8601String(),
        },
        {
          'id': 'TB-2039',
          'customer_name': 'Rohan Gupta',
          'order_type': 'takeaway',
          'source': 'Counter #2',
          'total': 620,
          'status': 'ready',
          'created_at': DateTime.now()
              .subtract(const Duration(minutes: 25))
              .toIso8601String(),
        },
      ];
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  List<FlSpot> _getChartSpots() {
    if (_chartPeriod == 'today' && _liveTodaySpots.isNotEmpty) {
      return _liveTodaySpots;
    }
    switch (_chartPeriod) {
      case 'yesterday':
        return const [
          FlSpot(9, 3200),
          FlSpot(11, 7500),
          FlSpot(13, 16800),
          FlSpot(15, 21500),
          FlSpot(17, 26000),
          FlSpot(19, 36200),
          FlSpot(21, 41800),
          FlSpot(23, 44100),
        ];
      case '7d':
        return [
          const FlSpot(1, 38000),
          const FlSpot(2, 42100),
          const FlSpot(3, 40500),
          const FlSpot(4, 49200),
          const FlSpot(5, 54300),
          const FlSpot(6, 61000),
          FlSpot(7, _todayRevenue > 0 ? _todayRevenue : 48250),
        ];
      case 'today':
      default:
        return _liveTodaySpots;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.bgDark : AppColors.bgLight;
    final cardBg = isDark ? AppColors.cardDark : AppColors.cardLight;
    final text = isDark ? AppColors.textDark : AppColors.textLight;
    final textMuted = isDark
        ? AppColors.textMutedDark
        : AppColors.textMutedLight;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadDashboardData,
          color: AppColors.primary,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (_isLoading)
                const SliverToBoxAdapter(
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: AppColors.primary,
                  ),
                ),
              // Hero Greeting Banner (matches React mobile dashboard)
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  padding: const EdgeInsets.fromLTRB(18, 18, 16, 16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF1E3A8A),
                        Color(0xFF2563EB),
                        Color(0xFF4F46E5),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.28),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              LucideIcons.sparkles,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  () {
                                    final h = DateTime.now().hour;
                                    final greet = h < 12
                                        ? 'Good morning'
                                        : (h < 17
                                            ? 'Good afternoon'
                                            : 'Good evening');
                                    final rawName =
                                        (AccessController().serverName ?? '')
                                            .trim();
                                    return rawName.isNotEmpty
                                        ? '$greet, ${rawName.split(' ').first}!'
                                        : '$greet!';
                                  }(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${AccessController().restaurantName ?? 'SwadeshiPOS'} • ${DateFormat('d MMM yyyy').format(DateTime.now())}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.2),
                              ),
                            ),
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: const Icon(
                                LucideIcons.bell,
                                size: 18,
                                color: Colors.white,
                              ),
                              onPressed: () {},
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFF34D399),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Systems Online',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.layoutGrid,
                                  size: 12,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$_activeTables / $_totalTables Tables Active',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Quick Action Buttons
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildQuickActionBtn(
                          title: 'New Order',
                          subtitle: 'Fast POS',
                          icon: LucideIcons.plusCircle,
                          gradient: AppGradients.qsrPos,
                          onTap: widget.onNavigateToPos,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildQuickActionBtn(
                          title: 'View Kitchen',
                          subtitle: '$_kitchenPending Tickets',
                          icon: LucideIcons.chefHat,
                          gradient: AppGradients.kitchen,
                          onTap: widget.onNavigateToKitchen,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildQuickActionBtn(
                          title: 'Check Tables',
                          subtitle: '$_activeTables Active',
                          icon: LucideIcons.grid,
                          gradient: AppGradients.orders,
                          onTap: widget.onNavigateToCheckTables,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Quick Stats Row (Responsive: 2 cols mobile, 4 cols tablet/desktop)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: ResponsiveBreakpoints.gridColumns(
                      MediaQuery.sizeOf(context).width,
                      minTileWidth: 165,
                      minColumns: 2,
                      maxColumns: 4,
                    ),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio:
                        ResponsiveBreakpoints.isMobile(context) ? 1.08 : 1.35,
                  ),
                  delegate: SliverChildListDelegate([
                    _buildStatCard(
                      title: "Today's Revenue",
                      value: currencyFormatter.format(_todayRevenue),
                      trend: '+14.8%',
                      isPositiveTrend: true,
                      icon: LucideIcons.indianRupee,
                      accentColor: AppColors.primary,
                    ),
                    _buildStatCard(
                      title: 'Total Orders',
                      value: '$_totalOrders',
                      trend: '+9.2%',
                      isPositiveTrend: true,
                      icon: LucideIcons.shoppingBag,
                      accentColor: const Color(0xFFF59E0B),
                    ),
                    _buildStatCard(
                      title: 'Active Tables',
                      value: '$_activeTables / $_totalTables',
                      subtitle: _totalTables > 0
                          ? '${((_activeTables / _totalTables) * 100).round()}% Occupancy'
                          : 'No tables',
                      icon: LucideIcons.layoutGrid,
                      accentColor: AppColors.occupied,
                    ),
                    _buildStatCard(
                      title: 'Kitchen Pending',
                      value: '$_kitchenPending Tickets',
                      subtitle: 'Avg Prep: 14 mins',
                      icon: LucideIcons.flame,
                      accentColor: AppColors.destructive,
                    ),
                  ]),
                ),
              ),

              // Live Revenue Line Chart Section
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.03),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Chart Header (Responsive Wrap allows title and period tabs to stack or wrap on narrow viewports)
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Revenue Velocity',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: text,
                                  ),
                                ),
                                Text(
                                  'Sample cumulative earnings',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: textMuted,
                                  ),
                                ),
                              ],
                            ),
                            // Filter Pills
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF131D2E)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildPeriodTab('Today', 'today'),
                                  _buildPeriodTab('Yday', 'yesterday'),
                                  _buildPeriodTab('7D', '7d'),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Line Chart
                        SizedBox(
                          height: 190,
                          child: LineChart(
                            LineChartData(
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                horizontalInterval: 15000,
                                getDrawingHorizontalLine: (value) => FlLine(
                                  color: border.withOpacity(0.6),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                ),
                              ),
                              titlesData: FlTitlesData(
                                show: true,
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 38,
                                    interval: 20000,
                                    getTitlesWidget: (value, meta) {
                                      if (value == 0) return const SizedBox();
                                      return Text(
                                        '${(value / 1000).toInt()}k',
                                        style: GoogleFonts.inter(
                                          color: textMuted,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 26,
                                    getTitlesWidget: (value, meta) {
                                      if (_chartPeriod == '7d') {
                                        const days = [
                                          'Mon',
                                          'Tue',
                                          'Wed',
                                          'Thu',
                                          'Fri',
                                          'Sat',
                                          'Sun',
                                        ];
                                        final idx = (value.toInt() - 1).clamp(
                                          0,
                                          6,
                                        );
                                        return Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            days[idx],
                                            style: GoogleFonts.inter(
                                              color: textMuted,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        );
                                      }

                                      String label = '';
                                      if (value == 9) label = '9 AM';
                                      if (value == 13) label = '1 PM';
                                      if (value == 17) label = '5 PM';
                                      if (value == 21) label = '9 PM';

                                      if (label.isEmpty) {
                                        return const SizedBox();
                                      }

                                      return Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          label,
                                          style: GoogleFonts.inter(
                                            color: textMuted,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              minX: _chartPeriod == '7d' ? 1 : 9,
                              maxX: _chartPeriod == '7d' ? 7 : 23,
                              minY: 0,
                              maxY: _chartPeriod == '7d' ? 65000 : 52000,
                              lineTouchData: LineTouchData(
                                touchTooltipData: LineTouchTooltipData(
                                  getTooltipColor: (_) => cardBg,
                                  getTooltipItems: (touchedSpots) {
                                    return touchedSpots.map((spot) {
                                      return LineTooltipItem(
                                        currencyFormatter.format(spot.y),
                                        GoogleFonts.poppins(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      );
                                    }).toList();
                                  },
                                ),
                              ),
                              lineBarsData: [
                                LineChartBarData(
                                  spots: _getChartSpots(),
                                  isCurved: true,
                                  curveSmoothness: 0.35,
                                  barWidth: 3.2,
                                  color: AppColors.primary,
                                  isStrokeCapRound: true,
                                  dotData: FlDotData(
                                    show: true,
                                    getDotPainter:
                                        (spot, percent, barData, index) {
                                          return FlDotCirclePainter(
                                            radius:
                                                index ==
                                                    barData.spots.length - 1
                                                ? 5
                                                : 0,
                                            color: AppColors.primary,
                                            strokeWidth: 2.5,
                                            strokeColor: Colors.white,
                                          );
                                        },
                                  ),
                                  belowBarData: BarAreaData(
                                    show: true,
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        AppColors.primary.withOpacity(0.28),
                                        AppColors.primary.withOpacity(0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Recent Orders Section Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Recent Orders',
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: text,
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onNavigateToPos,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'View All',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Recent Orders List
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final order = _recentOrders[index];
                    return _buildRecentOrderTile(order);
                  }, childCount: _recentOrders.length),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionBtn({
    required String title,
    required String subtitle,
    required IconData icon,
    required LinearGradient gradient,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: gradient.colors.first.withOpacity(0.3),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: Colors.white.withOpacity(0.85),
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    String? trend,
    bool isPositiveTrend = true,
    String? subtitle,
    required IconData icon,
    required Color accentColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.cardDark : AppColors.cardLight;
    final text = isDark ? AppColors.textDark : AppColors.textLight;
    final textMuted = isDark
        ? AppColors.textMutedDark
        : AppColors.textMutedLight;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: accentColor),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: GoogleFonts.poppins(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: text,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              if (trend != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isPositiveTrend
                            ? LucideIcons.trendingUp
                            : LucideIcons.trendingDown,
                        size: 12,
                        color: isPositiveTrend
                            ? AppColors.available
                            : AppColors.destructive,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '$trend vs yday',
                        maxLines: 1,
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          color: isPositiveTrend
                              ? AppColors.available
                              : AppColors.destructive,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                )
              else if (subtitle != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      color: textMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodTab(String label, String period) {
    final isSelected = _chartPeriod == period;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: () => setState(() => _chartPeriod = period),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? AppColors.cardDark : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 4,
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? AppColors.primary : Colors.grey,
          ),
        ),
      ),
    );
  }

  Widget _buildRecentOrderTile(Map<String, dynamic> order) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.cardDark : AppColors.cardLight;
    final text = isDark ? AppColors.textDark : AppColors.textLight;
    final textMuted = isDark
        ? AppColors.textMutedDark
        : AppColors.textMutedLight;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;

    final status = (order['status'] ?? 'pending').toString().toLowerCase();
    Color statusColor;
    String statusLabel;

    switch (status) {
      case 'completed':
      case 'paid':
        statusColor = AppColors.available;
        statusLabel = 'Completed';
        break;
      case 'preparing':
      case 'cooking':
        statusColor = AppColors.occupied;
        statusLabel = 'Preparing';
        break;
      case 'ready':
      case 'served':
      case 'billed':
        statusColor = AppColors.billed;
        statusLabel = 'Ready / Billed';
        break;
      case 'cancelled':
        statusColor = AppColors.destructive;
        statusLabel = 'Cancelled';
        break;
      default:
        statusColor = AppColors.reserved;
        statusLabel = 'Pending';
    }

    final total = (order['total'] is num)
        ? (order['total'] as num).toDouble()
        : double.tryParse(order['total']?.toString() ?? '0') ?? 0.0;

    final customer = order['customer_name'] ?? 'Walk-in Guest';
    final location = OrderPayloadHelper.resolveOrderLocation(order);
    final rawId = order['id']?.toString() ?? '';
    final orderNum = order['order_number']?.toString().trim();
    final shortId = (orderNum != null && orderNum.isNotEmpty)
        ? '#$orderNum'
        : (rawId.length > 8 ? '#${rawId.substring(0, 8)}' : '#$rawId');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              order['order_type'] == 'takeaway'
                  ? LucideIcons.shoppingBag
                  : LucideIcons.utensils,
              size: 18,
              color: statusColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        shortId,
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: text,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('•', style: TextStyle(color: textMuted)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        location,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: textMuted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  customer,
                  style: GoogleFonts.inter(fontSize: 12.5, color: textMuted),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                currencyFormatter.format(total),
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: text,
                ),
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusLabel,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
