import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/bill_matching_utils.dart';
import '../../models/inventory_item_model.dart';

/// Matches web `src/components/Inventory/InventoryAlerts.tsx` & Image 7.
class InventoryAlertsTab extends StatelessWidget {
  final List<InventoryAlertModel> alerts;
  final bool isLoading;
  final Future<void> Function(String alertId) onDismissOne;
  final Future<void> Function() onDismissAll;

  const InventoryAlertsTab({
    super.key,
    required this.alerts,
    this.isLoading = false,
    required this.onDismissOne,
    required this.onDismissAll,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (alerts.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF0FDF4), Color(0xFFECFDF5)],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFD1FAE5)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Color(0xFFDCFCE7),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.check,
                size: 32,
                color: Color(0xFF16A34A),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'All Clear!',
              style: GoogleFonts.poppins(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'No inventory alerts at this time. All items are properly stocked.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: const Color(0xFF475569),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF97316), Color(0xFFEF4444)],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                LucideIcons.alertTriangle,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Inventory Alerts',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    '${alerts.length} item${alerts.length == 1 ? "" : "s"} need attention',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: onDismissAll,
              icon: const Icon(LucideIcons.checkCheck, size: 15),
              label: const Text('Dismiss All'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ...alerts.map((alert) {
          final isOos = alert.alertType == 'out_of_stock';
          final isReorder = alert.alertType == 'reorder_suggested';
          final accent = isOos
              ? const Color(0xFFEF4444)
              : isReorder
                  ? const Color(0xFF2563EB)
                  : const Color(0xFFEAB308);
          final dt = DateTime.tryParse(alert.createdAt);

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border(
                left: BorderSide(color: accent, width: 4),
              ),
            ),
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(LucideIcons.alertTriangle, size: 17, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            alert.itemName,
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              alert.alertType.replaceAll('_', ' ').toUpperCase(),
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        alert.message,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _miniChip(
                            'Current: ${BillMatchingUtils.formatQty(alert.itemQuantity)} ${alert.itemUnit}',
                          ),
                          if (alert.reorderLevel != null)
                            _miniChip(
                              'Reorder at: ${BillMatchingUtils.formatQty(alert.reorderLevel!)} ${alert.itemUnit}',
                            ),
                        ],
                      ),
                      if (dt != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal()),
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => onDismissOne(alert.id),
                  icon: const Icon(LucideIcons.check, color: Color(0xFF16A34A)),
                  tooltip: 'Dismiss',
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _miniChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF1E293B),
        ),
      ),
    );
  }
}
