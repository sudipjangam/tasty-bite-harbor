import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/reports_service.dart';
import 'reports_shared.dart';

/// Mirror of web `AdvancedAnalytics.tsx` (screenshot 2).
class AnalyticsTabView extends StatelessWidget {
  final DateTimeRange range;
  final ValueChanged<DateTimeRange> onRangeChanged;
  final List<Map<String, dynamic>> orders;
  final int newCustomerCount;
  final NumberFormat currency;

  const AnalyticsTabView({
    super.key,
    required this.range,
    required this.onRangeChanged,
    required this.orders,
    required this.newCustomerCount,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final valid = orders
        .where((o) =>
            (o['status'] ?? '').toString().toLowerCase() != 'cancelled' &&
            !isNcOrder(o))
        .toList();
    final pay = computePaymentBreakdown(orders);
    final avg = valid.isNotEmpty ? pay.total / valid.length : 0.0;
    final money2 = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    );

    // Revenue trend by day
    final byDay = <String, double>{};
    for (final o in valid) {
      final dt =
          DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
      if (dt == null) continue;
      final key = DateFormat('MM/dd').format(dt);
      byDay[key] = (byDay[key] ?? 0) +
          ((o['total'] as num?)?.toDouble() ??
              double.tryParse(o['total']?.toString() ?? '') ??
              0);
    }
    final dayEntries = byDay.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    // Top products
    final prodRev = <String, double>{};
    for (final o in valid) {
      final ki = o['kitchen_items'];
      if (ki is List) {
        for (final it in ki.whereType<Map>()) {
          final n = (it['name'] ?? '').toString().trim();
          final q = (it['quantity'] as num?)?.toDouble() ?? 1;
          final p = (it['price'] as num?)?.toDouble() ?? 0;
          if (n.isNotEmpty) prodRev[n] = (prodRev[n] ?? 0) + (q * p);
        }
      }
    }
    final topProds = prodRev.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final modeSlices = [
      (label: 'Cash', val: pay.cash, color: const Color(0xFF10B981)),
      (label: 'UPI', val: pay.upi, color: const Color(0xFF3B82F6)),
      (label: 'Card', val: pay.card, color: const Color(0xFF8B5CF6)),
    ].where((s) => s.val > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                'Advanced Analytics & Reporting',
                style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: context.textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () {
                final csv = rowsToCsv(
                  ['Metric', 'Value'],
                  [
                    ['Total Revenue', money2.format(pay.total)],
                    ['Total Orders', '${valid.length}'],
                    ['Avg Order Value', money2.format(avg)],
                    ['New Customers', '$newCustomerCount'],
                    ['Cash', money2.format(pay.cash)],
                    ['UPI', money2.format(pay.upi)],
                    ['Card', money2.format(pay.card)],
                  ],
                );
                showCsvExportDialog(
                  context,
                  title: 'Analytics Summary Export',
                  csvContent: csv,
                );
              },
              icon: const Icon(LucideIcons.download, size: 14),
              label: const Text('Export PDF'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ReportsDateRangePill(
                range: range,
                onChanged: onRangeChanged,
              ),
              TextButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/analytics'),
                icon: const Icon(LucideIcons.sparkles, size: 14, color: Color(0xFFEA580C)),
                label: Text(
                  'Open Analytics Hub',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFEA580C),
                  ),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: const Color(0xFFEA580C).withValues(alpha: 0.10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 4 KPI Cards (stacked like screenshot 2)
        ReportsKpiCard(
          label: 'Total Revenue',
          value: money2.format(pay.total),
          icon: LucideIcons.dollarSign,
          iconBg: const Color(0xFFDCFCE7),
          iconColor: const Color(0xFF16A34A),
        ),
        const SizedBox(height: 8),
        ReportsKpiCard(
          label: 'Total Orders',
          value: '${valid.length}',
          icon: LucideIcons.shoppingCart,
          iconBg: const Color(0xFFDBEAFE),
          iconColor: const Color(0xFF2563EB),
        ),
        const SizedBox(height: 8),
        ReportsKpiCard(
          label: 'Avg Order Value',
          value: money2.format(avg),
          icon: LucideIcons.trendingUp,
          iconBg: const Color(0xFFF3E8FF),
          iconColor: const Color(0xFF9333EA),
        ),
        const SizedBox(height: 8),
        ReportsKpiCard(
          label: 'New Customers',
          value: '$newCustomerCount',
          icon: LucideIcons.users,
          iconBg: const Color(0xFFFFEDD5),
          iconColor: const Color(0xFFEA580C),
        ),
        const SizedBox(height: 14),

        // Revenue Trend Line Chart
        _chartCard(
          context,
          title: 'Revenue Trend',
          height: 185,
          child: dayEntries.isEmpty
              ? _emptyChart(context, 'No revenue data in selected range')
              : LineChart(
                  LineChartData(
                    gridData: const FlGridData(show: true),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(
                      topTitles: AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                      rightTitles: AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        isCurved: true,
                        color: const Color(0xFF6366F1),
                        barWidth: 3,
                        spots: [
                          for (int i = 0; i < dayEntries.length; i++)
                            FlSpot(i.toDouble(), dayEntries[i].value),
                        ],
                        dotData: const FlDotData(show: true),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 12),

        // Payment Mode Mix (PieChart)
        _chartCard(
          context,
          title: 'Payment Mode Mix',
          height: 180,
          child: modeSlices.isEmpty
              ? _emptyChart(context, 'No settled payments yet')
              : Row(
                  children: [
                    Expanded(
                      child: PieChart(
                        PieChartData(
                          sectionsSpace: 2,
                          centerSpaceRadius: 34,
                          sections: modeSlices
                              .map((s) => PieChartSectionData(
                                    value: s.val,
                                    color: s.color,
                                    title: '',
                                    radius: 36,
                                  ))
                              .toList(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: modeSlices
                          .map((s) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: s.color,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${s.label}: ${currency.format(s.val)}',
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ))
                          .toList(),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 12),

        // Top Performing Products
        _chartCard(
          context,
          title: 'Top Performing Products',
          height: 190,
          child: topProds.isEmpty
              ? _emptyChart(context, 'No product sales yet')
              : BarChart(
                  BarChartData(
                    gridData: const FlGridData(show: true),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(
                      topTitles: AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                      rightTitles: AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                    ),
                    barGroups: [
                      for (int i = 0; i < topProds.take(5).length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: topProds[i].value,
                              width: 18,
                              color: const Color(0xFF10B981),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _chartCard(
    BuildContext context, {
    required String title,
    required double height,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(height: height, child: child),
        ],
      ),
    );
  }

  Widget _emptyChart(BuildContext context, String msg) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.surfaceMutedColor.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor),
      ),
      child: Text(
        msg,
        style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
      ),
    );
  }
}
