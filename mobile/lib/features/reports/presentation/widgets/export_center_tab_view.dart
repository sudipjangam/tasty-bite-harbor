import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/reports_service.dart';
import '../../models/reports_models.dart';
import 'reports_shared.dart';

/// Mirror of web `ExportCenter.tsx` (screenshot 4).
class ExportCenterTabView extends StatefulWidget {
  final String restaurantId;
  final DateTimeRange range;
  final ValueChanged<DateTimeRange> onRangeChanged;
  final ReportsService service;

  const ExportCenterTabView({
    super.key,
    required this.restaurantId,
    required this.range,
    required this.onRangeChanged,
    required this.service,
  });

  @override
  State<ExportCenterTabView> createState() => _ExportCenterTabViewState();
}

class _ExportCenterTabViewState extends State<ExportCenterTabView> {
  String? _exportingId;

  Future<void> _exportTable(ExportTableDef table, String format) async {
    if (widget.restaurantId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No restaurant selected.')),
      );
      return;
    }
    setState(() => _exportingId = table.id);
    try {
      final rows = await widget.service.fetchTable(
        table.tableName,
        widget.restaurantId,
        range: table.dateFiltered ? widget.range : null,
      );
      if (!mounted) return;
      if (rows.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No records found in ${table.name}.')),
        );
        return;
      }
      const hidden = {'id', 'restaurant_id', 'created_by', 'updated_at'};
      final headers = rows.first.keys
          .where((k) => !hidden.contains(k))
          .toList();
      final dataRows = rows
          .map((r) => headers.map((h) => (r[h] ?? '').toString()).toList())
          .toList();
      final csv = rowsToCsv(headers, dataRows);
      await showCsvExportDialog(
        context,
        title: '${table.name} (${format.toUpperCase()}) — ${rows.length} rows',
        csvContent: csv,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.database,
                size: 18, color: Color(0xFF312E81)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Export Center',
                    style: GoogleFonts.poppins(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Export raw data from any table in CSV or Excel format',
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

        // Date Range Filter card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Date Range Filter',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Applied to Orders, Expenses, and Reservations',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: context.mutedTextColor,
                ),
              ),
              const SizedBox(height: 10),
              ReportsDateRangePill(
                range: widget.range,
                onChanged: widget.onRangeChanged,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        ...kExportableTables.map((t) {
          final busy = _exportingId == t.id;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.name,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  t.description,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            busy ? null : () => _exportTable(t, 'csv'),
                        icon: busy
                            ? const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(LucideIcons.fileText, size: 14),
                        label: const Text('CSV'),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            busy ? null : () => _exportTable(t, 'excel'),
                        icon: const Icon(LucideIcons.fileSpreadsheet, size: 14),
                        label: const Text('Excel'),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),

        // Export Notes card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF).withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFC7D2FE)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.info,
                      size: 15, color: Color(0xFF3730A3)),
                  const SizedBox(width: 6),
                  Text(
                    'Export Notes',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1E1B4B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '• CSV files can be opened in any spreadsheet application\n'
                '• Date range filter applies only to time-based tables\n'
                '• Large exports are capped at 1,000 rows on mobile for fast loading',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  height: 1.45,
                  color: const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
