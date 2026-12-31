import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/reports_service.dart';
import '../../models/reports_models.dart';
import 'reports_shared.dart';

/// Mirror of web `CustomReportBuilder.tsx` (screenshot 3).
class CustomReportBuilderTabView extends StatefulWidget {
  final String restaurantId;
  final DateTimeRange range;
  final ValueChanged<DateTimeRange> onRangeChanged;
  final List<Map<String, dynamic>> orders;
  final ReportsService service;
  final NumberFormat currency;

  const CustomReportBuilderTabView({
    super.key,
    required this.restaurantId,
    required this.range,
    required this.onRangeChanged,
    required this.orders,
    required this.service,
    required this.currency,
  });

  @override
  State<CustomReportBuilderTabView> createState() =>
      _CustomReportBuilderTabViewState();
}

class _CustomReportBuilderTabViewState
    extends State<CustomReportBuilderTabView> {
  String _mode = 'customized_orders'; // 'customized_orders' | 'category_wise'
  late Set<String> _selectedOptional;
  final Set<String> _selectedCategories = {'orders_sales'};
  bool _generating = false;
  List<String> _previewCols = [];
  List<List<String>> _previewRows = [];

  @override
  void initState() {
    super.initState();
    _selectedOptional = kOptionalBuilderColumns.map((c) => c.id).toSet();
  }

  Map<String, List<BuilderColumnDef>> get _groupedOptional {
    final map = <String, List<BuilderColumnDef>>{};
    for (final c in kOptionalBuilderColumns) {
      map.putIfAbsent(c.category, () => []).add(c);
    }
    return map;
  }

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _previewCols = [];
      _previewRows = [];
    });
    try {
      if (_mode == 'customized_orders') {
        final cols = [
          ...kMandatoryBuilderColumns,
          ...kOptionalBuilderColumns
              .where((c) => _selectedOptional.contains(c.id)),
        ];
        final dfDate = DateFormat('MMM dd, yyyy');
        final dfTime = DateFormat('hh:mm a');
        final rows = widget.orders.map((o) {
          final dt =
              DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
          return cols.map((col) {
            switch (col.id) {
              case 'order_date':
                return dt != null ? dfDate.format(dt) : '-';
              case 'order_time':
                return dt != null ? dfTime.format(dt) : '-';
              case 'customer_name':
                return (o['customer_name'] ?? 'Walk-in').toString();
              case 'customer_contact':
                return (o['customer_phone'] ?? o['customer_mobile'] ?? '-')
                    .toString();
              case 'items':
                final it = o['items'];
                return it is List ? it.join('; ') : '-';
              case 'discount':
                return widget.currency
                    .format((o['discount_amount'] as num?)?.toDouble() ?? 0);
              case 'final_amount':
                return widget.currency
                    .format((o['total'] as num?)?.toDouble() ?? 0);
              case 'payment_mode':
                return (o['payment_method'] ?? '-').toString().toUpperCase();
              case 'loyalty_points':
                return '${o['loyalty_points_earned'] ?? 0}';
              case 'order_type':
                return (o['order_type'] ?? '-').toString();
              case 'order_status':
                return (o['status'] ?? '-').toString();
              case 'order_number':
                return '${o['order_number'] ?? '-'}';
              case 'source':
                return (o['source'] ?? 'pos').toString();
              default:
                return (o[col.id] ?? '-').toString();
            }
          }).toList();
        }).toList();

        setState(() {
          _previewCols = cols.map((c) => c.label).toList();
          _previewRows = rows;
        });
      } else {
        if (_selectedCategories.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Select at least one category.')),
          );
          return;
        }
        final combinedRows = <List<String>>[];
        for (final catId in _selectedCategories) {
          final r = await widget.service.generateCategoryReport(
            categoryId: catId,
            rid: widget.restaurantId,
            range: widget.range,
            orders: widget.orders,
            cur: widget.currency,
          );
          combinedRows.add([r.title, '${r.rows.length} rows', r.kpis.firstOrNull?.value ?? '-']);
        }
        if (mounted) {
          setState(() {
            _previewCols = const ['CATEGORY REPORT', 'RECORDS', 'HEADLINE KPI'];
            _previewRows = combinedRows;
          });
        }
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grouped = _groupedOptional;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.slidersHorizontal,
                size: 18, color: Color(0xFF4338CA)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Custom Report Builder',
                    style: GoogleFonts.poppins(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Build tailored order reports or select category summaries.',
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

        // Mode toggle
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              _modeBtn('customized_orders', 'Customized Orders\nReport'),
              _modeBtn('category_wise', 'Category-Wise\nSummary'),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Step 1
        _stepCard(
          context,
          step: '1',
          title: 'Select Date Range',
          child: Align(
            alignment: Alignment.centerLeft,
            child: ReportsDateRangePill(
              range: widget.range,
              onChanged: widget.onRangeChanged,
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Step 2
        if (_mode == 'customized_orders')
          _stepCard(
            context,
            step: '2',
            title: 'Configure Report Columns',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _selectedOptional =
                            kOptionalBuilderColumns.map((c) => c.id).toSet();
                      }),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Select All Optional'),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          setState(() => _selectedOptional.clear()),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Clear Optional'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF).withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFC7D2FE)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MANDATORY COLUMNS (ALWAYS INCLUDED)',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF3730A3),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: kMandatoryBuilderColumns
                            .map((c) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(LucideIcons.checkSquare,
                                        size: 13, color: Color(0xFF818CF8)),
                                    const SizedBox(width: 4),
                                    Text(
                                      c.label,
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        color: const Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ))
                            .toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ...grouped.entries.map((entry) {
                  final cat = entry.key;
                  final cols = entry.value;
                  final selectedInCat = cols
                      .where((c) => _selectedOptional.contains(c.id))
                      .length;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              cat,
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '$selectedInCat/${cols.length}',
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                        ...cols.map((c) => InkWell(
                              onTap: () => setState(() {
                                if (_selectedOptional.contains(c.id)) {
                                  _selectedOptional.remove(c.id);
                                } else {
                                  _selectedOptional.add(c.id);
                                }
                              }),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  children: [
                                    Icon(
                                      _selectedOptional.contains(c.id)
                                          ? LucideIcons.checkSquare
                                          : LucideIcons.square,
                                      size: 16,
                                      color: _selectedOptional.contains(c.id)
                                          ? const Color(0xFF4338CA)
                                          : context.mutedTextColor,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        c.label,
                                        style:
                                            GoogleFonts.inter(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )),
                      ],
                    ),
                  );
                }),
              ],
            ),
          )
        else
          _stepCard(
            context,
            step: '2',
            title: 'Select Categories',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kReportCategories.map((cat) {
                final sel = _selectedCategories.contains(cat.id);
                return FilterChip(
                  label: Text('${cat.emoji} ${cat.name}'),
                  selected: sel,
                  onSelected: (v) => setState(() {
                    if (v) {
                      _selectedCategories.add(cat.id);
                    } else {
                      _selectedCategories.remove(cat.id);
                    }
                  }),
                );
              }).toList(),
            ),
          ),

        const SizedBox(height: 12),
        // Step 3
        _stepCard(
          context,
          step: '3',
          title: 'Generate Report Preview',
          child: Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton.icon(
              onPressed: _generating ? null : _generate,
              icon: _generating
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(LucideIcons.fileText, size: 15),
              label: const Text('Generate Report'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),

        if (_previewCols.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Preview (${_previewRows.length} rows)',
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => showCsvExportDialog(
                  context,
                  title: 'Custom Report CSV',
                  csvContent: rowsToCsv(_previewCols, _previewRows),
                ),
                icon: const Icon(LucideIcons.download, size: 14),
                label: const Text('Export CSV'),
              ),
            ],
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
                columns: _previewCols
                    .map((c) => DataColumn(
                          label: Text(
                            c,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ))
                    .toList(),
                rows: _previewRows
                    .take(25)
                    .map((r) => DataRow(
                          cells: r
                              .map((cell) => DataCell(Text(
                                    cell,
                                    style: const TextStyle(fontSize: 11.5),
                                  )))
                              .toList(),
                        ))
                    .toList(),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _modeBtn(String id, String label) {
    final active = _mode == id;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _mode = id),
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF4338CA) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : context.mutedTextColor,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepCard(
    BuildContext context, {
    required String step,
    required String title,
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
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0xFF3730A3),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  step,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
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
}
