import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/access/access_controller.dart';
import 'package:swadeshi_pos/core/navigation/adaptive_sidebar.dart';
import 'package:swadeshi_pos/core/navigation/app_navigation_registry.dart';
import 'package:swadeshi_pos/core/navigation/mobile_navigation_bar.dart';
import 'package:swadeshi_pos/core/navigation/more_launcher_sheet.dart';
import 'package:swadeshi_pos/core/responsive/responsive_layout.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/core/theme/theme_controller.dart';
import 'package:swadeshi_pos/features/settings/presentation/settings_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('ThemeController & AppTheme', () {
    test('defaults to ThemeMode.light and switches cleanly', () async {
      final controller = ThemeController();
      expect(controller.themeMode, equals(ThemeMode.light));

      await controller.setThemeMode(ThemeMode.dark);
      expect(controller.themeMode, equals(ThemeMode.dark));

      await controller.setThemeMode(ThemeMode.system);
      expect(controller.themeMode, equals(ThemeMode.system));

      await controller.setThemeMode(ThemeMode.light);
      expect(controller.themeMode, equals(ThemeMode.light));
    });

    testWidgets('provides both light and dark ThemeData', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.light,
          home: const Scaffold(body: SizedBox()),
        ),
      );
      expect(AppTheme.lightTheme.brightness, equals(Brightness.light));
      expect(AppTheme.darkTheme.brightness, equals(Brightness.dark));
    });
  });

  group('ResponsiveBreakpoints & Navigation Registry', () {
    test('classifies mobile, tablet, desktop, and POS split thresholds', () {
      expect(ResponsiveBreakpoints.ofWidth(390), equals(DeviceSize.mobile));
      expect(ResponsiveBreakpoints.ofWidth(768), equals(DeviceSize.tablet));
      expect(ResponsiveBreakpoints.ofWidth(1280), equals(DeviceSize.desktop));

      expect(ResponsiveBreakpoints.isWidePos(800), isFalse);
      expect(ResponsiveBreakpoints.isWidePos(840), isTrue);

      expect(
        ResponsiveBreakpoints.gridColumns(390, minTileWidth: 180),
        equals(2),
      );
      expect(
        ResponsiveBreakpoints.gridColumns(900, minTileWidth: 180),
        equals(5),
      );
    });

    test('primaryBottomTabs yields 4 core operational tabs', () {
      final access = AccessController();
      final tabs = AppNavigationRegistry.primaryBottomTabs(access);
      expect(tabs.isNotEmpty, isTrue);
      expect(tabs.length, lessThanOrEqualTo(4));
    });
  });

  group('Responsive Shell Widgets', () {
    testWidgets('ResponsiveBuilder switches layouts across phone/tablet/desktop',
        (tester) async {
      Future<void> pumpAtSize(Size size) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            home: ResponsiveBuilder(
              mobile: (_, _) => Scaffold(
                body: const Center(child: Text('mobile-view')),
                bottomNavigationBar: MobileNavigationBar(
                  currentTab: ShellTab.dashboard,
                  onTabSelected: (_) {},
                ),
              ),
              tablet: (_, _) => Scaffold(
                body: Row(
                  children: [
                    AdaptiveNavigationRail(
                      activeTab: ShellTab.dashboard,
                      onItemSelected: (_) {},
                      onMoreTap: () {},
                    ),
                    const Expanded(child: Text('tablet-view')),
                  ],
                ),
              ),
              desktop: (_, _) => Scaffold(
                body: Row(
                  children: [
                    AdaptiveSidebar(
                      activeTab: ShellTab.dashboard,
                      onItemSelected: (_) {},
                    ),
                    const Expanded(child: Text('desktop-view')),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      await pumpAtSize(const Size(390, 844));
      expect(find.text('mobile-view'), findsOneWidget);
      expect(find.byType(MobileNavigationBar), findsOneWidget);

      await pumpAtSize(const Size(768, 1024));
      expect(find.text('tablet-view'), findsOneWidget);
      expect(find.byType(AdaptiveNavigationRail), findsOneWidget);

      await pumpAtSize(const Size(1280, 800));
      expect(find.text('desktop-view'), findsOneWidget);
      expect(find.byType(AdaptiveSidebar), findsOneWidget);
    });

    testWidgets('ResponsiveMasonryList renders columns cleanly without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResponsiveMasonryList<String>(
              items: const ['A', 'B', 'C', 'D'],
              minTileWidth: 300,
              itemBuilder: (_, item) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('Tile $item'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Tile A'), findsOneWidget);
      expect(find.text('Tile D'), findsOneWidget);
      expect(find.byType(ListView), findsNothing);
    });

    testWidgets('SettingsScreen toggles theme and shows printer setup controls',
        (tester) async {
      await ThemeController().setThemeMode(ThemeMode.light);
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: ThemeController(),
          builder: (_, _) => MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeController().themeMode,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign Out from Terminal'), findsOneWidget);
      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();

      expect(find.text('Appearance & Theme'), findsOneWidget);
      expect(find.text('Receipt & KOT Printer'), findsOneWidget);
      expect(find.text('Auto-connect printer on launch'), findsOneWidget);
      expect(find.text('58mm'), findsOneWidget);
      expect(find.text('80mm'), findsOneWidget);

      // Tap Dark mode option
      await tester.ensureVisible(find.text('Dark'));
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(ThemeController().themeMode, equals(ThemeMode.dark));

      // Reset to light default
      await tester.ensureVisible(find.text('Light'));
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(ThemeController().themeMode, equals(ThemeMode.light));
    });

    testWidgets('MoreLauncherSheet renders web-matching grid and footer',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: MoreLauncherSheet(
              activeTab: ShellTab.dashboard,
              onItemSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tap to go home'), findsOneWidget);
      expect(find.text('Logout'), findsOneWidget);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });
  });
}
