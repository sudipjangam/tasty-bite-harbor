import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/staff/models/staff_models.dart';
import 'package:swadeshi_pos/features/staff/presentation/staff_screen.dart';

List<StaffMemberModel> _sampleStaff() => const [
      StaffMemberModel(
        id: 's1',
        restaurantId: 'r1',
        firstName: 'Karad',
        lastName: 'Staff',
        position: 'Waiter',
        email: 'staff@cheff11.com',
        phone: '9822011223',
        status: 'working',
        shiftLabel: 'Morning',
        salary: 14000,
        salaryType: 'monthly',
      ),
      StaffMemberModel(
        id: 's2',
        restaurantId: 'r1',
        firstName: 'Mithilesh',
        lastName: 'Bhasme',
        position: 'Owner',
        email: 'owner@cheff11.com',
        phone: '7719962900',
        status: 'active',
        salary: 0,
      ),
    ];

List<ShiftModel> _sampleShifts() => const [
      ShiftModel(
        id: 'sh1',
        restaurantId: 'r1',
        name: 'Morning Shift',
        startTime: '09:00',
        endTime: '17:00',
        gracePeriodMinutes: 15,
        colorHex: '#10B981',
      ),
    ];

List<StaffLeaveRequestModel> _sampleLeaves() => const [
      StaffLeaveRequestModel(
        id: 'l1',
        restaurantId: 'r1',
        staffId: 's1',
        staffName: 'Karad Staff',
        leaveType: 'casual',
        startDate: '2027-01-03',
        endDate: '2027-01-03',
        reason: 'Family event',
        status: 'pending',
      ),
      StaffLeaveRequestModel(
        id: 'l2',
        restaurantId: 'r1',
        staffId: 's1',
        staffName: 'Karad Staff',
        leaveType: 'sick',
        startDate: '2026-12-20',
        endDate: '2026-12-20',
        status: 'denied',
      ),
    ];

List<StaffDeviceSessionModel> _sampleDevices() => const [
      StaffDeviceSessionModel(
        id: 'd1',
        restaurantId: 'r1',
        profileId: 'p1',
        role: 'waiter',
        deviceLabel: 'Redmi Note 12',
        staffName: 'Karad Staff',
      ),
    ];

Widget _wrapPhone(ThemeData theme, Widget child) {
  return MediaQuery(
    data: const MediaQueryData(size: Size(360, 800)),
    child: MaterialApp(theme: theme, home: child),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Staff models unit tests', () {
    test('isActiveOrWorking includes working and active status', () {
      final list = _sampleStaff();
      expect(list[0].isWorking, isTrue);
      expect(list[0].isActiveOrWorking, isTrue);
      expect(list[1].isActiveOrWorking, isTrue);
    });

    test('StaffLeaveRequestModel recognizes denied status', () {
      final leaves = _sampleLeaves();
      expect(leaves[0].isPending, isTrue);
      expect(leaves[1].isDenied, isTrue);
    });
  });

  for (final entry in <String, ThemeData Function()>{
    'Light': () => AppTheme.lightTheme,
    'Dark': () => AppTheme.darkTheme,
  }.entries) {
    testWidgets('StaffScreen 360px 5-tab & detail flow (${entry.key})',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapPhone(
          entry.value(),
          StaffScreen(
            initialStaff: _sampleStaff(),
            initialShifts: _sampleShifts(),
            initialClockEntries: const [],
            initialLeaves: _sampleLeaves(),
            initialDevices: _sampleDevices(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Both working + active counted under Active / In = 2 (fixes Active: 0 bug!)
      expect(find.text('Active / In'), findsOneWidget);
      expect(find.text('2'), findsNWidgets(2));
      expect(find.text('Karad Staff'), findsOneWidget);

      // Tap into Staff Detail & switch sub-tabs
      await tester.tap(find.text('Karad Staff'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Staff Profile'), findsOneWidget);
      final docsTab = find.text('Docs');
      await tester.ensureVisible(docsTab);
      await tester.pumpAndSettle();
      await tester.tap(docsTab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      // Switch across Shifts, Leaves, PIN, Devices
      for (final tabLabel in ['Shifts', 'Leaves', 'PIN', 'Devices']) {
        final tab = find.text(tabLabel);
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
