import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/hardware/thermal_printer_service.dart';
import 'package:swadeshi_pos/core/navigation/app_navigation_registry.dart';
import 'package:swadeshi_pos/core/offline/offline_sync_manager.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/customers/models/customer_model.dart';
import 'package:swadeshi_pos/features/customers/presentation/customers_screen.dart';
import 'package:swadeshi_pos/features/pos/models/pos_models.dart';
import 'package:swadeshi_pos/features/quickserve/presentation/daily_summary_sheet.dart';
import 'package:swadeshi_pos/features/quickserve/presentation/quickserve_counter_screen.dart';
import 'package:swadeshi_pos/features/reports/presentation/reports_screen.dart';
import 'package:swadeshi_pos/features/staff/models/staff_models.dart';
import 'package:swadeshi_pos/features/staff/presentation/staff_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 2 Business Logic & Models', () {
    test('computeDailySummaryStats aggregates payments, NC & top items', () {
      final orders = [
        {
          'id': 'o1',
          'order_number': 1,
          'order_type': 'counter',
          'status': 'completed',
          'payment_method': 'cash',
          'total': 300.0,
          'discount_amount': 0.0,
          'created_at': '2026-11-27T13:15:00Z',
          'kitchen_items': [
            {'name': 'Paneer Tikka', 'quantity': 2, 'price': 150.0},
          ],
        },
        {
          'id': 'o2',
          'order_number': 2,
          'order_type': 'takeaway',
          'status': 'completed',
          'payment_method': 'split',
          'split_payments': {'cash': 100.0, 'upi': 200.0, 'card': 150.0},
          'total': 450.0,
          'discount_amount': 50.0,
          'created_at': '2026-11-27T13:45:00Z',
          'kitchen_items': [
            {'name': 'Paneer Tikka', 'quantity': 1, 'price': 150.0},
            {'name': 'Butter Naan', 'quantity': 5, 'price': 60.0},
          ],
        },
        {
          'id': 'o3',
          'order_number': 3,
          'order_type': 'non-chargeable',
          'status': 'completed',
          'payment_status': 'nc',
          'nc_reason': 'Staff meal',
          'total': 0.0,
          'created_at': '2026-11-27T14:00:00Z',
          'kitchen_items': [
            {'name': 'Dal Makhani', 'quantity': 1, 'price': 200.0},
          ],
        },
        {
          'id': 'o4',
          'order_number': 4,
          'order_type': 'counter',
          'status': 'cancelled',
          'total': 999.0,
        },
      ];

      final stats = computeDailySummaryStats(orders);
      expect(stats.totalOrders, equals(3));
      expect(stats.ncOrders, equals(1));
      expect(stats.cashTotal, equals(400.0));
      expect(stats.upiTotal, equals(200.0));
      expect(stats.cardTotal, equals(150.0));
      expect(stats.netRevenue, equals(750.0));
      expect(stats.discountTotal, equals(50.0));
      expect(stats.averageOrderValue, equals(375.0));
      expect(stats.topItems.first['name'], equals('Butter Naan'));
      expect(stats.topItems.first['quantity'], equals(5));
    });

    test('ThermalPrinterService builds 58mm and 80mm Z-report bytes', () {
      final printer = ThermalPrinterService();
      final bytes58 = printer.buildDailySummaryReceiptBytes(
        restaurantName: 'Swadeshi Test',
        periodLabel: '27 Nov 2026',
        totalOrders: 12,
        grossSales: 5400,
        netRevenue: 5200,
        discountTotal: 200,
        cashTotal: 2200,
        upiTotal: 2000,
        cardTotal: 1000,
        topItems: const [
          {'name': 'Masala Dosa', 'quantity': 15, 'revenue': 1500.0},
        ],
        customWidth: 32,
      );
      final bytes80 = printer.buildDailySummaryReceiptBytes(
        restaurantName: 'Swadeshi Test',
        periodLabel: '27 Nov 2026',
        totalOrders: 12,
        grossSales: 5400,
        netRevenue: 5200,
        customWidth: 48,
      );
      expect(bytes58.isNotEmpty, isTrue);
      expect(bytes80.isNotEmpty, isTrue);
    });

    test('CustomerModel and Staff models serialize and deserialize', () {
      final customer = CustomerModel.fromJson({
        'id': 'c1',
        'restaurant_id': 'r1',
        'name': 'Aarav Patel',
        'phone': '9876543210',
        'tags': ['VIP', 'Regular'],
        'loyalty_enrolled': true,
        'loyalty_points': 240,
        'total_spent': 4850.0,
        'visit_count': 6,
      });
      expect(customer.name, equals('Aarav Patel'));
      expect(customer.tags, equals(['VIP', 'Regular']));
      expect(CustomerModel.fromJson(customer.toJson()).loyaltyPoints, equals(240));

      final staff = StaffMemberModel.fromJson({
        'id': 's1',
        'restaurant_id': 'r1',
        'first_name': 'Neha',
        'last_name': 'Verma',
        'position': 'Cashier',
        'status': 'working',
      });
      expect(staff.fullName, equals('Neha Verma'));
      expect(staff.initials, equals('NV'));
      expect(staff.isWorking, isTrue);

      final shift = ShiftModel.fromJson({
        'id': 'sh1',
        'restaurant_id': 'r1',
        'name': 'Morning',
        'start_time': '08:00',
        'end_time': '16:00',
      });
      expect(shift.name, equals('Morning'));
    });

    test('OfflineSyncManager queues Phase 2 entities and merges mirrors', () async {
      SharedPreferences.setMockInitialValues({});
      final sync = OfflineSyncManager();
      await sync.enqueueWrite(
        type: 'customer',
        operation: 'upsert',
        payload: {'id': 'cust-offline-1', 'restaurant_id': 'r1', 'name': 'Offline Guest'},
      );
      await sync.upsertLocalMirror('customers', 'r1', {
        'id': 'cust-offline-1',
        'restaurant_id': 'r1',
        'name': 'Offline Guest',
      });
      final merged = await sync.mergeWithMirrors('customers', 'r1', const []);
      expect(merged.length, equals(1));
      expect(merged.first['name'], equals('Offline Guest'));
    });

    test('Navigation registry marks Phase 2 routes as native ready', () {
      const ids = [
        'quickserve-pos',
        'customers',
        'staff',
        'shifts',
        'analytics',
        'reports',
      ];
      for (final id in ids) {
        final item =
            AppNavigationRegistry.allItems.firstWhere((e) => e.id == id);
        expect(item.isNativeReady, isTrue);
        expect(item.route, isNotNull);
      }
    });
  });

  group('Phase 2 Responsive Screen Widget Tests', () {
    testWidgets('QuickServeCounterScreen renders cleanly on phone and tablet',
        (tester) async {
      final catalog = [
        const MenuItem(
          id: 'm1',
          name: 'Masala Chai',
          category: 'Beverages',
          price: 40,
          isVeg: true,
        ),
        const MenuItem(
          id: 'm2',
          name: 'Vada Pav',
          category: 'Snacks',
          price: 35,
          isVeg: true,
        ),
      ];

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: QuickServeCounterScreen(initialCatalog: catalog),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('QuickServe'), findsOneWidget);
      expect(find.text('Masala Chai'), findsOneWidget);

      tester.view.physicalSize = const Size(960, 800);
      await tester.pumpAndSettle();
      expect(find.textContaining('Counter Bill'), findsOneWidget);
    });

    testWidgets('CustomersScreen, StaffScreen, and ReportsScreen render in dark and light modes',
        (tester) async {
      tester.view.physicalSize = const Size(920, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const CustomersScreen(
            initialCustomers: [
              CustomerModel(
                id: 'c1',
                restaurantId: 'r1',
                name: 'Riya Sharma',
                phone: '9988776655',
                loyaltyEnrolled: true,
                loyaltyPoints: 180,
                totalSpent: 3200,
                visitCount: 4,
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Customers & CRM'), findsOneWidget);
      expect(find.text('Riya Sharma'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: StaffScreen(
            initialStaff: const [
              StaffMemberModel(
                id: 's1',
                restaurantId: 'r1',
                firstName: 'Karan',
                lastName: 'Mehta',
                position: 'Head Chef',
                status: 'working',
              ),
            ],
            initialShifts: const [
              ShiftModel(
                id: 'sh1',
                restaurantId: 'r1',
                name: 'Evening Shift',
                startTime: '15:00',
                endTime: '23:00',
              ),
            ],
            initialClockEntries: const [],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Staff Management'), findsOneWidget);
      expect(find.text('Karan Mehta'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ReportsScreen(
            initialOrders: [
              {
                'id': 'o1',
                'order_number': 101,
                'order_type': 'counter',
                'status': 'completed',
                'payment_method': 'upi',
                'total': 550.0,
                'discount_amount': 0.0,
                'created_at': '2026-11-27T10:00:00Z',
                'kitchen_items': [
                  {'name': 'Dosa', 'quantity': 2, 'price': 275.0},
                ],
              },
            ],
            initialTransactions: [],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Reporting & Business Intelligence'), findsOneWidget);
      await tester.tap(find.text('Analytics'));
      await tester.pump();
      expect(find.text('Payment Mode Mix'), findsOneWidget);
    });
  });
}
