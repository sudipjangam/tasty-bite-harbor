import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../access/access_controller.dart';

enum AppNavGroup { dashboard, operations, guestServices, management, system }

enum ShellTab { dashboard, pos, orders, kitchen, more }

/// Definition of a single application module mirroring web navigation.
class AppNavItem {
  final String id;
  final String label;
  final IconData icon;
  final List<Color> gradientColors;
  final Color accentColor;
  final AppNavGroup group;
  final ShellTab? shellTab;
  final String? route;
  final String? requiredPermission;
  final String? subscriptionComponent;
  final bool adminOnly;
  final bool isNativeReady;
  final String? subtitle;

  const AppNavItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.gradientColors,
    required this.accentColor,
    required this.group,
    this.shellTab,
    this.route,
    this.requiredPermission,
    this.subscriptionComponent,
    this.adminOnly = false,
    this.isNativeReady = false,
    this.subtitle,
  });

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: gradientColors,
      );
}

/// Central registry matching `mobile-navigation.tsx` & `ImprovedSidebarNavigation.tsx`.
class AppNavigationRegistry {
  static const List<AppNavItem> allItems = [
    AppNavItem(
      id: 'dashboard',
      label: 'Dashboard',
      subtitle: 'Live revenue, KPIs & recent orders',
      icon: LucideIcons.home,
      gradientColors: [Color(0xFF8B5CF6), Color(0xFF9333EA)],
      accentColor: Color(0xFF7C3AED),
      group: AppNavGroup.dashboard,
      shellTab: ShellTab.dashboard,
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'qsr-pos',
      label: 'QSR POS',
      subtitle: 'Tables, takeaway, delivery & NC billing',
      icon: LucideIcons.zap,
      gradientColors: [Color(0xFFF59E0B), Color(0xFFEA580C)],
      accentColor: Color(0xFFD97706),
      group: AppNavGroup.operations,
      shellTab: ShellTab.pos,
      requiredPermission: 'orders.view',
      subscriptionComponent: 'qsr-pos',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'orders',
      label: 'Orders',
      subtitle: 'Active, held & completed bills',
      icon: LucideIcons.shoppingCart,
      gradientColors: [Color(0xFF3B82F6), Color(0xFF4F46E5)],
      accentColor: Color(0xFF2563EB),
      group: AppNavGroup.operations,
      shellTab: ShellTab.orders,
      requiredPermission: 'orders.view',
      subscriptionComponent: 'orders',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'kitchen',
      label: 'Kitchen',
      subtitle: 'Live KDS tickets & prep status',
      icon: LucideIcons.chefHat,
      gradientColors: [Color(0xFFF97316), Color(0xFFEF4444)],
      accentColor: Color(0xFFEA580C),
      group: AppNavGroup.operations,
      shellTab: ShellTab.kitchen,
      requiredPermission: 'kitchen.view',
      subscriptionComponent: 'kitchen.kds',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'kitchen-tv',
      label: 'Kitchen TV',
      subtitle: 'Fullscreen dark TV KDS layout',
      icon: LucideIcons.tv,
      gradientColors: [Color(0xFF0F172A), Color(0xFF334155)],
      accentColor: Color(0xFF475569),
      group: AppNavGroup.operations,
      route: '/kitchen-tv',
      requiredPermission: 'kitchen.view',
      subscriptionComponent: 'kitchen.kds',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'nc-orders',
      label: 'NC Orders',
      subtitle: 'Complimentary orders & reasons',
      icon: LucideIcons.ban,
      gradientColors: [Color(0xFFF59E0B), Color(0xFFB45309)],
      accentColor: Color(0xFFD97706),
      group: AppNavGroup.operations,
      route: '/nc-orders',
      requiredPermission: 'orders.view',
      subscriptionComponent: 'orders',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'tables',
      label: 'Tables',
      subtitle: 'Floor sections & occupancy',
      icon: LucideIcons.mapPin,
      gradientColors: [Color(0xFF06B6D4), Color(0xFF2563EB)],
      accentColor: Color(0xFF0891B2),
      group: AppNavGroup.operations,
      route: '/tables',
      requiredPermission: 'tables.view',
      subscriptionComponent: 'tables',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'menu',
      label: 'Menu',
      subtitle: 'Catalog, pricing & 86 toggles',
      icon: LucideIcons.utensilsCrossed,
      gradientColors: [Color(0xFFF59E0B), Color(0xFFF97316)],
      accentColor: Color(0xFFD97706),
      group: AppNavGroup.operations,
      route: '/menu',
      requiredPermission: 'menu.view',
      subscriptionComponent: 'menu',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'recipes',
      label: 'Recipes',
      subtitle: 'Portions & food cost analysis',
      icon: LucideIcons.bookOpen,
      gradientColors: [Color(0xFF84CC16), Color(0xFF16A34A)],
      accentColor: Color(0xFF65A30D),
      group: AppNavGroup.operations,
      route: '/recipes',
      requiredPermission: 'menu.view',
      subscriptionComponent: 'recipes',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'inventory',
      label: 'Inventory',
      subtitle: 'Stock counts & barcode scanning',
      icon: LucideIcons.package,
      gradientColors: [Color(0xFFD946EF), Color(0xFFDB2777)],
      accentColor: Color(0xFFC026D3),
      group: AppNavGroup.operations,
      route: '/inventory',
      requiredPermission: 'inventory.view',
      subscriptionComponent: 'inventory',
      isNativeReady: true,
    ),
    // Phase 2-5 Parity Modules
    AppNavItem(
      id: 'quickserve-pos',
      label: 'QuickServe',
      subtitle: 'Counter-first billing & summary',
      icon: LucideIcons.store,
      gradientColors: [Color(0xFF10B981), Color(0xFF0D9488)],
      accentColor: Color(0xFF059669),
      group: AppNavGroup.operations,
      route: '/quickserve',
      requiredPermission: 'orders.view',
      subscriptionComponent: 'quickserve',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'aggregators',
      label: 'Delivery',
      subtitle: 'Swiggy, Zomato & magicpin',
      icon: LucideIcons.globe,
      gradientColors: [Color(0xFFF97316), Color(0xFFD97706)],
      accentColor: Color(0xFFEA580C),
      group: AppNavGroup.operations,
      route: '/aggregators',
      requiredPermission: 'orders.view',
      subscriptionComponent: 'aggregators.view',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'rooms',
      label: 'Rooms',
      subtitle: 'Hotel check-ins & room service',
      icon: LucideIcons.bed,
      gradientColors: [Color(0xFF0EA5E9), Color(0xFF0891B2)],
      accentColor: Color(0xFF0284C7),
      group: AppNavGroup.guestServices,
      route: '/rooms',
      requiredPermission: 'rooms.view',
      subscriptionComponent: 'rooms',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'reservations',
      label: 'Reservations',
      subtitle: 'Bookings & table waitlist',
      icon: LucideIcons.calendar,
      gradientColors: [Color(0xFFF43F5E), Color(0xFFDB2777)],
      accentColor: Color(0xFFE11D48),
      group: AppNavGroup.guestServices,
      route: '/reservations',
      requiredPermission: 'reservations.view',
      subscriptionComponent: 'reservations',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'housekeeping',
      label: 'Housekeeping',
      subtitle: 'Room status & maintenance',
      icon: LucideIcons.sparkles,
      gradientColors: [Color(0xFF14B8A6), Color(0xFF059669)],
      accentColor: Color(0xFF0D9488),
      group: AppNavGroup.guestServices,
      route: '/housekeeping',
      requiredPermission: 'housekeeping.view',
      subscriptionComponent: 'rooms.housekeeping',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'customers',
      label: 'Customers',
      subtitle: 'CRM, loyalty & pay-later ledger',
      icon: LucideIcons.users,
      gradientColors: [Color(0xFF6366F1), Color(0xFF9333EA)],
      accentColor: Color(0xFF4F46E5),
      group: AppNavGroup.management,
      route: '/customers',
      requiredPermission: 'customers.view',
      subscriptionComponent: 'customers',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'marketing',
      label: 'Marketing',
      subtitle: 'Campaigns & loyalty offers',
      icon: LucideIcons.target,
      gradientColors: [Color(0xFFEC4899), Color(0xFFE11D48)],
      accentColor: Color(0xFFDB2777),
      group: AppNavGroup.management,
      route: '/marketing',
      requiredPermission: 'customers.view',
      subscriptionComponent: 'marketing',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'staff',
      label: 'Staff',
      subtitle: 'Team directory & attendance',
      icon: LucideIcons.userCheck,
      gradientColors: [Color(0xFF2563EB), Color(0xFF7C3AED)],
      accentColor: Color(0xFF2563EB),
      group: AppNavGroup.management,
      route: '/staff',
      requiredPermission: 'staff.view',
      subscriptionComponent: 'staff',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'shifts',
      label: 'Shifts',
      subtitle: 'Shift scheduling & time clock',
      icon: LucideIcons.clock,
      gradientColors: [Color(0xFF4F46E5), Color(0xFF1D4ED8)],
      accentColor: Color(0xFF4338CA),
      group: AppNavGroup.management,
      route: '/shifts',
      requiredPermission: 'staff.update',
      subscriptionComponent: 'staff',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'analytics',
      label: 'Analytics',
      subtitle: 'Sales trends & peak hours',
      icon: LucideIcons.barChart3,
      gradientColors: [Color(0xFFA855F7), Color(0xFF4F46E5)],
      accentColor: Color(0xFF9333EA),
      group: AppNavGroup.management,
      route: '/analytics',
      requiredPermission: 'analytics.view',
      subscriptionComponent: 'reports.analytics',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'financial',
      label: 'Financial',
      subtitle: 'P&L, GST & daily ledger',
      icon: LucideIcons.dollarSign,
      gradientColors: [Color(0xFF22C55E), Color(0xFF059669)],
      accentColor: Color(0xFF16A34A),
      group: AppNavGroup.management,
      route: '/financial',
      requiredPermission: 'financial.view',
      subscriptionComponent: 'financial',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'reports',
      label: 'Reports',
      subtitle: 'Daily summary & GST exports',
      icon: LucideIcons.fileText,
      gradientColors: [Color(0xFF64748B), Color(0xFF4B5563)],
      accentColor: Color(0xFF475569),
      group: AppNavGroup.management,
      route: '/reports',
      requiredPermission: 'analytics.view',
      subscriptionComponent: 'reports',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'expenses',
      label: 'Expenses',
      subtitle: 'Vendor payouts & petty cash',
      icon: LucideIcons.receipt,
      gradientColors: [Color(0xFF9333EA), Color(0xFF4338CA)],
      accentColor: Color(0xFF7E22CE),
      group: AppNavGroup.management,
      route: '/expenses',
      requiredPermission: 'financial.view',
      subscriptionComponent: 'expenses',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'suppliers',
      label: 'Suppliers',
      subtitle: 'Vendors & purchase orders',
      icon: LucideIcons.truck,
      gradientColors: [Color(0xFFD97706), Color(0xFFCA8A04)],
      accentColor: Color(0xFFB45309),
      group: AppNavGroup.management,
      route: '/suppliers',
      requiredPermission: 'inventory.view',
      subscriptionComponent: 'suppliers',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'ai',
      label: 'AI Assistant',
      subtitle: 'Smart insights & helper',
      icon: LucideIcons.messageSquare,
      gradientColors: [Color(0xFF22D3EE), Color(0xFF3B82F6)],
      accentColor: Color(0xFF0284C7),
      group: AppNavGroup.system,
      route: '/ai',
      requiredPermission: 'dashboard.view',
      subscriptionComponent: 'ai',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'users',
      label: 'Users & Roles',
      subtitle: 'Staff accounts & permissions',
      icon: LucideIcons.userPlus,
      gradientColors: [Color(0xFF7C3AED), Color(0xFF6D28D9)],
      accentColor: Color(0xFF6D28D9),
      group: AppNavGroup.system,
      route: '/users',
      requiredPermission: 'users.manage',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'security',
      label: 'Security',
      subtitle: 'Audit logs & terminal lock',
      icon: LucideIcons.shield,
      gradientColors: [Color(0xFF475569), Color(0xFF3F3F46)],
      accentColor: Color(0xFF334155),
      group: AppNavGroup.system,
      route: '/security',
      requiredPermission: 'audit.view',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'franchise',
      label: 'Outlets',
      subtitle: 'Switch franchise locations',
      icon: LucideIcons.building2,
      gradientColors: [Color(0xFF0284C7), Color(0xFF4F46E5)],
      accentColor: Color(0xFF0369A1),
      group: AppNavGroup.system,
      route: '/franchise',
      requiredPermission: 'dashboard.view',
      isNativeReady: true,
    ),
    AppNavItem(
      id: 'settings',
      label: 'Settings',
      subtitle: 'Printer, theme, UPI & terminal',
      icon: LucideIcons.settings,
      gradientColors: [Color(0xFF6B7280), Color(0xFF475569)],
      accentColor: Color(0xFF475569),
      group: AppNavGroup.system,
      route: '/settings',
      isNativeReady: true,
    ),
  ];

  static const _systemComponents = {
    'dashboard',
    'users_permissions.user_access',
    'users_permissions.permission_management',
    'settings',
    'settings.security',
    'platform-admin',
  };

  /// Mirrors web `hasPermissionForItem` using [AccessController].
  static List<AppNavItem> accessibleItems(AccessController access) {
    return allItems.where((item) {
      if (access.isSuperAdmin) return true;
      if (item.adminOnly) return false;

      if (item.requiredPermission != null &&
          !access.hasPermission(item.requiredPermission!)) {
        return false;
      }

      if (item.subscriptionComponent != null &&
          !_systemComponents.contains(item.subscriptionComponent)) {
        if (!access.hasSubscriptionAccess(item.subscriptionComponent!)) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  /// Items allowed by user's role but locked by the restaurant's subscription plan.
  static List<AppNavItem> lockedSubscriptionItems(AccessController access) {
    if (access.isSuperAdmin) return const [];
    return allItems.where((item) {
      if (item.adminOnly) return false;
      if (item.requiredPermission != null &&
          !access.hasPermission(item.requiredPermission!)) {
        return false;
      }
      if (item.subscriptionComponent == null ||
          _systemComponents.contains(item.subscriptionComponent)) {
        return false;
      }
      return !access.hasSubscriptionAccess(item.subscriptionComponent!);
    }).toList();
  }

  static List<AppNavItem> primaryBottomTabs(AccessController access) {
    final accessible = accessibleItems(access);
    const priorityIds = ['dashboard', 'qsr-pos', 'orders', 'kitchen'];
    return priorityIds
        .map((id) => accessible.where((i) => i.id == id).firstOrNull)
        .whereType<AppNavItem>()
        .toList();
  }
}
