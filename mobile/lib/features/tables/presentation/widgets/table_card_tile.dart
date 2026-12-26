import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/table_model.dart';

/// Matches web `src/components/Tables/TableCard.tsx` & Image 1 mobile card.
class TableCardTile extends StatelessWidget {
  final RestaurantTable table;
  final VoidCallback? onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onReserve;

  const TableCardTile({
    super.key,
    required this.table,
    this.onTap,
    required this.onEdit,
    required this.onDelete,
    this.onReserve,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final statusColor = table.statusColor;
    final showReserve = onReserve != null && table.isAvailable;
    final hasActiveOrder = table.activeOrder != null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? [const Color(0xFF1E293B), const Color(0xFF162032)]
                  : [Colors.white, const Color(0xFFF8FAFC)],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? AppColors.borderDark : const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top row: Name + Status pill
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      table.name,
                      maxLines: 1,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color.lerp(statusColor, Colors.white, 0.18)!,
                          statusColor,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Color.lerp(statusColor, Colors.black, 0.15)!,
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: statusColor.withValues(alpha: 0.28),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(
                      table.statusLabel.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Capacity row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE9EDF3),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.users,
                      size: 13,
                      color: context.mutedTextColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Capacity: ${table.capacity}',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: context.mutedTextColor,
                    ),
                  ),
                  if (hasActiveOrder) ...[
                    const Spacer(),
                    Icon(
                      LucideIcons.clock,
                      size: 12.5,
                      color: table.occupiedMinutes > 60
                          ? AppColors.destructive
                          : table.occupiedMinutes > 30
                              ? AppColors.occupied
                              : AppColors.available,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${table.occupiedMinutes}m',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '₹${table.activeOrder!.total.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF059669),
                      ),
                    ),
                  ],
                ],
              ),

              const SizedBox(height: 14),
              Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.1),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Action Row: Edit | Reserve (purple-pink) | Delete
              Row(
                children: [
                  Expanded(
                    child: _CardActionButton(
                      onTap: onEdit,
                      icon: LucideIcons.edit,
                      iconColor: const Color(0xFF2563EB),
                      bgColors: isDark
                          ? const [Color(0xFF334155), Color(0xFF1E293B)]
                          : const [Color(0xFFF8FAFC), Color(0xFFE9EEF5)],
                      borderColor:
                          isDark ? AppColors.borderDark : const Color(0xFFCBD5E1),
                      semanticLabel: 'Edit ${table.name}',
                    ),
                  ),
                  if (showReserve) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _CardActionButton(
                        onTap: onReserve!,
                        icon: LucideIcons.calendar,
                        iconColor: Colors.white,
                        bgColors: const [Color(0xFF6D28D9), Color(0xFFDB2777)],
                        borderColor: const Color(0xFFBE185D),
                        shadowColor:
                            const Color(0xFFDB2777).withValues(alpha: 0.28),
                        semanticLabel: 'Reserve ${table.name}',
                      ),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CardActionButton(
                      onTap: onDelete,
                      icon: LucideIcons.trash2,
                      iconColor: const Color(0xFFDC2626),
                      bgColors: isDark
                          ? const [Color(0xFF451A1A), Color(0xFF3B1515)]
                          : const [Color(0xFFFFF1F2), Color(0xFFFEE2E2)],
                      borderColor:
                          isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFCA5A5),
                      semanticLabel: 'Delete ${table.name}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardActionButton extends StatelessWidget {
  final VoidCallback onTap;
  final IconData icon;
  final Color iconColor;
  final List<Color> bgColors;
  final Color borderColor;
  final Color? shadowColor;
  final String semanticLabel;

  const _CardActionButton({
    required this.onTap,
    required this.icon,
    required this.iconColor,
    required this.bgColors,
    required this.borderColor,
    this.shadowColor,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Ink(
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: bgColors,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: [
                BoxShadow(
                  color: shadowColor ?? Colors.black.withValues(alpha: 0.06),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Center(
              child: Icon(icon, size: 17, color: iconColor),
            ),
          ),
        ),
      ),
    );
  }
}
