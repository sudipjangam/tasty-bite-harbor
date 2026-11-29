import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';
import '../../quickserve/presentation/daily_summary_sheet.dart';

enum ReportPeriod { today, yesterday, week, month }

class ReportsScreen extends StatefulWidget {
  final int initialTab;
  final List<Map<String, dynamic>>? initialOrders;
  final List<Map<String, dynamic>>? initialTransactions;

  const ReportsScreen({
    super.key,
    this.initialTab = 0,
    this.initialOrders,
    this.initialTransactions,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen>
    with SingleTickerProviderStateMixin {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  late final TabController _tabController;

  ReportPeriod _period = ReportPeriod.today;
  bool _loading = false;
  bool _printing = false;
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _transactions = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    if (widget.initialOrders != null) {
      _orders = widget.initialOrders!;
      _transactions = widget.initialTransactions ?? [];
    } else {
      _loadReportData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  (DateTime, DateTime, String) get _range {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case ReportPeriod.today:
        return (
          todayStart,
          todayStart.add(const Duration(days: 1)),
          'Today (${DateFormat('dd MMM').format(todayStart)})',
        );
      case ReportPeriod.yesterday:
        final y = todayStart.subtract(const Duration(days: 1));
        return (
          y,
          todayStart,
          'Yesterday (${DateFormat('dd MMM').format(y)})',
        );
      case ReportPeriod.week:
        final w = todayStart.subtract(const Duration(days: 6));
        return (w, todayStart.add(const Duration(days: 1)), 'Last 7 Days');
      case ReportPeriod.month:
        final m = todayStart.subtract(const Duration(days: 29));
        return (m, todayStart.add(const Duration(days: 1)), 'Last 30 Days');
    }
  }

  Future<void> _loadReportData() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    final (start, end, _) = _range;
    final startIso = start.toUtc().toIso8601String();
    final endIso = end.toUtc().toIso8601String();

    List<Map<String, dynamic>> orders = [];
    List<Map<String, dynamic>> txns = [];

    if (ConnectivityService().isOnline.value) {
      try {
        final oRes = await SupabaseConfig.client
            .from('orders')
            .select()
            .eq('restaurant_id', rid)
            .gte('created_at', startIso)
            .lt('created_at', endIso)
            .order('created_at', ascending: false);
        orders = List<Map<String, dynamic>>.from(oRes);
        await OfflineSyncManager().saveSnapshot('orders', rid, orders);

        final tRes = await SupabaseConfig.client
            .from('pos_transactions')
            .select()
            .eq('restaurant_id', rid)
            .gte('created_at', startIso)
            .lt('created_at', endIso);
        txns = List<Map<String, dynamic>>.from(tRes);
        await OfflineSyncManager().saveSnapshot('pos_transactions', rid, txns);

        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[ReportsScreen] fetch note: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (orders.isEmpty) {
      orders = await OfflineSyncManager().loadSnapshot('orders', rid);
    }
    if (txns.isEmpty) {
      txns = await OfflineSyncManager().loadSnapshot('pos_transactions', rid);
    }

    final mergedOrders =
        await OfflineSyncManager().mergeWithMirrors('orders', rid, orders);
    final mergedTx = await OfflineSyncManager()
        .mergeWithMirrors('pos_transactions', rid, txns);

    final inRangeOrders = mergedOrders.where((o) {
      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
      if (dt == null) return false;
      return !dt.isBefore(start) && dt.isBefore(end);
    }).toList();

    final inRangeTx = mergedTx.where((t) {
      final dt = DateTime.tryParse(t['created_at']?.toString() ?? '')?.toLocal();
      if (dt == null) return false;
      return !dt.isBefore(start) && dt.isBefore(end);
    }).toList();

    if (!mounted) return;
    setState(() {
      _orders = inRangeOrders;
      _transactions = inRangeTx;
      _loading = false;
    });
  }

  Future<void> _printPeriodSummary(DailySummaryStats stats) async {
    setState(() => _printing = true);
    final access = AccessController();
    final printer = ThermalPrinterService();
    final (_, _, label) = _range;
    final bytes = printer.buildDailySummaryReceiptBytes(
      restaurantName: access.restaurantName ?? 'Swadeshi POS',
      restaurantAddress: access.restaurantAddress,
      title: 'SALES ANALYTICS SUMMARY',
      periodLabel: label,
      totalOrders: stats.totalOrders,
      ncOrders: stats.ncOrders,
      grossSales: stats.grossSales,
      discountTotal: stats.discountTotal,
      netRevenue: stats.netRevenue,
      cashTotal: stats.cashTotal,
      upiTotal: stats.upiTotal,
      cardTotal: stats.cardTotal,
      otherTotal: stats.otherTotal,
      topItems: stats.topItems,
    );
    final ok = await printer.printBuffer(bytes: bytes);
    if (!mounted) return;
    setState(() => _printing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? 'Report sent to thermal printer' : 'Connect printer in Settings first',
        ),
        backgroundColor: ok ? AppColors.success : AppColors.warning,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stats =
        computeDailySummaryStats(_orders, transactions: _transactions);
    final ncAndDiscountOrders = _orders.where((o) {
      final ot = (o['order_type']?.toString() ?? '').toLowerCase();
      final ps = (o['payment_status']?.toString() ?? '').toLowerCase();
      final nc = o['nc_reason']?.toString() ?? '';
      final disc = (o['discount_amount'] as num?)?.toDouble() ?? 0.0;
      return ot == 'non-chargeable' ||
          ot == 'nc' ||
          ps == 'nc' ||
          nc.isNotEmpty ||
          disc > 0;
    }).toList();

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Text(
          'Reports & Analytics',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Print Summary',
            onPressed: _printing ? null : () => _printPeriodSummary(stats),
            icon: _printing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.printer, size: 19),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadReportData,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: const [
            Tab(text: 'Overview'),
            Tab(text: 'Top Items'),
            Tab(text: 'NC & Discounts'),
          ],
        ),
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: context.cardColor,
              border: Border(bottom: BorderSide(color: context.borderColor)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    (ReportPeriod.today, 'Today'),
                    (ReportPeriod.yesterday, 'Yesterday'),
                    (ReportPeriod.week, '7 Days'),
                    (ReportPeriod.month, '30 Days'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: _period == entry.$1,
                        onSelected: (_) {
                          setState(() => _period = entry.$1);
                          _loadReportData();
                        },
                        selectedColor: AppColors.primary,
                        labelStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _period == entry.$1
                              ? Colors.white
                              : context.textColor,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildOverviewTab(context, stats),
                      _buildTopItemsTab(context, stats),
                      _buildAuditTab(context, ncAndDiscountOrders),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(BuildContext context, DailySummaryStats stats) {
    final cols = ResponsiveBreakpoints.gridColumns(
      MediaQuery.sizeOf(context).width,
      minTileWidth: 165,
      minColumns: 2,
      maxColumns: 4,
    );

    final paymentSections = <PieChartSectionData>[
      if (stats.cashTotal > 0)
        PieChartSectionData(
          value: stats.cashTotal,
          color: AppColors.success,
          radius: 42,
          title: 'Cash',
          titleStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      if (stats.upiTotal > 0)
        PieChartSectionData(
          value: stats.upiTotal,
          color: AppColors.primary,
          radius: 42,
          title: 'UPI',
          titleStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      if (stats.cardTotal > 0)
        PieChartSectionData(
          value: stats.cardTotal,
          color: AppColors.info,
          radius: 42,
          title: 'Card',
          titleStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      if (stats.otherTotal > 0)
        PieChartSectionData(
          value: stats.otherTotal,
          color: AppColors.warning,
          radius: 42,
          title: 'Other',
          titleStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: cols,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.55,
          children: [
            _ReportKpiCard(
              title: 'Net Revenue',
              value: _currency.format(stats.netRevenue),
              icon: LucideIcons.indianRupee,
              color: AppColors.success,
            ),
            _ReportKpiCard(
              title: 'Orders Count',
              value: '${stats.totalOrders}',
              icon: LucideIcons.receipt,
              color: AppColors.primary,
            ),
            _ReportKpiCard(
              title: 'Avg Bill',
              value: _currency.format(stats.averageOrderValue),
              icon: LucideIcons.trendingUp,
              color: AppColors.info,
            ),
            _ReportKpiCard(
              title: 'Discounts / NC',
              value: _currency.format(stats.discountTotal),
              subtitle: '${stats.ncOrders} NC',
              icon: LucideIcons.tag,
              color: AppColors.warning,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Payment Mode Mix',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 12),
              if (paymentSections.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No paid revenue recorded in selected period.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 170,
                  child: Row(
                    children: [
                      Expanded(
                        child: PieChart(
                          PieChartData(
                            sections: paymentSections,
                            centerSpaceRadius: 28,
                            sectionsSpace: 3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _LegendRow(
                              label: 'Cash',
                              amount: _currency.format(stats.cashTotal),
                              color: AppColors.success,
                            ),
                            _LegendRow(
                              label: 'UPI',
                              amount: _currency.format(stats.upiTotal),
                              color: AppColors.primary,
                            ),
                            _LegendRow(
                              label: 'Card',
                              amount: _currency.format(stats.cardTotal),
                              color: AppColors.info,
                            ),
                            if (stats.otherTotal > 0)
                              _LegendRow(
                                label: 'Other',
                                amount: _currency.format(stats.otherTotal),
                                color: AppColors.warning,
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
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Channel Breakdown',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: stats.orderTypeCounts.entries.map((e) {
                  return Chip(
                    label: Text('${e.key.toUpperCase()}: ${e.value}'),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopItemsTab(BuildContext context, DailySummaryStats stats) {
    if (stats.topItems.isEmpty) {
      return Center(
        child: Text(
          'No sold items recorded in this range.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: context.mutedTextColor,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: stats.topItems.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final item = stats.topItems[idx];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                child: Text(
                  '#${idx + 1}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['name']?.toString() ?? 'Item',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${item['quantity']} sold',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _currency.format(item['revenue'] ?? 0),
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAuditTab(
    BuildContext context,
    List<Map<String, dynamic>> auditOrders,
  ) {
    if (auditOrders.isEmpty) {
      return Center(
        child: Text(
          'No NC or discounted orders in this period.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: context.mutedTextColor,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: auditOrders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final o = auditOrders[idx];
        final orderNum = o['order_number']?.toString() ?? '--';
        final guest = o['customer_name']?.toString() ?? 'Guest';
        final reason = o['nc_reason']?.toString();
        final disc = (o['discount_amount'] as num?)?.toDouble() ?? 0.0;
        final createdAt =
            DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.alertCircle,
                  size: 18, color: AppColors.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bill #$orderNum • $guest',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${reason != null && reason.isNotEmpty ? 'NC: $reason' : 'Discount Applied'}'
                      '${createdAt != null ? ' • ${DateFormat('dd MMM hh:mm a').format(createdAt)}' : ''}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (disc > 0)
                Text(
                  '-${_currency.format(disc)}',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ReportKpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color color;

  const _ReportKpiCard({
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  final String label;
  final String amount;
  final Color color;

  const _LegendRow({
    required this.label,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
          Text(
            amount,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
        ],
      ),
    );
  }
}
