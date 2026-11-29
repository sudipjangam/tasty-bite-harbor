import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../access/access_controller.dart';
import '../theme/app_theme.dart';
import 'app_navigation_registry.dart';

class MobileNavigationBar extends StatelessWidget {
  final ShellTab currentTab;
  final ValueChanged<ShellTab> onTabSelected;

  const MobileNavigationBar({
    super.key,
    required this.currentTab,
    required this.onTabSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final bg = isDark ? AppColors.cardDark : Colors.white;
    final border = context.borderColor;
    final primaryTabs =
        AppNavigationRegistry.primaryBottomTabs(AccessController());

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: border, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: EdgeInsets.only(
        top: 8,
        left: 6,
        right: 6,
        bottom: MediaQuery.paddingOf(context).bottom + 6,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (final item in primaryTabs)
            Expanded(
              child: _buildItem(
                context: context,
                tab: item.shellTab ?? ShellTab.dashboard,
                icon: item.icon,
                label: item.label,
                gradient: item.gradient,
                accent: item.accentColor,
              ),
            ),
          Expanded(
            child: _buildItem(
              context: context,
              tab: ShellTab.more,
              icon: LucideIcons.moreHorizontal,
              label: 'More',
              gradient: const LinearGradient(
                colors: [Color(0xFF64748B), Color(0xFF475569)],
              ),
              accent: const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItem({
    required BuildContext context,
    required ShellTab tab,
    required IconData icon,
    required String label,
    required LinearGradient gradient,
    required Color accent,
  }) {
    final isSelected = currentTab == tab;
    final isDark = context.isDark;

    return Semantics(
      button: true,
      label: label,
      selected: isSelected,
      child: InkWell(
        onTap: () => onTabSelected(tab),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOut,
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: isSelected ? gradient : null,
                  color: isSelected
                      ? null
                      : (isDark
                          ? AppColors.surfaceMutedDark
                          : AppColors.surfaceMutedLight),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: gradient.colors.first.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: isSelected ? Colors.white : context.mutedTextColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? accent : context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
