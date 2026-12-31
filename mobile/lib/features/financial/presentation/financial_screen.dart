import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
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
import 'widgets/cash_drawer_reconciliation_card.dart';
import '../../quickserve/presentation/daily_summary_sheet.dart';

class FinancialScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialOrders;
  final List<Map<String, dynamic>>? initialExpenses;

  const FinancialScreen({
    super.key,
    this.initialOrders,
    this.initialExpenses,
  });

  @override
  State<FinancialScreen> createState() => _FinancialScreenState();
}

class _FinancialScreenState extends State<FinancialScreen> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  int _daysWindow = 30;
  bool _loading = false;
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _expenses = [];
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    if (widget.initialOrders != null || widget.initialExpenses != null) {
      _orders = widget.initialOrders ?? [];
      _expenses = widget.initialExpenses ?? [];
    } else {
      _loadFinancials();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    super.dispose();
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('financial_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _loadFinancials(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'expenses',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _loadFinancials(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[FinancialScreen] Realtime note: $e');
    }
  }

  Future<void> _loadFinancials() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    final start = DateTime.now()
        .subtract(Duration(days: _daysWindow - 1))
        .toUtc()
        .toIso8601String();
    List<Map<String, dynamic>> orderRows = [];
    List<Map<String, dynamic>> expRows = [];

    var oOk = false;
    var eOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final oRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('orders')
                  .select()
                  .eq('restaurant_id', rid)
                  .gte('created_at', start)
                  .order('created_at', ascending: false),
            );
            orderRows = List<Map<String, dynamic>>.from(oRes);
            oOk = true;
            // Dedicated key so multi-day financial cache never overwrites today's orders snapshot
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('financial_orders', rid, orderRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] orders snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] orders load error: $e');
          }
        }(),
        () async {
          try {
            final eRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('expenses')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('expense_date', ascending: false),
            );
            expRows = List<Map<String, dynamic>>.from(eRes);
            eOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('expenses', rid, expRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] expenses snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] expenses load error: $e');
          }
        }(),
      ]);
      if (oOk || eOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!oOk) {
      orderRows =
          await OfflineSyncManager().loadSnapshot('financial_orders', rid);
      if (orderRows.isEmpty) {
        orderRows = await OfflineSyncManager().loadSnapshot('orders', rid);
      }
    }
    if (!eOk) {
      expRows = await OfflineSyncManager().loadSnapshot('expenses', rid);
    }

    orderRows =
        await OfflineSyncManager().mergeWithMirrors('orders', rid, orderRows);
    expRows =
        await OfflineSyncManager().mergeWithMirrors('expenses', rid, expRows);

    if (!mounted) return;
    setState(() {
      _orders = orderRows;
      _expenses = expRows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cutoff = DateTime.now().subtract(Duration(days: _daysWindow));
    final scopedOrders = _orders.where((o) {
      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '');
      return dt == null || dt.isAfter(cutoff);
    }).toList();
    final scopedExpenses = _expenses.where((e) {
      final dt = DateTime.tryParse(
          (e['expense_date'] ?? e['created_at'] ?? '').toString());
      return dt == null || dt.isAfter(cutoff);
    }).toList();

    final summary = computeDailySummaryStats(scopedOrders);
    final totalExpenses = scopedExpenses.fold<double>(
      0.0,
      (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final netProfit = summary.netRevenue - totalExpenses;
    final marginPct = summary.netRevenue > 0
        ? (netProfit / summary.netRevenue) * 100.0
        : 0.0;
    final estimatedGst = (summary.netRevenue * 5.0) / 105.0;

    final cols = ResponsiveBreakpoints.gridColumns(
      MediaQuery.sizeOf(context).width,
      minTileWidth: 165,
      minColumns: 2,
      maxColumns: 4,
    );

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Financial P&L & GST',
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
            tooltip: 'Print P&L Summary',
            onPressed: () async {
              final access = AccessController();
              final bytes = ThermalPrinterService().buildDailySummaryReceiptBytes(
                restaurantName: access.restaurantName ?? 'Swadeshi POS',
                title: 'FINANCIAL P&L REPORT',
                periodLabel: 'Last $_daysWindow Days',
                totalOrders: summary.totalOrders,
                ncOrders: summary.ncOrders,
                grossSales: summary.grossSales,
                discountTotal: totalExpenses,
                netRevenue: netProfit,
                cashTotal: summary.cashTotal,
                upiTotal: summary.upiTotal,
                cardTotal: summary.cardTotal,
              );
              final messenger = ScaffoldMessenger.of(context);
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    content: Text('Sending P&L report to printer...'),
                    duration: Duration(seconds: 2),
                  ),
                );
              ThermalPrinterService().printBufferBackground(
                bytes: bytes,
                onDone: (ok) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? 'P&L report printed ✓'
                              : 'Connect printer in Settings to print report',
                        ),
                        backgroundColor:
                            ok ? AppColors.available : AppColors.warning,
                      ),
                    );
                },
              );
            },
            icon: const Icon(LucideIcons.printer, size: 19),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadFinancials,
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
                  for (final d in const [1, 7, 30, 90])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(d == 1 ? 'Today' : '${d}D'),
                        selected: _daysWindow == d,
                        onSelected: (_) {
                          setState(() => _daysWindow = d);
                          _loadFinancials();
                        },
                        selectedColor: AppColors.primary,
                        labelStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _daysWindow == d ? Colors.white : context.textColor,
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
                : ListView(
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
                          _FinCard(
                            label: 'Revenue',
                            value: _currency.format(summary.netRevenue),
                            color: AppColors.success,
                          ),
                          _FinCard(
                            label: 'Expenses',
                            value: _currency.format(totalExpenses),
                            color: AppColors.destructive,
                          ),
                          _FinCard(
                            label: 'Net Profit',
                            value: _currency.format(netProfit),
                            sub: '${marginPct.toStringAsFixed(1)}%',
                            color: netProfit >= 0 ? AppColors.primary : AppColors.destructive,
                          ),
                          _FinCard(
                            label: 'Est. GST (5%)',
                            value: _currency.format(estimatedGst),
                            sub: 'CGST/SGST',
                            color: AppColors.info,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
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
                              'Revenue vs Expenses',
                              style: GoogleFonts.poppins(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              height: 180,
                              child: BarChart(
                                BarChartData(
                                  alignment: BarChartAlignment.spaceAround,
                                  titlesData: FlTitlesData(
                                    topTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    rightTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    bottomTitles: AxisTitles(
                                      sideTitles: SideTitles(
                                        showTitles: true,
                                        getTitlesWidget: (val, _) {
                                          const labels = ['Revenue', 'Expenses', 'Profit'];
                                          final idx = val.toInt();
                                          return Padding(
                                            padding: const EdgeInsets.only(top: 6),
                                            child: Text(
                                              idx >= 0 && idx < labels.length
                                                  ? labels[idx]
                                                  : '',
                                              style: GoogleFonts.inter(
                                                fontSize: 11,
                                                color: context.mutedTextColor,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  borderData: FlBorderData(show: false),
                                  barGroups: [
                                    BarChartGroupData(x: 0, barRods: [
                                      BarChartRodData(
                                        toY: summary.netRevenue.clamp(0, double.infinity),
                                        color: AppColors.success,
                                        width: 28,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ]),
                                    BarChartGroupData(x: 1, barRods: [
                                      BarChartRodData(
                                        toY: totalExpenses.clamp(0, double.infinity),
                                        color: AppColors.destructive,
                                        width: 28,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ]),
                                    BarChartGroupData(x: 2, barRods: [
                                      BarChartRodData(
                                        toY: netProfit.clamp(0, double.infinity),
                                        color: AppColors.primary,
                                        width: 28,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ]),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      CashDrawerReconciliationCard(
                        orders: _orders,
                        expenses: _expenses,
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _FinCard extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color color;

  const _FinCard({
    required this.label,
    required this.value,
    this.sub,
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
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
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
                    color: color,
                  ),
                ),
              ),
              if (sub != null)
                Text(
                  sub!,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: context.mutedTextColor,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
