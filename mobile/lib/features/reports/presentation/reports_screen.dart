import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/theme/app_theme.dart';
import '../data/reports_service.dart';
import '../models/reports_models.dart';
import 'widgets/analytics_tab_view.dart';
import 'widgets/cancel_cash_match_tab_view.dart';
import 'widgets/custom_report_builder_tab_view.dart';
import 'widgets/default_reports_tab_view.dart';
import 'widgets/export_center_tab_view.dart';
import 'widgets/nc_orders_tab_view.dart';

/// 1:1 mirror of `src/pages/Reports.tsx` & all 8 uploaded screenshots.
class ReportsScreen extends StatefulWidget {
  final int initialTab;
  final List<Map<String, dynamic>>? initialOrders;
  final List<Map<String, dynamic>>? initialTransactions;
  final ReportsService? service;

  const ReportsScreen({
    super.key,
    this.initialTab = 1, // Default to Reports (matches web defaultValue="default")
    this.initialOrders,
    this.initialTransactions,
    this.service,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  late final ReportsService _service = widget.service ?? ReportsService();

  late ReportTab _activeTab;
  late DateTimeRange _range;
  bool _loading = false;
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _expenses = [];
  int _newCustomers = 0;

  String get _rid => AccessController().restaurantId?.trim() ?? '';

  String get _restaurantName {
    final n = AccessController().restaurantName?.trim() ?? '';
    return n.isNotEmpty ? n : 'SwadeshiPOS';
  }

  bool get _canViewCancelAudit {
    final ac = AccessController();
    return ac.isAdmin ||
        ac.isSuperAdmin ||
        ac.hasPermission('reports.cancel_audit') ||
        ac.hasPermission('reports');
  }

  @override
  void initState() {
    super.initState();
    _activeTab = ReportTab.values[widget.initialTab.clamp(0, ReportTab.values.length - 1)];
    final now = DateTime.now();
    _range = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month + 1, 0, 23, 59, 59),
    );
    ConnectivityService().wakeRevision.addListener(_onWake);
    if (widget.initialOrders != null) {
      _orders = widget.initialOrders!;
    } else {
      _loadData();
    }
  }

  @override
  void dispose() {
    ConnectivityService().wakeRevision.removeListener(_onWake);
    super.dispose();
  }

  void _onWake() {
    if (mounted && widget.initialOrders == null) {
      unawaited(_loadData());
    }
  }

  Future<void> _loadData() async {
    final rid = _rid;
    if (rid.isEmpty) return;
    setState(() => _loading = true);
    try {
      final results = await Future.wait<dynamic>([
        _service.fetchOrders(rid, _range),
        _service.fetchTable('expenses', rid, range: _range),
        _service.fetchCount('customers', rid, range: _range),
      ]);
      if (!mounted) return;
      setState(() {
        _orders = results[0] as List<Map<String, dynamic>>;
        _expenses = results[1] as List<Map<String, dynamic>>;
        _newCustomers = results[2] as int;
      });
    } catch (e) {
      debugPrint('[ReportsScreen] load error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _updateRange(DateTimeRange next) {
    setState(() => _range = next);
    if (widget.initialOrders == null) unawaited(_loadData());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bgColor,
      body: SafeArea(
        child: Column(
          children: [
            const OfflineStatusBanner(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header matching screenshots 1–8
                      Text(
                        _restaurantName.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: context.mutedTextColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      ShaderMask(
                        shaderCallback: (bounds) => const LinearGradient(
                          colors: [
                            Color(0xFFF97316),
                            Color(0xFFEC4899),
                            Color(0xFF6366F1),
                          ],
                        ).createShader(bounds),
                        child: Text(
                          'Reporting & Business Intelligence',
                          style: GoogleFonts.poppins(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Generate reports, analyze trends, and export data',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 6-tab wrapped pill bar matching screenshots 1–8
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: context.cardColor,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: context.borderColor),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _tabPill(
                              tab: ReportTab.analytics,
                              icon: LucideIcons.trendingUp,
                              label: 'Analytics',
                              activeColor: const Color(0xFFEA580C),
                            ),
                            _tabPill(
                              tab: ReportTab.reports,
                              icon: LucideIcons.fileBarChart,
                              label: 'Reports',
                              activeColor: const Color(0xFFEA580C),
                            ),
                            _tabPill(
                              tab: ReportTab.builder,
                              icon: LucideIcons.fileText,
                              label: 'Builder',
                              activeColor: const Color(0xFF4338CA),
                            ),
                            _tabPill(
                              tab: ReportTab.center,
                              icon: LucideIcons.database,
                              label: 'Center',
                              activeColor: const Color(0xFF312E81),
                            ),
                            _tabPill(
                              tab: ReportTab.ncOrders,
                              icon: LucideIcons.ban,
                              label: 'Orders',
                              activeColor: const Color(0xFF7C3AED),
                            ),
                            if (_canViewCancelAudit ||
                                widget.initialOrders != null)
                              _tabPill(
                                tab: ReportTab.cancelCash,
                                icon: LucideIcons.shieldAlert,
                                label: 'Cancel & Cash Match',
                                activeColor: const Color(0xFFDC2626),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      if (_loading && _orders.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else
                        _buildActiveTab(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabPill({
    required ReportTab tab,
    required IconData icon,
    required String label,
    required Color activeColor,
  }) {
    final active = _activeTab == tab;
    return InkWell(
      onTap: () => setState(() => _activeTab = tab),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          gradient: active
              ? LinearGradient(
                  colors: [
                    activeColor.withValues(alpha: 0.14),
                    activeColor.withValues(alpha: 0.06),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(12),
          border: active
              ? Border.all(color: activeColor.withValues(alpha: 0.35))
              : Border.all(color: Colors.transparent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: active ? activeColor : context.mutedTextColor,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? context.textColor : context.mutedTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveTab() {
    switch (_activeTab) {
      case ReportTab.analytics:
        return AnalyticsTabView(
          range: _range,
          onRangeChanged: _updateRange,
          orders: _orders,
          newCustomerCount: _newCustomers,
          currency: _currency,
        );
      case ReportTab.reports:
        return DefaultReportsTabView(
          restaurantId: _rid,
          range: _range,
          onRangeChanged: _updateRange,
          orders: _orders,
          service: _service,
          currency: _currency,
        );
      case ReportTab.builder:
        return CustomReportBuilderTabView(
          restaurantId: _rid,
          range: _range,
          onRangeChanged: _updateRange,
          orders: _orders,
          service: _service,
          currency: _currency,
        );
      case ReportTab.center:
        return ExportCenterTabView(
          restaurantId: _rid,
          range: _range,
          onRangeChanged: _updateRange,
          service: _service,
        );
      case ReportTab.ncOrders:
        return NcOrdersTabView(
          range: _range,
          onRangeChanged: _updateRange,
          orders: _orders,
          currency: _currency,
        );
      case ReportTab.cancelCash:
        return CancelCashMatchTabView(
          restaurantId: _rid,
          orders: _orders,
          expenses: _expenses,
          service: _service,
          currency: _currency,
        );
    }
  }
}
