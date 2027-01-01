import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/kitchen/presentation/kds_screen.dart';
import 'package:swadeshi_pos/features/kitchen/presentation/widgets/kds_sheets.dart';

void main() {
  final sampleTickets = <Map<String, dynamic>>[
    {
      'id': 'k101',
      'table': 'Table T4',
      'source': 'QR',
      'customer_name': 'Priya D.',
      'server_name': 'Self QR',
      'station': 'Grill',
      'status': 'pending',
      'priority': 'rush',
      'created_at': DateTime.now().subtract(const Duration(minutes: 22)).toIso8601String(),
      'modified': true,
      'items': [
        {'name': 'Paneer Tikka Masala', 'qty': 2, 'notes': 'Allergy: Nut-free', 'station': 'Grill', 'priority': 'first'},
        {'name': 'Butter Naan', 'qty': 4, 'notes': '', 'station': 'Grill', 'priority': 'normal', 'is_addition': true, 'parent_order_number': '101'},
      ],
      'completionStatus': [false, false],
    },
    {
      'id': 'k102',
      'table': 'Takeaway #19',
      'source': 'TAKEAWAY',
      'station': 'Drinks',
      'status': 'cooking',
      'priority': 'normal',
      'created_at': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
      'items': [
        {'name': 'Cold Coffee', 'qty': 2, 'notes': 'Less sugar', 'station': 'Drinks'},
        {'name': 'Paneer Tikka Masala', 'qty': 1, 'notes': '', 'station': 'Grill'},
      ],
      'completionStatus': [true, false],
    },
    {
      'id': 'k103',
      'table': 'Table T2',
      'source': 'DINE-IN',
      'station': 'Expo',
      'status': 'ready',
      'priority': 'normal',
      'created_at': DateTime.now().subtract(const Duration(minutes: 4)).toIso8601String(),
      'items': [
        {'name': 'Samosa', 'qty': 2, 'notes': '', 'station': 'Fryer'},
      ],
      'completionStatus': [true],
    },
  ];

  group('KDS helpers', () {
    test('aging tier and timer formatting match thresholds', () {
      expect(formatLiveElapsed(65), '01:05');
      expect(formatLiveElapsed(3660), '1h 01m');
      expect(kdsAgingTier(5, 'pending'), 'ok');
      expect(kdsAgingTier(12, 'cooking'), 'warn');
      expect(kdsAgingTier(20, 'pending'), 'critical');
      expect(kdsAgingTier(25, 'ready'), 'ok');
    });

    test('allergy detection and station matching work across items', () {
      expect(isAllergyNote('No nuts, Jain'), isTrue);
      expect(isAllergyNote('Extra spicy'), isFalse);
      expect(kdsStationMatches(sampleTickets[1], 'Grill'), isTrue);
      expect(kdsStationMatches(sampleTickets[1], 'Dessert'), isFalse);
      expect(kdsStationMatches(sampleTickets[1], 'All'), isTrue);
    });

    test('computeAllDayPrep aggregates unchecked items from active tickets only', () {
      final prep = computeAllDayPrep(sampleTickets);
      final map = Map.fromEntries(prep);
      expect(map['Butter Naan'], 4);
      expect(map['Paneer Tikka Masala'], 3); // 2 pending + 1 cooking
      expect(map.containsKey('Cold Coffee'), isFalse); // checked
      expect(map.containsKey('Samosa'), isFalse); // ready ticket
    });
  });

  group('KDSScreen responsive UI', () {
    testWidgets('mobile 390x844 supports New -> Prep -> Ready -> Bump -> Undo & All-Day tab',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: KDSScreen(initialTickets: sampleTickets),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Table T4'), findsOneWidget);
      expect(find.text('MODIFIED'), findsOneWidget);
      expect(find.text('FIRST'), findsOneWidget);
      expect(find.textContaining('ALLERGY:'), findsOneWidget);

      // Start prep on k101 -> moves to Prep tab
      await tester.tap(find.text('Start Prep →'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prep'));
      await tester.pumpAndSettle();
      expect(find.text('Table T4'), findsOneWidget);

      // All-Day tab shows aggregated remaining qty
      await tester.tap(find.text('All-Day'));
      await tester.pumpAndSettle();
      expect(find.text('All-Day Batch Prep'), findsOneWidget);
      expect(find.text('Butter Naan'), findsOneWidget);

      // Ready tab -> Bump -> Undo Bump restores it
      await tester.tap(find.text('Ready'));
      await tester.pumpAndSettle();
      expect(find.text('Table T2'), findsOneWidget);
      await tester.tap(find.text('Bump ↗'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Undo Bump'), findsOneWidget);
      await tester.tap(find.textContaining('Undo Bump'));
      await tester.pumpAndSettle();
      expect(find.text('Table T2'), findsOneWidget);
    });

    testWidgets('wide 1280x800 renders 3-column Kanban & dark mode without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: KDSScreen(initialTickets: sampleTickets),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('New Orders'), findsOneWidget);
      expect(find.text('Preparing'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Table T4'), findsOneWidget);
      expect(find.text('Takeaway #19'), findsOneWidget);
      expect(find.text('Table T2'), findsOneWidget);
    });
  });
}
