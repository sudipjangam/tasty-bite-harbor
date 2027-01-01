import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart';
import '../data/analytics_models.dart';
import '../data/analytics_service.dart';

class AnalyticsScreen extends StatefulWidget {
  final AnalyticsBundle? initialBundle;
  final DateTime? clockNow;

  const AnalyticsScreen({
    super.key,
    this.initialBundle,
    this.clockNow,
  });

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  final _service = AnalyticsService();
  AnalyticsRange _range = AnalyticsRange.d30;
  int _activeTab = 0; // 0: Overview, 1: Sales, 2: Stands, 3: Forecast
  int _forecastDays = 14;
  bool _loading = false;
  String? _loadedRid;
  int _requestSeq = 0;
  AnalyticsBundle? _bundle;

  static const _sliceColors = [
    Color(0xFF1E3A8A),
    Color(0xFFEA580C),
    Color(0xFF059669),
    Color(0xFF1D4ED8),
    Color(0xFFD97706),
    Color(0xFF64748B),
  ];

  @override
  void initState() {
    super.initState();
    AccessController().addListener(_handleAccessChange);
    if (widget.initialBundle != null) {
      _bundle = widget.initialBundle;
      _loadedRid = AccessController().restaurantId;
    } else {
      _loadBundle();
    }
  }

  @override
  void dispose() {
    AccessController().removeListener(_handleAccessChange);
    super.dispose();
  }

  void _handleAccessChange() {
    final rid = AccessController().restaurantId;
    if (rid != _loadedRid && widget.initialBundle == null) {
      if (!mounted) return;
      setState(() {
        _bundle = null;
        _loadedRid = rid;
      });
      _loadBundle();
    }
  }

  Future<void> _loadBundle() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final reqSeq = ++_requestSeq;
    final reqRange = _range;
    setState(() {
      _loading = true;
      _loadedRid = rid;
    });
    try {
      final bundle = await _service.loadBundle(
        restaurantId: rid,
        range: reqRange,
        clockNow: widget.clockNow,
      );
      if (!mounted ||
          reqSeq != _requestSeq ||
          _range != reqRange ||
          AccessController().restaurantId != rid) {
        return;
      }
      setState(() {
        _bundle = bundle;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || reqSeq != _requestSeq || _range != reqRange) return;
      setState(() {
        _loading = false;
        _bundle = AnalyticsBundle(
          orders: _bundle?.orders ?? const [],
          roomOrders: _bundle?.roomOrders ?? const [],
          prevOrders: _bundle?.prevOrders ?? const [],
          prevRoomOrders: _bundle?.prevRoomOrders ?? const [],
          roomBillings: _bundle?.roomBillings ?? const [],
          prevRoomBillings: _bundle?.prevRoomBillings ?? const [],
          menuItems: _bundle?.menuItems ?? const [],
          qrStands: _bundle?.qrStands ?? const [],
          venueEvents: _bundle?.venueEvents ?? const [],
          totalCustomersInDb: _bundle?.totalCustomersInDb ?? 0,
          warning: 'Refresh failed: $e',
        );
      });
    }
  }

  Future<void> _copyCsv(AnalyticsSnapshot snap) async {
    final csv = buildAnalyticsCsv(snap, _range);
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: SwadeshiFinColors.navy,
        content: Text('Copied ${_range.label} Analytics CSV to clipboard'),
      ),
    );
  }

  DateTime? _effectiveClock(AnalyticsBundle bundle) {
    if (bundle.isOfflineSnapshot && bundle.reportingDateIso != null) {
      final parsed = DateTime.tryParse(bundle.reportingDateIso!);
      if (parsed != null) return parsed;
    }
    return widget.clockNow;
  }

  @override
  Widget build(BuildContext context) {
    final bundleReady = _bundle != null;
    final bundle = _bundle ??
        const AnalyticsBundle(
          orders: [],
          roomOrders: [],
          prevOrders: [],
          roomBillings: [],
          prevRoomBillings: [],
          menuItems: [],
          qrStands: [],
          venueEvents: [],
          totalCustomersInDb: 0,
        );
    final snap = computeAnalyticsSnapshot(
      orders: bundle.orders,
      roomOrders: bundle.roomOrders,
      prevOrders: bundle.prevOrders,
      prevRoomOrders: bundle.prevRoomOrders,
      roomBillings: bundle.roomBillings,
      prevRoomBillings: bundle.prevRoomBillings,
      menuItems: bundle.menuItems,
      qrStands: bundle.qrStands,
      venueEvents: bundle.venueEvents,
      totalCustomersInDb: bundle.totalCustomersInDb,
      range: _range,
      clockNow: _effectiveClock(bundle),
    );
    final restName = AccessController().restaurantName ?? 'Outlet';

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const OfflineStatusBanner(),
            // Swadeshi Navy Top Header + Unified Range Selector
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0F2547),
                    Color(0xFF1E3A8A),
                    Color(0xFF1D4ED8),
                  ],
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      if (Navigator.canPop(context))
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(LucideIcons.arrowLeft, color: Colors.white, size: 20),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    'Analytics',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.poppins(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: SwadeshiFinColors.orange,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      restName.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${_range.label} insights • Live DB metrics',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.78),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: bundleReady ? () => _copyCsv(snap) : null,
                        borderRadius: BorderRadius.circular(10),
                        child: Opacity(
                          opacity: bundleReady ? 1 : 0.5,
                          child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.download, size: 13, color: Colors.white),
                              const SizedBox(width: 4),
                              Text(
                                'Export',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: AnalyticsRange.values.map((r) {
                      final active = r == _range;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: InkWell(
                            onTap: () {
                              if (_range == r) return;
                              setState(() {
                                _range = r;
                                // Clear previous range bundle so stale metrics cannot render/export under the new label.
                                if (widget.initialBundle == null) _bundle = null;
                              });
                              if (widget.initialBundle == null) _loadBundle();
                            },
                            borderRadius: BorderRadius.circular(9),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              decoration: BoxDecoration(
                                color: active
                                    ? SwadeshiFinColors.orange
                                    : Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                r.label,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),

            // Equal-width 4-Tab Bar (guaranteed zero overflow on 360px phones)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: context.cardColor,
                border: Border(bottom: BorderSide(color: context.borderColor)),
              ),
              child: Row(
                children: [
                  _tabItem(0, 'Overview', LucideIcons.layoutGrid),
                  _tabItem(1, 'Sales', LucideIcons.barChart3),
                  _tabItem(2, 'Stands', LucideIcons.qrCode),
                  _tabItem(3, 'Forecast', LucideIcons.sparkles),
                ],
              ),
            ),

            // Body
            Expanded(
              child: _loading && _bundle == null
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: widget.initialBundle == null ? _loadBundle : () async {},
                      child: ListView(
                        padding: const EdgeInsets.all(12),
                        children: [
                          if (bundle.warning != null)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: SwadeshiFinColors.amber.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.alertTriangle, size: 15, color: SwadeshiFinColors.amber),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      bundle.warning!,
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: context.textColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_activeTab == 0) _buildOverview(context, snap),
                          if (_activeTab == 1) _buildSales(context, snap),
                          if (_activeTab == 2) _buildStands(context, snap),
                          if (_activeTab == 3) _buildForecast(context, snap),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabItem(int index, String label, IconData icon) {
    final active = _activeTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = index),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF0F2547) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? Colors.white : context.mutedTextColor,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _deltaLabel(double current, double? previous) {
    if (previous == null || previous <= 0) return 'No prior period';
    final pct = ((current - previous) / previous) * 100;
    final sign = pct >= 0 ? '+' : '';
    return '$sign${pct.toStringAsFixed(1)}% vs prev';
  }

  Widget _kpiCard({
    required String label,
    required String value,
    required String sub,
    required List<Color> gradient,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradient,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: gradient.first.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.9)),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.82),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverview(BuildContext context, AnalyticsSnapshot snap) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                label: 'Revenue',
                value: fmtInr(snap.totalRevenue),
                sub: _deltaLabel(snap.totalRevenue, snap.prevRevenue),
                gradient: const [Color(0xFF0F2547), Color(0xFF1D4ED8)],
                icon: LucideIcons.indianRupee,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _kpiCard(
                label: 'Orders',
                value: '${snap.totalOrders}',
                sub: '${snap.ordersToday} today',
                gradient: const [Color(0xFF1E3A8A), Color(0xFF0284C7)],
                icon: LucideIcons.shoppingBag,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                label: 'Customers',
                value: '${snap.uniqueCustomers}',
                sub: '${snap.totalCustomersInDb} in CRM',
                gradient: const [Color(0xFF065F46), Color(0xFF10B981)],
                icon: LucideIcons.users,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _kpiCard(
                label: 'Avg Order',
                value: fmtInr(snap.avgOrderValue),
                sub: _deltaLabel(snap.avgOrderValue, snap.prevAov),
                gradient: const [Color(0xFFC2410C), Color(0xFFF97316)],
                icon: LucideIcons.trendingUp,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Revenue Trend Chart
        _sectionCard(
          context,
          title: 'Revenue Trend',
          trailing: _range.label,
          child: SizedBox(
            height: 170,
            child: snap.dailyTrend.isEmpty
                ? _emptyBox(context, 'No settled sales in ${_range.label}')
                : LineChart(
                    LineChartData(
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: context.borderColor,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            getTitlesWidget: (v, _) => Text(
                              v >= 1000 ? '${(v / 1000).toStringAsFixed(0)}k' : v.toStringAsFixed(0),
                              style: GoogleFonts.inter(fontSize: 9.5, color: context.mutedTextColor),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            interval: (snap.dailyTrend.length / 4).ceilToDouble().clamp(1, 100),
                            getTitlesWidget: (v, _) {
                              final idx = v.toInt();
                              if (idx < 0 || idx >= snap.dailyTrend.length) return const SizedBox.shrink();
                              return Text(
                                DateFormat('d MMM').format(snap.dailyTrend[idx].date),
                                style: GoogleFonts.inter(fontSize: 9.5, color: context.mutedTextColor),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          isCurved: true,
                          color: const Color(0xFF1E3A8A),
                          barWidth: 2.8,
                          spots: [
                            for (int i = 0; i < snap.dailyTrend.length; i++)
                              FlSpot(i.toDouble(), snap.dailyTrend[i].revenue),
                          ],
                          belowBarData: BarAreaData(
                            show: true,
                            color: const Color(0xFF1E3A8A).withValues(alpha: 0.12),
                          ),
                          dotData: FlDotData(show: snap.dailyTrend.length <= 12),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),

        // Payment Mode Mix
        _sectionCard(
          context,
          title: 'Payment Mode Mix',
          child: snap.paymentMix.isEmpty
              ? _emptyBox(context, 'No settled payments yet', height: 90)
              : Row(
                  children: [
                    SizedBox(
                      width: 112,
                      height: 112,
                      child: PieChart(
                        PieChartData(
                          centerSpaceRadius: 28,
                          sectionsSpace: 2,
                          sections: [
                            for (int i = 0; i < snap.paymentMix.length; i++)
                              PieChartSectionData(
                                value: snap.paymentMix[i].amount,
                                color: _sliceColors[i % _sliceColors.length],
                                radius: 26,
                                title: '',
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: [
                          for (int i = 0; i < snap.paymentMix.length; i++)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: _sliceColors[i % _sliceColors.length],
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      snap.paymentMix[i].label,
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: context.textColor,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${snap.paymentMix[i].percentage.toStringAsFixed(0)}%',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: context.textColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSales(BuildContext context, AnalyticsSnapshot snap) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionCard(
          context,
          title: 'Channel Breakdown',
          trailing: fmtInr(snap.totalRevenue),
          child: snap.channelMix.isEmpty
              ? _emptyBox(context, 'No channel sales yet', height: 80)
              : Column(
                  children: [
                    for (int i = 0; i < snap.channelMix.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${snap.channelMix[i].label} (${snap.channelMix[i].count})',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: context.textColor,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${fmtInr(snap.channelMix[i].amount)} (${snap.channelMix[i].percentage.toStringAsFixed(0)}%)',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: (snap.channelMix[i].percentage / 100).clamp(0.0, 1.0),
                                minHeight: 8,
                                backgroundColor: context.surfaceMutedColor,
                                valueColor: AlwaysStoppedAnimation(
                                  _sliceColors[i % _sliceColors.length],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),

        _sectionCard(
          context,
          title: 'Category Mix',
          child: snap.categoryMix.isEmpty
              ? _emptyBox(context, 'No category breakdown yet', height: 90)
              : Column(
                  children: [
                    for (int i = 0; i < snap.categoryMix.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: _sliceColors[i % _sliceColors.length],
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                snap.categoryMix[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              '${fmtInr(snap.categoryMix[i].amount)} • ${snap.categoryMix[i].percentage.toStringAsFixed(0)}%',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),

        _sectionCard(
          context,
          title: 'Top Selling Items',
          child: snap.topItems.isEmpty
              ? _emptyBox(context, 'No item sales in this range', height: 90)
              : Column(
                  children: [
                    for (int i = 0; i < snap.topItems.take(6).length; i++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: context.surfaceMutedColor.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.borderColor),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: i == 0
                                    ? SwadeshiFinColors.orange
                                    : (i == 1 ? const Color(0xFF1E3A8A) : SwadeshiFinColors.emerald),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                '${i + 1}',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    snap.topItems[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: context.textColor,
                                    ),
                                  ),
                                  Text(
                                    '${snap.topItems[i].qty} sold • ${snap.topItems[i].category}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      color: context.mutedTextColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  fmtInr(snap.topItems[i].revenue),
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: context.textColor,
                                  ),
                                ),
                                Text(
                                  snap.topItems[i].trend == 'up'
                                      ? '↑ Rising'
                                      : (snap.topItems[i].trend == 'down' ? '↓ Soft' : '→ Steady'),
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: snap.topItems[i].trend == 'up'
                                        ? SwadeshiFinColors.emerald
                                        : (snap.topItems[i].trend == 'down'
                                            ? SwadeshiFinColors.rose
                                            : context.mutedTextColor),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildStands(BuildContext context, AnalyticsSnapshot snap) {
    final s = snap.stands;
    final tot = s.totalQrScans + s.totalNfcTaps;
    final qrPct = tot > 0 ? s.totalQrScans / tot : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                label: 'QR Scans',
                value: '${s.totalQrScans}',
                sub: '${s.qrEvents} in range',
                gradient: const [Color(0xFF0F2547), Color(0xFF1D4ED8)],
                icon: LucideIcons.qrCode,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _kpiCard(
                label: 'NFC Taps',
                value: '${s.totalNfcTaps}',
                sub: '${s.nfcEvents} in range',
                gradient: const [Color(0xFF1E3A8A), Color(0xFF0284C7)],
                icon: LucideIcons.radio,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                label: 'Menu Opens',
                value: '${s.menuOpens}',
                sub: '${s.pageViews} page views',
                gradient: const [Color(0xFF065F46), Color(0xFF10B981)],
                icon: LucideIcons.utensils,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _kpiCard(
                label: 'Clicks',
                value: '${s.buttonClicks}',
                sub: 'Call / WA / Maps',
                gradient: const [Color(0xFFC2410C), Color(0xFFF97316)],
                icon: LucideIcons.mousePointerClick,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        _sectionCard(
          context,
          title: 'QR vs NFC Split',
          trailing: '${s.activeStands} active',
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    Expanded(
                      flex: tot > 0 ? (qrPct * 100).round().clamp(1, 99) : 1,
                      child: Container(height: 12, color: const Color(0xFF1E3A8A)),
                    ),
                    Expanded(
                      flex: tot > 0 ? ((1 - qrPct) * 100).round().clamp(1, 99) : 1,
                      child: Container(height: 12, color: SwadeshiFinColors.orange),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'QR ${(qrPct * 100).round()}%',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1E3A8A),
                    ),
                  ),
                  Text(
                    'NFC ${tot > 0 ? (100 - (qrPct * 100).round()) : 0}%',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: SwadeshiFinColors.orange,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        _sectionCard(
          context,
          title: 'Stand-by-Stand Activity',
          child: s.rows.isEmpty
              ? _emptyBox(context, 'No QR/NFC stands configured yet', height: 80)
              : Column(
                  children: s.rows.map((r) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  r.type,
                                  style: GoogleFonts.inter(fontSize: 10.5, color: context.mutedTextColor),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            'QR ${r.qrScans} • NFC ${r.nfcTaps}',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: context.textColor,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildForecast(BuildContext context, AnalyticsSnapshot snap) {
    final pts = _forecastDays == 7
        ? snap.forecast7d
        : (_forecastDays == 30 ? snap.forecast30d : snap.forecast14d);
    final totalProj = pts.fold<double>(0, (s, p) => s + p.predicted);
    final topDriver = snap.topItems.isNotEmpty ? snap.topItems.first : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionCard(
          context,
          title: 'Sales Forecast',
          trailing: '${_forecastDays}D outlook',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [7, 14, 30].map((d) {
                  final sel = _forecastDays == d;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${d}D'),
                      selected: sel,
                      selectedColor: const Color(0xFF0F2547),
                      labelStyle: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : context.textColor,
                      ),
                      onSelected: (_) => setState(() => _forecastDays = d),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Text(
                'Projected ${_forecastDays}D revenue: ${fmtInr(totalProj)}',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: SwadeshiFinColors.orange,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 170,
                child: pts.isEmpty
                    ? _emptyBox(context, 'Add sales history to generate forecast')
                    : LineChart(
                        LineChartData(
                          gridData: FlGridData(show: true, drawVerticalLine: false),
                          borderData: FlBorderData(show: false),
                          titlesData: FlTitlesData(
                            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            leftTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 44,
                                getTitlesWidget: (v, _) => Text(
                                  v >= 1000 ? '${(v / 1000).toStringAsFixed(0)}k' : v.toStringAsFixed(0),
                                  style: GoogleFonts.inter(fontSize: 9.5, color: context.mutedTextColor),
                                ),
                              ),
                            ),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                interval: (pts.length / 4).ceilToDouble().clamp(1, 100),
                                getTitlesWidget: (v, _) {
                                  final idx = v.toInt();
                                  if (idx < 0 || idx >= pts.length) return const SizedBox.shrink();
                                  return Text(
                                    DateFormat('d MMM').format(pts[idx].date),
                                    style: GoogleFonts.inter(fontSize: 9.5, color: context.mutedTextColor),
                                  );
                                },
                              ),
                            ),
                          ),
                          lineBarsData: [
                            LineChartBarData(
                              isCurved: true,
                              color: SwadeshiFinColors.orange,
                              dashArray: [6, 4],
                              barWidth: 2.6,
                              spots: [
                                for (int i = 0; i < pts.length; i++)
                                  FlSpot(i.toDouble(), pts[i].predicted),
                              ],
                              belowBarData: BarAreaData(
                                show: true,
                                color: SwadeshiFinColors.orange.withValues(alpha: 0.14),
                              ),
                              dotData: const FlDotData(show: false),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        _sectionCard(
          context,
          title: 'Key Takeaways',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _insightRow(
                LucideIcons.award,
                SwadeshiFinColors.orange,
                topDriver != null
                    ? 'Top seller: ${topDriver.name} (${fmtInr(topDriver.revenue)}, ${topDriver.qty} sold)'
                    : 'No top item data yet in ${_range.label}.',
              ),
              const SizedBox(height: 8),
              _insightRow(
                LucideIcons.creditCard,
                const Color(0xFF1E3A8A),
                snap.paymentMix.isNotEmpty
                    ? 'Leading payment mode: ${snap.paymentMix.first.label} (${snap.paymentMix.first.percentage.toStringAsFixed(0)}%)'
                    : 'No settled payment breakdown yet.',
              ),
              const SizedBox(height: 8),
              _insightRow(
                LucideIcons.qrCode,
                SwadeshiFinColors.emerald,
                '${snap.stands.activeStands} active stands logged ${snap.stands.totalQrScans + snap.stands.totalNfcTaps} total QR/NFC touches.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _insightRow(IconData icon, Color color, String text) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    String? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: SwadeshiFinColors.orange,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _emptyBox(BuildContext context, String msg, {double height = 140}) {
    return Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.surfaceMutedColor.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor),
      ),
      child: Text(
        msg,
        textAlign: TextAlign.center,
        style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
      ),
    );
  }
}
