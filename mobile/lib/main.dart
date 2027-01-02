import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/access/access_controller.dart';
import 'core/access/biometric_lock_overlay.dart';
import 'core/hardware/thermal_printer_service.dart';
import 'core/navigation/adaptive_sidebar.dart';
import 'core/navigation/app_navigation_registry.dart';
import 'core/navigation/mobile_navigation_bar.dart';
import 'core/navigation/more_launcher_sheet.dart';
import 'core/network/supabase_config.dart';
import 'core/offline/connectivity_service.dart';
import 'core/offline/offline_status_banner.dart';
import 'core/offline/offline_sync_manager.dart';
import 'core/responsive/responsive_layout.dart';
import 'core/services/app_update_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/aggregators/presentation/aggregators_screen.dart';
import 'features/ai/presentation/ai_assistant_screen.dart';
import 'features/auth/presentation/sign_in_screen.dart';
import 'features/customers/presentation/customers_screen.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/expenses/presentation/expenses_screen.dart';
import 'features/financial/presentation/financial_screen.dart';
import 'features/franchise/presentation/franchise_screen.dart';
import 'features/housekeeping/presentation/housekeeping_screen.dart';
import 'features/inventory/presentation/inventory_screen.dart';
import 'features/kitchen/presentation/kds_screen.dart';
import 'features/marketing/presentation/marketing_screen.dart';
import 'features/menu/presentation/menu_management_screen.dart';
import 'features/nc_orders/presentation/nc_orders_screen.dart';
import 'features/orders/presentation/orders_screen.dart';
import 'features/pos/bloc/cart_bloc.dart';
import 'features/pos/presentation/quickserve_pos_screen.dart';
import 'features/quickserve/presentation/quickserve_counter_screen.dart';
import 'features/recipes/presentation/recipe_management_screen.dart';
import 'features/reports/presentation/reports_screen.dart';
import 'features/analytics/presentation/analytics_screen.dart';
import 'features/reservations/presentation/reservations_screen.dart';
import 'features/rooms/presentation/rooms_screen.dart';
import 'features/security/presentation/security_screen.dart';
import 'features/settings/presentation/settings_screen.dart';
import 'features/staff/presentation/staff_screen.dart';
import 'features/suppliers/presentation/suppliers_screen.dart';
import 'features/tables/presentation/tables_screen.dart';
import 'features/users/presentation/users_roles_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize independent local services in parallel for faster cold start
  await Future.wait([
    ThemeController().init(),
    OfflineSyncManager().init(),
    ConnectivityService().init(),
  ]);

  // Initialize Supabase PKCE Client
  try {
    await SupabaseConfig.initialize();
  } catch (e) {
    debugPrint('[Main] Supabase init warning: $e');
  }

  // Single unified wake handler: ensures session freshness before flushing offline queue.
  ConnectivityService().onWake = () async {
    final online = ConnectivityService().isOnline.value ||
        await ConnectivityService().refresh();
    if (!online) return;
    final hasSession = await SupabaseConfig.ensureFreshSession();
    if (hasSession) {
      await OfflineSyncManager().flushQueue();
    }
  };

  // Derive access state from authenticated Supabase session (hydrate cached snapshot instantly, refresh in background)
  final session = SupabaseConfig.client.auth.currentSession;
  final access = AccessController();

  if (session != null) {
    final user = session.user;
    final isAdmin = user.appMetadata['role'] == 'admin' ||
        user.userMetadata?['role'] == 'owner';
    final restaurantId = user.userMetadata?['restaurant_id']?.toString();

    final hasCache = await access.hydrateFromCache(user.id, restaurantId);
    if (hasCache) {
      // Paint first frame immediately; refresh access & flush queue in background
      Future.microtask(() async {
        await access.loadUserAccess(user.id, restaurantId, hasFullAccess: isAdmin);
        if (ConnectivityService().isOnline.value) {
          final hasSession = await SupabaseConfig.ensureFreshSession();
          if (hasSession) await OfflineSyncManager().flushQueue();
        }
      });
    } else {
      await access.loadUserAccess(
        user.id,
        restaurantId,
        hasFullAccess: isAdmin,
      );
      if (ConnectivityService().isOnline.value) {
        unawaited(
          SupabaseConfig.ensureFreshSession().then((ok) {
            if (ok) OfflineSyncManager().flushQueue();
          }),
        );
      }
    }
  } else {
    access.clear();
  }

  runApp(const SwadeshiPosApp());
}

class SwadeshiPosApp extends StatelessWidget {
  const SwadeshiPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    final hasSession = SupabaseConfig.client.auth.currentSession != null;

    return MultiBlocProvider(
      providers: [
        BlocProvider<CartBloc>(create: (context) => CartBloc()),
      ],
      child: ListenableBuilder(
        listenable: ThemeController(),
        builder: (context, _) {
          return MaterialApp(
            title: 'Swadeshi Solutions POS',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeController().themeMode,
            home: hasSession ? const MainNavigationShell() : const SignInScreen(),
            routes: {
              '/signin': (context) => const SignInScreen(),
              '/settings': (context) => const SettingsScreen(),
              '/tables': (context) => const TablesScreen(),
              '/menu': (context) => const MenuManagementScreen(),
              '/recipes': (context) => const RecipeManagementScreen(),
              '/inventory': (context) => const InventoryScreen(),
              '/quickserve': (context) => const QuickServeCounterScreen(),
              '/customers': (context) => const CustomersScreen(),
              '/staff': (context) => const StaffScreen(initialTab: 0),
              '/shifts': (context) => const StaffScreen(initialTab: 2),
              '/reports': (context) => const ReportsScreen(initialTab: 0),
              '/analytics': (context) => const AnalyticsScreen(),
              '/reservations': (context) => const ReservationsScreen(),
              '/aggregators': (context) => const AggregatorsScreen(),
              '/nc-orders': (context) => const NCOrdersScreen(),
              '/kitchen-tv': (context) => const KDSScreen(initialTvMode: true),
              '/rooms': (context) => const RoomsScreen(),
              '/housekeeping': (context) => const HousekeepingScreen(),
              '/expenses': (context) => const ExpensesScreen(),
              '/financial': (context) => const FinancialScreen(),
              '/suppliers': (context) => const SuppliersScreen(),
              '/marketing': (context) => const MarketingScreen(),
              '/users': (context) => const UsersRolesScreen(),
              '/security': (context) => const SecurityScreen(),
              '/ai': (context) => const AiAssistantScreen(),
              '/franchise': (context) => const FranchiseScreen(),
            },
          );
        },
      ),
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell>
    with WidgetsBindingObserver {
  static const _storage = FlutterSecureStorage();
  ShellTab _currentTab = ShellTab.dashboard;
  // Eagerly mount Dashboard (0) and Orders (2) so live QR chime & cancel alerts stay active from cold start.
  final Set<int> _mountedTabs = {0, 2};
  bool _biometricLocked = false;
  bool _biometricEnabled = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkBiometricStartup();
    ThermalPrinterService().initPreferences().then((_) {
      ThermalPrinterService().autoReconnect();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkAppUpdates());
  }

  Future<void> _checkAppUpdates() async {
    final status = await AppUpdateService.checkForUpdates();
    if (!mounted || status == null) return;
    if (status.isMandatory || status.isUpdateAvailable) {
      await AppUpdateService.showUpdateDialog(context, status);
    }
  }

  Future<void> _checkBiometricStartup() async {
    try {
      final enabled =
          (await _storage.read(key: 'biometric_lock_enabled')) == 'true';
      if (mounted && enabled) {
        setState(() {
          _biometricEnabled = true;
          _biometricLocked = true;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _backgroundedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final bg = _backgroundedAt;
      final bgElapsed =
          bg != null ? DateTime.now().difference(bg) : Duration.zero;
      if (bgElapsed >= ConnectivityService.minBackgroundWakeDuration) {
        ThermalPrinterService().autoReconnect();
      }
      ConnectivityService().refresh().then((online) {
        if (!online) return;
        if (bgElapsed >= ConnectivityService.minBackgroundWakeDuration) {
          ConnectivityService().triggerWakeRecovery(reason: 'resume');
        } else {
          OfflineSyncManager().flushQueue();
        }
      });
      _checkResumeBiometricLock();
    }
  }

  Future<void> _checkResumeBiometricLock() async {
    final bg = _backgroundedAt;
    _backgroundedAt = null;
    if (bg == null) return;
    final elapsed = DateTime.now().difference(bg).inSeconds;
    if (elapsed < 30) return;

    try {
      final enabled = _biometricEnabled ||
          (await _storage.read(key: 'biometric_lock_enabled')) == 'true';
      if (enabled && mounted) {
        setState(() {
          _biometricEnabled = true;
          _biometricLocked = true;
        });
      }
    } catch (_) {}
  }

  void _handleNavItem(AppNavItem item) {
    if (item.shellTab != null) {
      setState(() => _currentTab = item.shellTab!);
      return;
    }
    if (item.route != null && item.isNativeReady) {
      Navigator.pushNamed(context, item.route!);
      return;
    }
    _showUpcomingModuleDialog(item);
  }

  void _showUpcomingModuleDialog(AppNavItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: item.gradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(item.icon, color: Colors.white, size: 28),
            ),
            const SizedBox(height: 14),
            Text(
              item.label,
              style: GoogleFonts.poppins(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.subtitle ?? 'Scheduled for upcoming native module rollout.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: ctx.mutedTextColor,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Native Flutter Parity Scheduled',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _openMoreLauncher() {
    MoreLauncherSheet.show(
      context,
      activeTab: _currentTab,
      onItemSelected: _handleNavItem,
    );
  }

  Widget _buildTabContent() {
    final tabIdx = _currentTab == ShellTab.more ? 0 : _currentTab.index;
    _mountedTabs.add(tabIdx);
    return IndexedStack(
      index: tabIdx,
      children: [
        _mountedTabs.contains(0)
            ? DashboardScreen(
                onNavigateToPos: () => setState(() => _currentTab = ShellTab.pos),
                onNavigateToOrders: () =>
                    setState(() => _currentTab = ShellTab.orders),
                onNavigateToKitchen: () =>
                    setState(() => _currentTab = ShellTab.kitchen),
                onNavigateToCheckTables: () =>
                    Navigator.pushNamed(context, '/tables'),
              )
            : const SizedBox.shrink(),
        _mountedTabs.contains(1)
            ? const QuickServePosScreen()
            : const SizedBox.shrink(),
        _mountedTabs.contains(2)
            ? const OrdersScreen()
            : const SizedBox.shrink(),
        _mountedTabs.contains(3)
            ? TickerMode(
                enabled: tabIdx == 3,
                child: const KDSScreen(),
              )
            : const SizedBox.shrink(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_biometricLocked) {
      return BiometricLockOverlay(
        onUnlocked: () => setState(() => _biometricLocked = false),
      );
    }

    return ListenableBuilder(
      listenable: AccessController(),
      builder: (context, _) {
        final contentWithBanner = Column(
          children: [
            const OfflineStatusBanner(),
            Expanded(child: _buildTabContent()),
          ],
        );

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => ConnectivityService().markUserInteraction(),
          child: ResponsiveBuilder(
          mobile: (ctx, _) => Scaffold(
            backgroundColor: ctx.bgColor,
            body: contentWithBanner,
            bottomNavigationBar: MobileNavigationBar(
              currentTab: _currentTab,
              onTabSelected: (tab) {
                if (tab == ShellTab.more) {
                  _openMoreLauncher();
                } else {
                  setState(() => _currentTab = tab);
                }
              },
            ),
          ),
          tablet: (ctx, _) => Scaffold(
            backgroundColor: ctx.bgColor,
            body: Row(
              children: [
                AdaptiveNavigationRail(
                  activeTab: _currentTab,
                  onItemSelected: _handleNavItem,
                  onMoreTap: _openMoreLauncher,
                ),
                Expanded(child: contentWithBanner),
              ],
            ),
          ),
          desktop: (ctx, _) => Scaffold(
            backgroundColor: ctx.bgColor,
            body: Row(
              children: [
                AdaptiveSidebar(
                  activeTab: _currentTab,
                  onItemSelected: _handleNavItem,
                ),
                Expanded(child: contentWithBanner),
              ],
            ),
          ),
        ),
        );
      },
    );
  }
}
