import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/housekeeping/presentation/housekeeping_screen.dart';

void main() {
  test('housekeeping helper normalizers map legacy values cleanly', () {
    expect(formatHkCleaningType('post_checkout'), 'Post-Checkout');
    expect(formatHkCleaningType('turnover'), 'Post-Checkout');
    expect(formatHkCleaningType('deep_clean'), 'Deep Clean');
    expect(formatHkCleaningType('standard'), 'Standard');

    expect(normalizeHkMaintStatus('pending'), 'open');
    expect(normalizeHkMaintStatus('open'), 'open');
    expect(normalizeHkMaintStatus('in_progress'), 'in_progress');
    expect(normalizeHkMaintStatus('resolved'), 'completed');
    expect(normalizeHkMaintStatus('completed'), 'completed');
  });

  testWidgets('HousekeepingScreen renders all 4 tabs cleanly at 360px Light',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const HousekeepingScreen(
          initialRooms: [
            {'id': 'rm1', 'name': 'Room1', 'status': 'cleaning', 'price': 4000},
            {'id': 'rm2', 'name': 'Dhanvantari', 'status': 'available', 'price': 1000},
          ],
          initialSchedules: [
            {
              'id': 's1',
              'room_id': 'rm1',
              'cleaning_type': 'post_checkout',
              'priority': 'urgent',
              'scheduled_date': '2027-01-02',
              'scheduled_time': '10:16',
              'status': 'pending',
              'checklist_completed': [],
            },
          ],
          initialMaintenance: [
            {
              'id': 'm1',
              'room_id': 'rm1',
              'title': 'AC cooling slow',
              'description': 'Filter needs service',
              'request_type': 'hvac',
              'priority': 'high',
              'status': 'pending',
              'estimated_cost': 1200,
            },
          ],
          initialLostFound: [
            {
              'id': 'lf1',
              'room_id': 'rm1',
              'item_name': 'USB-C Charger',
              'found_date': '2027-01-02',
              'status': 'stored',
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Housekeeping'), findsOneWidget);
    expect(find.text('Room1'), findsOneWidget);
    expect(find.text('URGENT'), findsOneWidget);

    // Optional checklist: Mark Ready works straight away!
    await tester.tap(find.text('Mark Ready'));
    await tester.pumpAndSettle();
    expect(find.text('READY'), findsWidgets);

    // Switch across remaining tabs
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    expect(find.text('Dhanvantari'), findsOneWidget);

    await tester.tap(
      find.descendant(of: find.byType(TabBar), matching: find.text('Maint.')),
    );
    await tester.pumpAndSettle();
    expect(find.text('AC cooling slow'), findsOneWidget);
    // Legacy 'pending' normalized to OPEN with Start Work button!
    expect(find.text('Start Work'), findsOneWidget);

    await tester.tap(find.text('L&F'));
    await tester.pumpAndSettle();
    expect(find.text('USB-C Charger'), findsOneWidget);
    expect(find.text('Claim'), findsOneWidget);
  });

  testWidgets('HousekeepingScreen renders cleanly at 390px Dark', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const HousekeepingScreen(
          initialRooms: [
            {'id': 'rm1', 'name': 'Vally View', 'status': 'occupied', 'price': 3499},
          ],
          initialSchedules: [],
          initialMaintenance: [],
          initialLostFound: [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Housekeeping'), findsOneWidget);
  });
}
