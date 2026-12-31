import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/dashboard/models/dashboard_models.dart';
import 'package:swadeshi_pos/features/dashboard/presentation/dashboard_screen.dart';

DashboardSnapshot _sampleOwnerSnapshot() {
  return DashboardAggregators.buildSnapshot(
    period: DashboardPeriod.today,
    nowLocal: DateTime(2026, 12, 31, 20, 30),
    periodOrders: [
      {
        'id': 'uuid-1',
        'order_number': '101',
        'entity_name': 'Table T3',
        'order_type': 'Dine In',
        'status': 'completed',
        'payment_status': 'paid',
        'payment_method': 'upi',
        'total': 1200,
        'kitchen_items': [
          {'name': 'Paneer Tikka', 'quantity': 2},
          {'name': 'Masala Chai', 'quantity': 3},
        ],
        'created_at': DateTime(2026, 12, 31, 13, 10).toUtc().toIso8601String(),
      },
      {
        'id': 'uuid-2',
        'order_number': '102',
        'entity_name': 'Table T5',
        'order_type': 'dine_in',
        'status': 'completed',
        'payment_status': 'paid',
        'payment_method': 'cash',
        'total': 800,
        'kitchen_items': [
          {'name': 'Paneer Tikka', 'quantity': 1},
        ],
        'created_at': DateTime(2026, 12, 31, 15, 20).toUtc().toIso8601String(),
      },
      {
        'id': 'uuid-3',
        'order_number': '103',
        'entity_name': 'Counter',
        'order_type': 'Takeaway',
        'status': 'completed',
        'payment_status': 'paid',
        'split_payments': [
          {'method': 'upi', 'amount': 300},
          {'method': 'card', 'amount': 200},
        ],
        'total': 500,
        'created_at': DateTime(2026, 12, 31, 18, 0).toUtc().toIso8601String(),
      },
      {
        'id': 'uuid-4',
        'order_number': '104',
        'entity_name': 'Table U-1',
        'order_type': 'Dine-In',
        'status': 'pending',
        'payment_status': 'pending',
        'total': 450,
        'created_at': DateTime(2026, 12, 31, 20, 0).toUtc().toIso8601String(),
      },
      {
        'id': 'uuid-5',
        'order_number': '105',
        'entity_name': 'Table T2',
        'order_type': 'dine_in',
        'status': 'completed',
        'payment_status': 'pay_later',
        'payment_method': 'pay_later',
        'total': 600,
        'created_at': DateTime(2026, 12, 31, 17, 15).toUtc().toIso8601String(),
      },
      {
        'id': 'uuid-6',
        'order_number': '106',
        'order_type': 'nc',
        'status': 'completed',
        'payment_method': 'nc',
        'total': 250,
        'created_at': DateTime(2026, 12, 31, 14, 0).toUtc().toIso8601String(),
      },
    ],
    prevPeriodOrders: [
      {
        'status': 'completed',
        'payment_status': 'paid',
        'payment_method': 'upi',
        'order_type': 'dine_in',
        'total': 2000,
      },
    ],
    tables: [
      {'id': 't1', 'name': 'T1', 'status': 'available'},
      {'id': 't2', 'name': 'T3', 'status': 'occupied'},
      {'id': 't3', 'name': 'U-1', 'status': 'billed'},
    ],
    openTickets: [
      {'id': 'k1', 'status': 'preparing'},
    ],
    expenses: [
      {'amount': 300, 'payment_method': 'cash'},
      {'amount': 200, 'payment_method': 'upi'},
    ],
    cancelLogs: [
      {'bill_amount': 350, 'attempt_status': 'approved'},
    ],
    inventoryItems: [
      {'name': 'Milk', 'quantity': 2, 'reorder_level': 5, 'unit': 'L'},
    ],
    staffList: [
      {
        'id': 's1',
        'first_name': 'Rahul',
        'last_name': 'Patil',
        'position': 'Waiter',
        'status': 'active',
        'Shift': 'Evening 4 PM - 11 PM',
      },
      {
        'id': 's2',
        'first_name': 'Sneha',
        'last_name': 'Kulkarni',
        'position': 'Cashier',
        'status': 'active',
      },
    ],
    timeClocks: [
      {
        'id': 'tc1',
        'staff_id': 's1',
        'clock_in': DateTime(2026, 12, 31, 16, 5).toUtc().toIso8601String(),
        'clock_out': null,
        'clock_in_status': 'late',
      },
    ],
    pendingLeaves: [
      {
        'id': 'lv1',
        'staff_id': 's2',
        'staff_name': 'Sneha Kulkarni',
        'position': 'Cashier',
        'start_date': '2027-01-02',
        'end_date': '2027-01-03',
        'status': 'pending',
      },
    ],
    myStaffId: 's1',
    myOpenClockId: 'tc1',
    myClockInAt: DateTime(2026, 12, 31, 16, 5),
    myShiftLabel: 'Evening 4 PM - 11 PM',
  );
}

Widget _wrapPhone({
  required Widget child,
  required ThemeData theme,
}) {
  return MediaQuery(
    data: const MediaQueryData(size: Size(360, 800)),
    child: MaterialApp(
      theme: theme,
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DashboardAggregators unit tests', () {
    test('normalizeChannel merges casing and separator variants', () {
      expect(DashboardAggregators.normalizeChannel('Dine In', null), 'Dine In');
      expect(DashboardAggregators.normalizeChannel('dine_in', null), 'Dine In');
      expect(DashboardAggregators.normalizeChannel('Dine-In', null), 'Dine In');
      expect(DashboardAggregators.normalizeChannel('parcel', null), 'Takeaway');
      expect(DashboardAggregators.normalizeChannel('takeaway', null), 'Takeaway');
      expect(DashboardAggregators.normalizeChannel('zomato', null), 'Delivery');
      expect(DashboardAggregators.normalizeChannel('nc', null), 'NC');
      expect(DashboardAggregators.normalizeChannel(null, 'swiggy'), 'Delivery');
      expect(DashboardAggregators.normalizeChannel(null, 'quickserve'), 'Takeaway');
    });

    test('cleanGreetingName strips email handle suffix and prefers fullName', () {
      expect(
        DashboardAggregators.cleanGreetingName(
          fullName: 'Mithilesh Bhasme',
          email: 'mithileshbhasme8@gmail.com',
        ),
        'Mithilesh',
      );
      expect(
        DashboardAggregators.cleanGreetingName(
          fullName: null,
          email: 'mithileshbhasme8@gmail.com',
        ),
        'Mithileshbhasme',
      );
    });

    test('formatOrderTitle is table-first and never leaks UUID prefix', () {
      expect(
        DashboardAggregators.formatOrderTitle({
          'id': '70946abc-1234-5678',
          'entity_name': 'Table T3',
          'order_number': '104',
        }),
        'Table T3 • #104',
      );
      expect(
        DashboardAggregators.formatOrderTitle({
          'id': '70946abc-1234-5678',
          'order_type': 'takeaway',
          'order_number': '22',
        }),
        'Takeaway • #22',
      );
      expect(
        DashboardAggregators.formatOrderTitle({
          'id': '70946abc-1234-5678',
          'order_type': 'dine_in',
        }),
        'Dine In',
      );
    });

    test('resolveRole enforces owner / manager / staff hierarchy', () {
      expect(
        DashboardAggregators.resolveRole(
          isOwnerOrAdmin: true,
          isManager: false,
          hasDashboardView: false,
        ),
        DashboardRole.owner,
      );
      expect(
        DashboardAggregators.resolveRole(
          isOwnerOrAdmin: false,
          isManager: true,
          hasDashboardView: false,
        ),
        DashboardRole.manager,
      );
      expect(
        DashboardAggregators.resolveRole(
          isOwnerOrAdmin: false,
          isManager: false,
          hasDashboardView: true,
        ),
        DashboardRole.manager,
      );
      expect(
        DashboardAggregators.resolveRole(
          isOwnerOrAdmin: false,
          isManager: false,
          hasDashboardView: false,
        ),
        DashboardRole.staff,
      );
    });

    test('buildSnapshot computes Galla, Udhar, NC, cancel logs, delta accurately', () {
      final s = _sampleOwnerSnapshot();
      // Settled paid sales: 1200 (upi) + 800 (cash) + 300 (upi) + 200 (card) = 2500 across 3 paid bills
      expect(s.totalSales, 2500);
      expect(s.avgBill, closeTo(2500 / 3, 0.01));
      expect(s.prevSales, 2000);
      expect(s.salesDeltaPct, 25.0);
      expect(s.upiTotal, 1500);
      expect(s.cashTotal, 800);
      expect(s.cardTotal, 200);
      expect(s.upiPct, 60);
      expect(s.cashPct, 32);
      expect(s.cardPct, 8);
      // Expenses: 300 cash + 200 upi = 500 -> net 2000, expectedGalla 500
      expect(s.todayExpenses, 500);
      expect(s.cashExpenses, 300);
      expect(s.netInHand, 2000);
      expect(s.expectedGalla, 500);
      // Running open, Udhar, NC, Cancels (uses audit log 1 > order cancels 0)
      expect(s.openRunningTotal, 450);
      expect(s.udharTotal, 600);
      expect(s.udharCount, 1);
      expect(s.ncTotal, 250);
      expect(s.ncCount, 1);
      expect(s.cancelCount, 1);
      expect(s.cancelTotal, 350);
      expect(s.occupiedTables, 2);
      expect(s.totalTables, 3);
      expect(s.staffPresent, 1);
      expect(s.staffTotal, 2);
      expect(s.staffLate, 1);
      expect(s.lowStockCount, 1);
      // Channels merged (Dine In: 4 orders [101,102,104,105], Takeaway: 1 [103]; NC excluded)
      expect(s.channels.first.label, 'Dine In');
      expect(s.channels.first.count, 4);
      expect(s.topItems.first.name, 'Paneer Tikka');
      expect(s.topItems.first.count, 3);
    });

    test('salesDeltaPct is null when previous period sales is 0', () {
      final s = DashboardAggregators.buildSnapshot(
        period: DashboardPeriod.today,
        periodOrders: const [],
        prevPeriodOrders: const [],
        tables: const [],
        openTickets: const [],
        expenses: const [],
        cancelLogs: const [],
        inventoryItems: const [],
        staffList: const [],
        timeClocks: const [],
        pendingLeaves: const [],
        nowLocal: DateTime(2026, 12, 31, 12, 0),
      );
      expect(s.salesDeltaPct, isNull);
    });

    test('completed-but-unpaid, NC variants, out-of-range, and staffCurrentlyIn handled accurately', () {
      final start = DateTime(2026, 12, 31, 0, 0);
      final end = DateTime(2026, 12, 31, 23, 59);
      final s = DashboardAggregators.buildSnapshot(
        period: DashboardPeriod.today,
        rangeStartLocal: start,
        rangeEndLocal: end,
        periodOrders: [
          // Must NOT enter paid sales despite status=completed
          {
            'id': 'u1',
            'status': 'completed',
            'payment_status': 'unpaid',
            'payment_method': 'cash',
            'order_type': 'dine_in',
            'total': 500,
            'created_at': DateTime(2026, 12, 31, 12, 0).toUtc().toIso8601String(),
          },
          // NC via nc_reason and non_chargeable
          {
            'id': 'nc1',
            'status': 'completed',
            'payment_status': 'paid',
            'order_type': 'non_chargeable',
            'total': 300,
            'created_at': DateTime(2026, 12, 31, 13, 0).toUtc().toIso8601String(),
          },
          {
            'id': 'nc2',
            'status': 'completed',
            'payment_status': 'paid',
            'order_type': 'dine_in',
            'nc_reason': 'VIP Guest',
            'total': 200,
            'created_at': DateTime(2026, 12, 31, 14, 0).toUtc().toIso8601String(),
          },
          // Out-of-range order from yesterday must be excluded
          {
            'id': 'old1',
            'status': 'completed',
            'payment_status': 'paid',
            'payment_method': 'upi',
            'order_type': 'dine_in',
            'total': 999,
            'created_at': DateTime(2026, 12, 30, 22, 0).toUtc().toIso8601String(),
          },
          // Settled other payment
          {
            'id': 'oth1',
            'status': 'completed',
            'payment_status': 'paid',
            'payment_method': 'wallet',
            'order_type': 'takeaway',
            'total': 100,
            'created_at': DateTime(2026, 12, 31, 15, 0).toUtc().toIso8601String(),
          },
          // Settled cash payment
          {
            'id': 'c1',
            'status': 'completed',
            'payment_status': 'paid',
            'payment_method': 'cash',
            'order_type': 'takeaway',
            'total': 100,
            'created_at': DateTime(2026, 12, 31, 15, 10).toUtc().toIso8601String(),
          },
          // Refunded order must NOT count as open bill or sales
          {
            'id': 'ref1',
            'status': 'refunded',
            'payment_status': 'refunded',
            'payment_method': 'upi',
            'order_type': 'dine_in',
            'total': 400,
            'created_at': DateTime(2026, 12, 31, 15, 20).toUtc().toIso8601String(),
          },
          // Settled Udhar keeps payment_method='pay_later' but payment_status='paid' -> counts as sales
          {
            'id': 'ud_paid',
            'status': 'completed',
            'payment_status': 'paid',
            'payment_method': 'pay_later',
            'order_type': 'dine_in',
            'total': 150,
            'created_at': DateTime(2026, 12, 31, 15, 30).toUtc().toIso8601String(),
          },
        ],
        prevPeriodOrders: const [],
        tables: const [],
        openTickets: const [],
        expenses: const [],
        cancelLogs: const [],
        inventoryItems: const [],
        staffList: [
          {'id': 's1', 'first_name': 'A', 'last_name': 'One', 'status': 'active'},
          {'id': 's2', 'first_name': 'B', 'last_name': 'Two', 'status': 'active'},
        ],
        timeClocks: [
          {
            'id': 't1',
            'staff_id': 's1',
            'clock_in': DateTime(2026, 12, 31, 9, 0).toUtc().toIso8601String(),
            'clock_out': DateTime(2026, 12, 31, 17, 0).toUtc().toIso8601String(),
          },
          {
            'id': 't2',
            'staff_id': 's2',
            'clock_in': DateTime(2026, 12, 31, 16, 0).toUtc().toIso8601String(),
            'clock_out': null,
          },
        ],
        pendingLeaves: const [],
        nowLocal: DateTime(2026, 12, 31, 18, 0),
      );
      expect(s.totalSales, 350);
      expect(s.cashTotal, 100);
      expect(s.otherPaidTotal, 250);
      expect(s.cashPct, 29);
      expect(s.otherPct, 71);
      expect(s.udharTotal, 0);
      expect(s.udharCount, 0);
      expect(s.ncCount, 2);
      expect(s.ncTotal, 500);
      expect(s.openRunningTotal, 500);
      expect(s.staffPresent, 2);
      expect(s.staffCurrentlyIn, 1);
      expect(s.recentOrders.any((o) => o['id'] == 'old1'), isFalse);
    });
  });

  for (final entry in <String, ThemeData Function()>{
    'Light': () => AppTheme.lightTheme,
    'Dark': () => AppTheme.darkTheme,
  }.entries) {
    final modeName = entry.key;
    final themeBuilder = entry.value;

    group('DashboardScreen 360px rendering ($modeName)', () {
      testWidgets('Owner view renders cleanly without legacy clutter', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapPhone(
            theme: themeBuilder(),
            child: DashboardScreen(
              overrideRoleForTest: DashboardRole.owner,
              overrideSnapshotForTest: _sampleOwnerSnapshot(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text("Today's Collection"), findsOneWidget);
        expect(find.text('Galla & Payment Split'), findsOneWidget);
        expect(find.text('Udhar / Pay Later'), findsOneWidget);
        expect(find.text('Cancels & NC'), findsOneWidget);
        expect(find.text('Recent Bills'), findsOneWidget);
        // Removed legacy clutter & fake labels
        expect(find.textContaining('Systems Online'), findsNothing);
        expect(find.text('New Order'), findsNothing);
        expect(find.textContaining('Sample cumulative'), findsNothing);

        // Filter toggle works (scroll into view first on 800px phone height)
        final openChip = find.text('Open');
        await tester.ensureVisible(openChip);
        await tester.pumpAndSettle();
        await tester.tap(openChip);
        await tester.pumpAndSettle();
        expect(find.text('Table U-1 • #104'), findsOneWidget);
        expect(find.text('Table T3 • #101'), findsNothing);
      });

      testWidgets('Manager view shows Floor Pulse, Leaves & Team On-Duty', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapPhone(
            theme: themeBuilder(),
            child: DashboardScreen(
              overrideRoleForTest: DashboardRole.manager,
              overrideSnapshotForTest: _sampleOwnerSnapshot(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Needs Action'), findsOneWidget);
        // Non-owner manager view hides Approve/Decline buttons matching RLS policy
        expect(find.text('Approve'), findsNothing);
        expect(find.text('Decline'), findsNothing);
        expect(find.text('Team On-Duty'), findsOneWidget);
        expect(find.text('Rahul Patil'), findsOneWidget);
      });

      testWidgets('Staff view hides financial KPIs and toggles checklist', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapPhone(
            theme: themeBuilder(),
            child: DashboardScreen(
              overrideRoleForTest: DashboardRole.staff,
              overrideSnapshotForTest: _sampleOwnerSnapshot(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Shift Checklist'), findsOneWidget);
        expect(find.text('Apply Leave'), findsOneWidget);
        // Zero financial leakage to plain staff
        expect(find.text("Today's Collection"), findsNothing);
        expect(find.text('Galla & Payment Split'), findsNothing);
        expect(find.text('Cancels & NC'), findsNothing);
        expect(find.text('Udhar / Pay Later'), findsNothing);

        await tester.tap(find.text('Clean & sanitize assigned section'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
