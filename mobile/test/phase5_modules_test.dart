import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/navigation/app_navigation_registry.dart';
import 'package:swadeshi_pos/core/offline/offline_sync_manager.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/ai/presentation/ai_assistant_screen.dart';
import 'package:swadeshi_pos/features/franchise/presentation/franchise_screen.dart';
import 'package:swadeshi_pos/features/marketing/data/marketing_service.dart';
import 'package:swadeshi_pos/features/marketing/presentation/marketing_screen.dart';
import 'package:swadeshi_pos/features/security/presentation/security_screen.dart';
import 'package:swadeshi_pos/features/users/presentation/users_roles_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 5 Registry & Offline Sync', () {
    test('Every single item in AppNavigationRegistry is native ready', () {
      for (final item in AppNavigationRegistry.allItems) {
        expect(
          item.isNativeReady,
          isTrue,
          reason: '${item.id} should be marked isNativeReady: true',
        );
        expect(
          item.shellTab != null || (item.route != null && item.route!.isNotEmpty),
          isTrue,
          reason: '${item.id} must have a shellTab or route',
        );
      }
    });

    test('OfflineSyncManager queues and mirrors Phase 5 entities', () async {
      SharedPreferences.setMockInitialValues({});
      final sync = OfflineSyncManager();
      await sync.enqueueWrite(
        type: 'promotion_campaign',
        operation: 'upsert',
        payload: {'id': 'pc-1', 'restaurant_id': 'r1', 'name': 'Weekend Deal'},
      );
      await sync.enqueueWrite(
        type: 'role',
        operation: 'upsert',
        payload: {'id': 'rl-1', 'restaurant_id': 'r1', 'name': 'Floor Lead'},
      );
      await sync.upsertLocalMirror('promotion_campaigns', 'r1', {
        'id': 'pc-1',
        'restaurant_id': 'r1',
        'name': 'Weekend Deal',
      });
      final merged = await sync.mergeWithMirrors('promotion_campaigns', 'r1', const []);
      expect(merged.length, equals(1));
      expect(merged.first['name'], equals('Weekend Deal'));
    });
  });

  group('Phase 5 Responsive Screens', () {
    testWidgets('Marketing, Users, Security, AI & Franchise screens render cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const MarketingScreen(
            initialBundle: MarketingBundle(
              campaigns: [
                {
                  'id': 'c1',
                  'name': 'Festive 20',
                  'promotion_code': 'FESTIVE20',
                  'discount_percentage': 20,
                  'is_active': true,
                },
              ],
              waSends: [],
              templates: [],
              customers: [],
              orders: [],
              walletBalance: 0,
              walletTxns: [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Marketing'), findsOneWidget);
      expect(find.text('Festive 20'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const UsersRolesScreen(
            initialUsers: [
              {
                'id': 'u1',
                'first_name': 'Priya',
                'last_name': 'Nair',
                'email': 'priya@swadeshi.in',
                'role': 'manager',
              },
            ],
            initialRoles: [
              {
                'id': 'r1',
                'name': 'Manager',
                'has_full_access': false,
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Users & Roles'), findsOneWidget);
      expect(find.text('Priya Nair'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SecurityScreen(
            initialLogs: [
              {
                'id': 'l1',
                'action': 'UPDATE',
                'table_name': 'menu_items',
                'description': 'Price updated',
                'created_at': '2026-11-27T12:00:00Z',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Security & Audit Trail'), findsOneWidget);
      expect(find.text('menu_items'), findsOneWidget);

      tester.view.physicalSize = const Size(920, 760);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const AiAssistantScreen(
            initialMessages: [
              AiChatMessage(role: 'assistant', content: 'Ready for insights.'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI Restaurant Assistant'), findsOneWidget);
      expect(find.text('Ready for insights.'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FranchiseScreen(
            initialOutlets: [
              {
                'id': 'rest-1',
                'name': 'Swadeshi Flagship',
                'address': 'MG Road',
                'city': 'Bengaluru',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Franchise & Outlets'), findsOneWidget);
      expect(find.text('Swadeshi Flagship'), findsOneWidget);
    });
  });
}
