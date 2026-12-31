import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/reports_models.dart';

/// Date range selector pill matching screenshots 1–4.
class ReportsDateRangePill extends StatelessWidget {
  final DateTimeRange range;
  final ValueChanged<DateTimeRange> onChanged;

  const ReportsDateRangePill({
    super.key,
    required this.range,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('MM/dd/yyyy');
    return InkWell(
      onTap: () async {
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          initialDateRange: range,
        );
        if (picked != null) {
          onChanged(
            DateTimeRange(
              start: DateTime(
                picked.start.year,
                picked.start.month,
                picked.start.day,
              ),
              end: DateTime(
                picked.end.year,
                picked.end.month,
                picked.end.day,
                23,
                59,
                59,
              ),
            ),
          );
        }
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: context.surfaceMutedColor.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.calendar,
              size: 15,
              color: Color(0xFFF97316),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${fmt.format(range.start)} - ${fmt.format(range.end)}',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Date preset pills matching screenshots 5, 7, 8.
class ReportsDatePresetChips extends StatelessWidget {
  final ReportPreset active;
  final ValueChanged<ReportPreset> onSelect;
  final Color activeColor;

  const ReportsDatePresetChips({
    super.key,
    required this.active,
    required this.onSelect,
    this.activeColor = const Color(0xFFEA580C),
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: ReportPreset.values.map((p) {
        final selected = p == active;
        return InkWell(
          onTap: () => onSelect(p),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? activeColor.withValues(alpha: 0.14)
                  : context.cardColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? activeColor.withValues(alpha: 0.45)
                    : context.borderColor,
              ),
            ),
            child: Text(
              p.label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: selected ? activeColor : context.mutedTextColor,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Reusable KPI card matching screenshots 2, 7, 8.
class ReportsKpiCard extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final IconData? icon;
  final Color? iconBg;
  final Color? iconColor;
  final String? subtext;

  const ReportsKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.icon,
    this.iconBg,
    this.iconColor,
    this.subtext,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: icon != null
          ? Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconBg ?? const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: iconColor ?? const Color(0xFF059669),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: context.mutedTextColor,
                        ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: valueColor ?? context.textColor,
                        ),
                      ),
                      if (subtext != null)
                        Text(
                          subtext!,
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
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                    color: context.mutedTextColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: valueColor ?? context.textColor,
                  ),
                ),
                if (subtext != null)
                  Text(
                    subtext!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      color: context.mutedTextColor,
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Export preview + copy CSV dialog (avoids extra native plugins in pubspec).
Future<void> showCsvExportDialog(
  BuildContext context, {
  required String title,
  required String csvContent,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title,
        style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: SelectableText(
            csvContent.length > 3500
                ? '${csvContent.substring(0, 3500)}\n... (truncated preview; full CSV copied)'
                : csvContent,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
        ElevatedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: csvContent));
            if (ctx.mounted) {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  content: Text('CSV copied to clipboard — paste into Excel/Sheets.'),
                ),
              );
            }
          },
          icon: const Icon(LucideIcons.copy, size: 14),
          label: const Text('Copy CSV'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF059669),
            foregroundColor: Colors.white,
          ),
        ),
      ],
    ),
  );
}
