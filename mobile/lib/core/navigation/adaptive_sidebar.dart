import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../access/access_controller.dart';
import '../access/session_actions.dart';
import '../network/supabase_config.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import 'app_navigation_registry.dart';

/// Tablet compact [NavigationRail] for 600–1023 px widths.
class AdaptiveNavigationRail extends StatelessWidget {
  final ShellTab activeTab;
  final ValueChanged<AppNavItem> onItemSelected;
  final VoidCallback onMoreTap;

  const AdaptiveNavigationRail({
    super.key,
    required this.activeTab,
    required this.onItemSelected,
    required this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) {
    final access = AccessController();
    final primaryTabs = AppNavigationRegistry.primaryBottomTabs(access);
    final selectedIdx = primaryTabs.indexWhere((t) => t.shellTab == activeTab);

    return Container(
      width: 82,
      decoration: BoxDecoration(
        color: context.cardColor,
        border: Border(right: BorderSide(color: context.borderColor)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: AppGradients.webHeader,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(LucideIcons.store, color: Colors.white, size: 22),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (var i = 0; i < primaryTabs.length; i++) ...[
                    _RailTile(
                      item: primaryTabs[i],
                      selected: i == selectedIdx,
                      onTap: () => onItemSelected(primaryTabs[i]),
                    ),
                    const SizedBox(height: 8),
                  ],
                  _RailTile(
                    item: const AppNavItem(
                      id: 'more',
                      label: 'More',
                      icon: LucideIcons.moreHorizontal,
                      gradientColors: [Color(0xFF64748B), Color(0xFF475569)],
                      accentColor: Color(0xFF475569),
                      group: AppNavGroup.system,
                    ),
                    selected: false,
                    onTap: onMoreTap,
                  ),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: ThemeController(),
              builder: (ctx, _) => IconButton(
                tooltip: ctx.isDark ? 'Light Mode' : 'Dark Mode',
                onPressed: () => ThemeController().toggleDarkLight(ctx),
                icon: Icon(
                  ctx.isDark ? LucideIcons.sun : LucideIcons.moon,
                  color: ctx.mutedTextColor,
                  size: 20,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Settings',
              onPressed: () => Navigator.pushNamed(context, '/settings'),
              icon: Icon(
                LucideIcons.settings,
                color: context.mutedTextColor,
                size: 20,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  final AppNavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _RailTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: selected ? item.gradient : null,
                color: selected ? null : context.surfaceMutedColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                item.icon,
                size: 20,
                color: selected ? Colors.white : context.mutedTextColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? item.accentColor : context.mutedTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Persistent collapsible desktop/iPad-landscape sidebar mirroring `ImprovedSidebarNavigation.tsx`.
class AdaptiveSidebar extends StatefulWidget {
  final ShellTab activeTab;
  final ValueChanged<AppNavItem> onItemSelected;

  const AdaptiveSidebar({
    super.key,
    required this.activeTab,
    required this.onItemSelected,
  });

  @override
  State<AdaptiveSidebar> createState() => _AdaptiveSidebarState();
}

class _AdaptiveSidebarState extends State<AdaptiveSidebar> {
  bool _collapsed = false;

  static const _groupTitles = {
    AppNavGroup.dashboard: 'Dashboard',
    AppNavGroup.operations: 'Operations',
    AppNavGroup.guestServices: 'Guest Services',
    AppNavGroup.management: 'Management',
    AppNavGroup.system: 'System',
  };

  @override
  Widget build(BuildContext context) {
    final access = AccessController();
    final items = AppNavigationRegistry.accessibleItems(access);
    final brandName = access.restaurantName ?? 'Swadeshi Solutions';
    final user = SupabaseConfig.currentUserOrNull;
    final displayName = access.serverName ??
        user?.email?.split('@').first ??
        (access.userId ?? 'Staff');

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: _collapsed ? 76 : 256,
      decoration: BoxDecoration(
        color: context.cardColor,
        border: Border(right: BorderSide(color: context.borderColor)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            // Brand Header
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: AppGradients.webHeader,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      LucideIcons.store,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                  if (!_collapsed) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        brandName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                    ),
                  ],
                  IconButton(
                    tooltip: _collapsed ? 'Expand sidebar' : 'Collapse sidebar',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _collapsed = !_collapsed),
                    icon: Icon(
                      _collapsed
                          ? LucideIcons.chevronRight
                          : LucideIcons.chevronLeft,
                      size: 18,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: context.borderColor),

            // Grouped Navigation List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                children: [
                  for (final group in AppNavGroup.values) ...[
                    Builder(
                      builder: (ctx) {
                        final groupItems =
                            items.where((i) => i.group == group).toList();
                        if (groupItems.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!_collapsed)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                                child: Text(
                                  _groupTitles[group]!.toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.7,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              ),
                            for (final item in groupItems)
                              _SidebarTile(
                                item: item,
                                collapsed: _collapsed,
                                selected: item.shellTab == widget.activeTab,
                                onTap: () => widget.onItemSelected(item),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),

            // Theme + User Footer
            Divider(height: 1, color: context.borderColor),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  ListenableBuilder(
                    listenable: ThemeController(),
                    builder: (ctx, _) {
                      final darkNow = ctx.isDark;
                      return InkWell(
                        onTap: () => ThemeController().toggleDarkLight(ctx),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: ctx.surfaceMutedColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: _collapsed
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.spaceBetween,
                            children: [
                              if (!_collapsed)
                                Text(
                                  darkNow ? 'Dark Mode' : 'Light Mode',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: ctx.textColor,
                                  ),
                                ),
                              Icon(
                                darkNow ? LucideIcons.sun : LucideIcons.moon,
                                size: 17,
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: _collapsed
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      if (!_collapsed)
                        Expanded(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: context.textColor,
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: 'Sign Out',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => confirmAndSignOut(context),
                        icon: const Icon(
                          LucideIcons.logOut,
                          size: 18,
                          color: AppColors.destructive,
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
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final AppNavItem item;
  final bool collapsed;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.item,
    required this.collapsed,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: collapsed ? item.label : '',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Material(
          color: selected
              ? item.accentColor.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 0 : 10,
                vertical: 8,
              ),
              child: Row(
                mainAxisAlignment: collapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      gradient: selected ? item.gradient : null,
                      color: selected ? null : context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      item.icon,
                      size: 15,
                      color: selected ? Colors.white : context.mutedTextColor,
                    ),
                  ),
                  if (!collapsed) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? item.accentColor
                              : context.textColor,
                        ),
                      ),
                    ),
                    if (!item.isNativeReady)
                      Text(
                        'Soon',
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: context.mutedTextColor,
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
