import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Compact QSR order mode pill selector matching the React Capacitor header:
/// Dine In (`dine_in`), Takeaway (`takeaway`), Delivery (`delivery`), N-C (`nc`).
class QsrModeSelector extends StatelessWidget {
  final String selectedMode;
  final ValueChanged<String> onModeChanged;
  final Map<String, int>? modeCounts;
  final EdgeInsetsGeometry padding;
  final bool compact;

  const QsrModeSelector({
    super.key,
    required this.selectedMode,
    required this.onModeChanged,
    this.modeCounts,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.compact = false,
  });

  static String normalizeMode(String raw) {
    final lower = raw.trim().toLowerCase();
    switch (lower) {
      case 'dinein':
      case 'dine-in':
      case 'dine_in':
        return 'dine_in';
      case 'takeaway':
      case 'take-away':
      case 'take_away':
        return 'takeaway';
      case 'delivery':
        return 'delivery';
      case 'nc':
      case 'n-c':
      case 'non-chargeable':
      case 'non_chargeable':
        return 'nc';
      default:
        return 'dine_in';
    }
  }

  static const List<_ModeOption> _options = [
    _ModeOption(
      key: 'dine_in',
      label: 'Dine In',
      icon: LucideIcons.utensils,
      activeGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0F172A), Color(0xFF4338CA), Color(0xFF7C3AED)],
      ),
      activeShadowColor: Color(0xFF4338CA),
    ),
    _ModeOption(
      key: 'takeaway',
      label: 'Takeaway',
      icon: LucideIcons.shoppingBag,
      activeGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF10B981), Color(0xFF0D9488)],
      ),
      activeShadowColor: Color(0xFF10B981),
    ),
    _ModeOption(
      key: 'delivery',
      label: 'Delivery',
      icon: LucideIcons.bike,
      activeGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2563EB), Color(0xFF0891B2)],
      ),
      activeShadowColor: Color(0xFF2563EB),
    ),
    _ModeOption(
      key: 'nc',
      label: 'N-C',
      icon: LucideIcons.gift,
      activeGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF59E0B), Color(0xFFEA580C)],
      ),
      activeShadowColor: Color(0xFFEA580C),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final normalized = normalizeMode(selectedMode);
    final isDark = context.isDark;
    final inactiveBg = isDark ? AppColors.cardDark : Colors.white;
    final inactiveBorder =
        isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final inactiveText =
        isDark ? AppColors.textMutedDark : const Color(0xFF475569);

    return Padding(
      padding: padding,
      child: Row(
        children: [
          for (var i = 0; i < _options.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: _ModePill(
                option: _options[i],
                isSelected: normalized == _options[i].key,
                count: modeCounts?[_options[i].key],
                compact: compact,
                inactiveBg: inactiveBg,
                inactiveBorder: inactiveBorder,
                inactiveText: inactiveText,
                onTap: () => onModeChanged(_options[i].key),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeOption {
  final String key;
  final String label;
  final IconData icon;
  final LinearGradient activeGradient;
  final Color activeShadowColor;

  const _ModeOption({
    required this.key,
    required this.label,
    required this.icon,
    required this.activeGradient,
    required this.activeShadowColor,
  });
}

class _ModePill extends StatelessWidget {
  final _ModeOption option;
  final bool isSelected;
  final int? count;
  final bool compact;
  final Color inactiveBg;
  final Color inactiveBorder;
  final Color inactiveText;
  final VoidCallback onTap;

  const _ModePill({
    required this.option,
    required this.isSelected,
    required this.count,
    required this.compact,
    required this.inactiveBg,
    required this.inactiveBorder,
    required this.inactiveText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final verticalPad = compact ? 6.0 : 8.0;
    final fg = isSelected ? Colors.white : inactiveText;

    return Semantics(
      button: true,
      selected: isSelected,
      label: option.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: 4,
              vertical: verticalPad,
            ),
            decoration: BoxDecoration(
              gradient: isSelected ? option.activeGradient : null,
              color: isSelected ? null : inactiveBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? Colors.transparent : inactiveBorder,
                width: 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: option.activeShadowColor.withValues(alpha: 0.28),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(option.icon, size: compact ? 12 : 13, color: fg),
                  const SizedBox(width: 4),
                  Text(
                    option.label,
                    maxLines: 1,
                    style: GoogleFonts.poppins(
                      fontSize: compact ? 11 : 11.5,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                      height: 1.1,
                    ),
                  ),
                  if (count != null && count! > 0) ...[
                    const SizedBox(width: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.24)
                            : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$count',
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? Colors.white
                              : const Color(0xFF334155),
                          height: 1.1,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
