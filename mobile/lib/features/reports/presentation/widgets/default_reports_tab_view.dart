import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/reports_service.dart';
import '../../models/reports_models.dart';
import 'reports_shared.dart';

/// Mirror of web `DefaultReports.tsx` + `ReportViewer.tsx` (screenshots 1, 7, 8).
class DefaultReportsTabView extends StatefulWidget {
  final String restaurantId;
  final DateTimeRange range;
  final ValueChanged<DateTimeRange> onRangeChanged;
  final List<Map<String, dynamic>> orders;
  final ReportsService service;
  final NumberFormat currency;

  const DefaultReportsTabView({
    super.key,
    required this.restaurantId,
    required this.range,
    required this.onRangeChanged,
    required this.orders,
    required this.service,
    required this.currency,
  });

  @override
  State<DefaultReportsTabView> createState() => _DefaultReportsTabViewState();
}

class _DefaultReportsTabViewState extends State<DefaultReportsTabView> {
  ReportCategoryDef? _selected;
  ReportPreset _preset = ReportPreset.thisMonth;
  GeneratedReportData? _report;
  bool _loading = false;
  final _tableSearchCtrl = TextEditingController();
  int _page = 0;

  @override
  void dispose() {
    _tableSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openCategory(ReportCategoryDef cat) async {
    setState(() {
      _selected = cat;
      _loading = true;
      _page = 0;
      _tableSearchCtrl.clear();
    });
    try {
      final data = await widget.service.generateCategoryReport(
        categoryId: cat.id,
        rid: widget.restaurantId,
        range: widget.range,
        orders: widget.orders,
        cur: widget.currency,
      );
      if (mounted) setState(() => _report = data);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Report load failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectPreset(ReportPreset preset) {
    setState(() => _preset = preset);
    final nextRange = computePresetRange(preset, customRange: widget.range);
    widget.onRangeChanged(nextRange);
    if (_selected != null) {
      _openCategory(_selected!);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_selected != null) return _buildDrilldown(context);

    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 900 ? 5 : 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFFFEDD5),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                LucideIcons.fileBarChart,
                size: 18,
                color: Color(0xFFEA580C),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Default Reports',
                    style: GoogleFonts.poppins(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Click on any category to generate its report',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ReportsDateRangePill(
            range: widget.range,
            onChanged: widget.onRangeChanged,
          ),
        ),
        const SizedBox(height: 14),

        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.94,
          ),
          itemCount: kReportCategories.length,
          itemBuilder: (_, i) {
            final cat = kReportCategories[i];
            return InkWell(
              onTap: () => _openCategory(cat),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: context.borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [cat.bgTint, cat.color],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child:
                          Text(cat.emoji, style: const TextStyle(fontSize: 20)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      cat.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 16),

        // Export Options banner (screenshot 1)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFFF7ED), Color(0xFFF1F5F9)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFFED7AA)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEDD5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  LucideIcons.download,
                  size: 19,
                  color: Color(0xFFEA580C),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Export Options',
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Each report can be exported to PDF or Excel. Click a category above to generate and export.',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: context.mutedTextColor,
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

  Widget _buildDrilldown(BuildContext context) {
    final report = _report;
    final q = _tableSearchCtrl.text.trim().toLowerCase();
    final filteredRows = report == null
        ? <List<String>>[]
        : report.rows
            .where((r) =>
                q.isEmpty || r.any((c) => c.toLowerCase().contains(q)))
            .toList();
    const pageSize = 10;
    final totalPages = (filteredRows.length / pageSize).ceil().clamp(1, 999);
    final safePage = _page.clamp(0, totalPages - 1);
    final pageRows = filteredRows.skip(safePage * pageSize).take(pageSize).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() {
              _selected = null;
              _report = null;
            }),
            icon: const Icon(LucideIcons.arrowLeft, size: 15),
            label: const Text('Back'),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${_selected!.name} Report',
          style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        ReportsDatePresetChips(active: _preset, onSelect: _selectPreset),
        const SizedBox(height: 12),

        if (_loading || report == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  report.title,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Export CSV',
                onPressed: () => showCsvExportDialog(
                  context,
                  title: '${report.title} — CSV',
                  csvContent: rowsToCsv(report.columns, report.rows),
                ),
                icon: const Icon(LucideIcons.download,
                    size: 17, color: Color(0xFF059669)),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 2x2 KPI grid
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              mainAxisExtent: 74,
            ),
            itemCount: report.kpis.length,
            itemBuilder: (_, i) {
              final k = report.kpis[i];
              return ReportsKpiCard(
                label: k.label,
                value: k.value,
                valueColor: k.valueColor,
                subtext: k.subtext,
              );
            },
          ),

          if (report.showPaymentBreakdown) ...[
            const SizedBox(height: 12),
            _buildPaymentBreakdown(context, report),
          ],

          if (report.pieSlices.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildPieSection(context, report),
          ],

          if (report.barPoints.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildBarSection(context, report),
          ],

          const SizedBox(height: 12),
          TextField(
            controller: _tableSearchCtrl,
            onChanged: (_) => setState(() => _page = 0),
            decoration: InputDecoration(
              prefixIcon: const Icon(LucideIcons.search, size: 15),
              hintText: 'Search in table...',
              isDense: true,
              filled: true,
              fillColor: context.cardColor,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.borderColor),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(
                  const Color(0xFFFFF7ED),
                ),
                columns: report.columns
                    .map((c) => DataColumn(
                          label: Text(
                            c,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFEA580C),
                            ),
                          ),
                        ))
                    .toList(),
                rows: pageRows
                    .map((r) => DataRow(
                          cells: r
                              .map((cell) => DataCell(
                                    Text(
                                      cell,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ))
                              .toList(),
                        ))
                    .toList(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: safePage > 0
                    ? () => setState(() => _page = safePage - 1)
                    : null,
                icon: const Icon(LucideIcons.chevronLeft, size: 16),
              ),
              Text(
                'Page ${safePage + 1} of $totalPages (${filteredRows.length} rows)',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: context.mutedTextColor,
                ),
              ),
              IconButton(
                onPressed: safePage + 1 < totalPages
                    ? () => setState(() => _page = safePage + 1)
                    : null,
                icon: const Icon(LucideIcons.chevronRight, size: 16),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildPaymentBreakdown(
      BuildContext context, GeneratedReportData report) {
    final collected = report.cashTotal + report.upiTotal + report.cardTotal;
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
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '💰 Payment Breakdown',
                style: GoogleFonts.poppins(
                    fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              Text(
                'Tally with your register',
                style: GoogleFonts.inter(
                    fontSize: 10.5, color: context.mutedTextColor),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 2.3,
            children: [
              ReportsKpiCard(
                label: '💵 CASH',
                value: widget.currency.format(report.cashTotal),
                valueColor: const Color(0xFF059669),
              ),
              ReportsKpiCard(
                label: '📱 UPI',
                value: widget.currency.format(report.upiTotal),
                valueColor: const Color(0xFF2563EB),
              ),
              ReportsKpiCard(
                label: '💳 CARD',
                value: widget.currency.format(report.cardTotal),
                valueColor: const Color(0xFF7C3AED),
              ),
              ReportsKpiCard(
                label: '✅ COLLECTED',
                value: widget.currency.format(collected),
                valueColor: const Color(0xFFEA580C),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'How to tally: Collected (${widget.currency.format(collected)}) = Cash + UPI + Card.${report.unsettledTotal > 0 ? ' Remaining ${widget.currency.format(report.unsettledTotal)} is unsettled/credit.' : ''}',
              style: GoogleFonts.inter(
                fontSize: 11,
                color: context.mutedTextColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPieSection(BuildContext context, GeneratedReportData report) {
    final total = report.pieSlices.fold<double>(0, (s, e) => s + e.value);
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
            report.chartTitle,
            style: GoogleFonts.poppins(
                fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 165,
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: 0,
                sections: report.pieSlices
                    .map((s) => PieChartSectionData(
                          value: s.value,
                          color: s.color,
                          radius: 68,
                          title: total > 0
                              ? '${((s.value / total) * 100).toStringAsFixed(0)}%'
                              : '',
                          titleStyle: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: report.pieSlices
                .map((s) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: s.color,
                            shape: BoxShape.rectangle,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${s.label}: ${s.value.toInt()}',
                          style: GoogleFonts.inter(fontSize: 11.5),
                        ),
                      ],
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildBarSection(BuildContext context, GeneratedReportData report) {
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
            report.chartTitle,
            style: GoogleFonts.poppins(
                fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 170,
            child: BarChart(
              BarChartData(
                gridData: const FlGridData(show: true),
                borderData: FlBorderData(show: false),
                titlesData: const FlTitlesData(
                  topTitles:
                      AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles:
                      AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                barGroups: [
                  for (int i = 0; i < report.barPoints.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: report.barPoints[i].value,
                          width: 20,
                          gradient: const LinearGradient(
                            colors: [Color(0xFFF97316), Color(0xFF9333EA)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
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
      ),
    );
  }
}
