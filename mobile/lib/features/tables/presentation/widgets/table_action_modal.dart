import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/table_model.dart';

/// Matches web `src/components/Tables/TableActionModal.tsx`.
class TableActionModal extends StatelessWidget {
  final RestaurantTable table;
  final VoidCallback onPunchPosOrder;
  final VoidCallback onOpenSplitBill;
  final VoidCallback onOpenMergeTransfer;
  final ValueChanged<String> onFireCourse;
  final ValueChanged<String> onSetStatus;

  const TableActionModal({
    super.key,
    required this.table,
    required this.onPunchPosOrder,
    required this.onOpenSplitBill,
    required this.onOpenMergeTransfer,
    required this.onFireCourse,
    required this.onSetStatus,
  });

  static Future<void> show(
    BuildContext context, {
    required RestaurantTable table,
    required VoidCallback onPunchPosOrder,
    required VoidCallback onOpenSplitBill,
    required VoidCallback onOpenMergeTransfer,
    required ValueChanged<String> onFireCourse,
    required ValueChanged<String> onSetStatus,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TableActionModal(
        table: table,
        onPunchPosOrder: onPunchPosOrder,
        onOpenSplitBill: onOpenSplitBill,
        onOpenMergeTransfer: onOpenMergeTransfer,
        onFireCourse: onFireCourse,
        onSetStatus: onSetStatus,
      ),
    );
  }

  String _statusHeadline() {
    switch (table.parsedStatus) {
      case TableStatus.seated:
        return 'Seated (Ordering)';
      case TableStatus.served:
        return 'Food Served (Dining)';
      case TableStatus.billed:
        return 'Bill Presented';
      case TableStatus.reserved:
        return 'Reserved';
      case TableStatus.dirty:
        return 'Needs Bus / Clean';
      case TableStatus.occupied:
        return 'Occupied';
      case TableStatus.available:
        return 'Available';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final order = table.activeOrder;
    final elapsed = table.occupiedMinutes;
    final statusColor = table.statusColor;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: context.borderColor)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: context.mutedTextColor.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF6366F1), Color(0xFF7C3AED)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    table.name.length > 4 ? table.name.substring(0, 4) : table.name,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        RegExp(r'^table\b', caseSensitive: false)
                                .hasMatch(table.name)
                            ? table.name
                            : 'Table ${table.name}',
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      Text(
                        '${table.capacity} Pax • ${table.section ?? "Main Dining"}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusHeadline(),
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Turn time & running total
            if (!table.isAvailable) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.surfaceMutedColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: context.borderColor),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: elapsed > 60
                                  ? AppColors.destructive
                                  : elapsed > 30
                                      ? AppColors.occupied
                                      : AppColors.available,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              LucideIcons.clock,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'TABLE TURN TIME',
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.mutedTextColor,
                                ),
                              ),
                              Text(
                                '$elapsed mins',
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF97316),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              LucideIcons.utensils,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'RUNNING TOTAL',
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.mutedTextColor,
                                ),
                              ),
                              Text(
                                '₹${(order?.total ?? table.activeTotal ?? 0).toStringAsFixed(0)}',
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF059669),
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
              const SizedBox(height: 14),
            ],

            // Running items
            if (order != null && order.items.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Running Items (${order.items.length})',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    'KOT Status',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...order.items.take(8).map(
                    (it) => Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.bgDark : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${it.quantity}x ${it.name}',
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          Text(
                            '₹${it.lineTotal.toStringAsFixed(0)}',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.mutedTextColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: Text(
                              it.status.toUpperCase(),
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 12),

              // Course Firing
              Row(
                children: [
                  const Icon(LucideIcons.flame,
                      size: 14, color: Color(0xFFF97316)),
                  const SizedBox(width: 6),
                  Text(
                    'Kitchen Course Firing:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _CourseBtn(
                      label: 'Starters',
                      color: const Color(0xFFEA580C),
                      onTap: () => onFireCourse('Starters'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CourseBtn(
                      label: 'Mains',
                      color: const Color(0xFFDC2626),
                      onTap: () => onFireCourse('Mains'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CourseBtn(
                      label: 'Dessert',
                      color: const Color(0xFFDB2777),
                      onTap: () => onFireCourse('Dessert'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ] else ...[
              Container(
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                decoration: BoxDecoration(
                  color: context.surfaceMutedColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Table is vacant. Tap "Punch POS Order" to seat guests.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Action Grid
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onPunchPosOrder();
                    },
                    icon: const Icon(LucideIcons.shoppingCart, size: 16),
                    label: const Text('Punch POS Order'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: order != null
                      ? ElevatedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            onOpenSplitBill();
                          },
                          icon: const Icon(LucideIcons.scissors, size: 16),
                          label: const Text('Split Bill Check'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF6D28D9),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        )
                      : OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            onSetStatus('seated');
                          },
                          icon: const Icon(LucideIcons.users, size: 16),
                          label: const Text('Seat Walk-in'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                ),
              ],
            ),
            if (order != null || (!table.isAvailable && !table.isDirty)) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  onOpenMergeTransfer();
                },
                icon: const Icon(LucideIcons.arrowRightLeft, size: 16),
                label: const Text('Shift / Merge / Swap'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
            if (!table.isAvailable) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  onSetStatus('available');
                },
                icon: const Icon(
                  LucideIcons.checkCircle2,
                  size: 16,
                  color: Color(0xFF059669),
                ),
                label: const Text(
                  'Mark Clean & Available',
                  style: TextStyle(color: Color(0xFF059669)),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CourseBtn extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _CourseBtn({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.45)),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(
        'Fire $label',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}
