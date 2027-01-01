import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/analytics/data/analytics_models.dart';
import 'package:swadeshi_pos/features/analytics/data/analytics_service.dart';
import 'package:swadeshi_pos/features/analytics/presentation/analytics_screen.dart';

void main() {
  final fixedNow = DateTime(2027, 1, 15, 14, 0);

  final sampleOrders = <Map<String, dynamic>>[
    {
      'id': 'o1',
      'total': 1200,
      'status': 'completed',
      'order_type': 'dine_in',
      'payment_method': 'upi',
      'customer_phone': '9876543210',
      'customer_name': 'Rahul',
      'created_at': '2027-01-14T12:00:00',
      'kitchen_items': [
        {'id': 'm1', 'name': 'Paneer Tikka', 'quantity': 2, 'price': 350},
        {'id': 'm2', 'name': 'Lassi', 'quantity': 2, 'price': 100},
      ],
    },
    {
      'id': 'o2',
      'total': 800,
      'status': 'completed',
      'order_type': 'qsr',
      'payment_method': 'cash',
      'customer_phone': '9876543210',
      'customer_name': 'Rahul',
      'created_at': '2027-01-15T10:00:00',
      'items': ['2x Samosa'],
    },
    {
      'id': 'o3',
      'total': 500,
      'status': 'cancelled',
      'order_type': 'dine_in',
      'payment_method': 'cash',
      'created_at': '2027-01-15T11:00:00',
      'items': [],
    },
    {
      'id': 'o4',
      'total': 400,
      'status': 'completed',
      'order_type': 'nc',
      'payment_method': 'nc',
      'created_at': '2027-01-15T11:30:00',
      'items': [],
    },
  ];

  final samplePrevOrders = <Map<String, dynamic>>[
    {
      'id': 'p1',
      'total': 1000,
      'status': 'completed',
      'order_type': 'dine_in',
      'payment_method': 'upi',
      'customer_phone': '9999999999',
      'created_at': '2026-12-10T12:00:00',
    },
  ];

  final sampleMenu = <Map<String, dynamic>>[
    {'id': 'm1', 'name': 'Paneer Tikka', 'category': 'Starters', 'price': 350, 'is_available': true},
    {'id': 'm2', 'name': 'Lassi', 'category': 'Beverages', 'price': 100, 'is_available': true},
    {'id': 'm3', 'name': 'Samosa', 'category': 'Snacks', 'price': 50, 'is_available': false},
  ];

  final sampleStands = <Map<String, dynamic>>[
    {'id': 's1', 'name': 'Table 1', 'entity_type': 'table', 'is_active': true, 'qr_scan_count': 12, 'nfc_tap_count': 8},
    {'id': 's2', 'name': 'Entrance', 'entity_type': 'stand', 'is_active': true, 'qr_scan_count': 5, 'nfc_tap_count': 15},
  ];

  final sampleEvents = <Map<String, dynamic>>[
    {'source': 'qr', 'event_type': 'page_view', 'target': null},
    {'source': 'qr', 'event_type': 'menu_view', 'target': null},
    {'source': 'nfc', 'event_type': 'button_click', 'target': 'whatsapp_order'},
  ];

  group('Analytics models', () {
    test('excludes cancelled and NC orders and deduplicates customer count', () {
      final snap = computeAnalyticsSnapshot(
        orders: sampleOrders,
        roomOrders: const [],
        prevOrders: samplePrevOrders,
        roomBillings: const [],
        prevRoomBillings: const [],
        menuItems: sampleMenu,
        qrStands: sampleStands,
        venueEvents: sampleEvents,
        totalCustomersInDb: 42,
        range: AnalyticsRange.d30,
        clockNow: fixedNow,
      );
      expect(snap.totalRevenue, 2000);
      expect(snap.totalOrders, 2);
      expect(snap.ordersToday, 1);
      expect(snap.uniqueCustomers, 1); // same phone across o1 & o2
      expect(snap.totalCustomersInDb, 42);
      expect(snap.prevRevenue, 1000);
      expect(snap.avgOrderValue, 1000);
      expect(snap.stands.totalQrScans, 17);
      expect(snap.stands.totalNfcTaps, 23);
      expect(snap.stands.menuOpens, 1);
      expect(snap.stands.buttonClicks, 1);
      expect(snap.forecast14d.length, 14);
      final samosa = snap.topItems.firstWhere((t) => t.name == 'Samosa');
      expect(samosa.inStock, false); // real is_available flag
      expect(samosa.revenue, 100); // 2 * menu price 50
    });

    test('returns null previous metrics when no prior data exists', () {
      final snap = computeAnalyticsSnapshot(
        orders: sampleOrders,
        roomOrders: const [],
        prevOrders: const [],
        roomBillings: const [],
        prevRoomBillings: const [],
        menuItems: sampleMenu,
        qrStands: const [],
        venueEvents: const [],
        totalCustomersInDb: 5,
        range: AnalyticsRange.d7,
        clockNow: fixedNow,
      );
      expect(snap.prevRevenue, isNull);
      expect(snap.prevOrders, isNull);
    });

    test('includes zero-sales days and previous room-service baseline', () {
      final snap = computeAnalyticsSnapshot(
        orders: [
          {
            'id': 'only1',
            'total': 700,
            'status': 'completed',
            'order_type': 'dine_in',
            'payment_method': 'upi',
            'created_at': '2027-01-15T12:00:00',
            'items': [],
          },
        ],
        roomOrders: [
          {
            'id': 'ro1',
            'order_id': null,
            'total': 300,
            'status': 'completed',
            'created_at': '2027-01-14T12:00:00',
            'items': [],
          },
        ],
        prevOrders: const [],
        prevRoomOrders: [
          {
            'id': 'pro1',
            'order_id': null,
            'total': 300,
            'status': 'completed',
            'created_at': '2027-01-05T12:00:00',
          },
        ],
        roomBillings: const [],
        prevRoomBillings: const [],
        menuItems: sampleMenu,
        qrStands: const [],
        venueEvents: const [],
        totalCustomersInDb: 5,
        range: AnalyticsRange.d7,
        clockNow: fixedNow,
      );
      expect(snap.dailyTrend.length, 7);
      expect(snap.dailyTrend.where((d) => d.revenue == 0).length, 5);
      expect(snap.prevRevenue, 300);
      expect(snap.prevOrders, 1);
      expect(snap.paymentMix.any((p) => p.label == 'Room Charge'), isTrue);
      expect(snap.paymentMix.any((p) => p.label == 'Cash'), isFalse);
    });

    test('excludes NC-linked room mirrors and subtracts food_orders_total from room billings', () {
      final snap = computeAnalyticsSnapshot(
        orders: [
          {
            'id': 'nc_parent',
            'total': 400,
            'status': 'completed',
            'order_type': 'nc',
            'payment_method': 'nc',
            'created_at': '2027-01-15T12:00:00',
            'items': [],
          },
        ],
        roomOrders: [
          {
            'id': 'nc_room_mirror',
            'order_id': 'nc_parent',
            'total': 400,
            'status': 'completed',
            'customer_name': 'NC Guest',
            'created_at': '2027-01-15T12:00:00',
            'items': [],
          },
          {
            'id': 'real_room',
            'order_id': null,
            'total': 300,
            'status': 'completed',
            'customer_name': 'Room Guest A',
            'created_at': '2027-01-15T13:00:00',
            'items': [],
          },
        ],
        prevOrders: const [],
        roomBillings: [
          {
            'id': 'rb1',
            'total_amount': 1300,
            'food_orders_total': 300,
            'payment_status': 'paid',
            'checkout_date': '2027-01-15',
          },
        ],
        prevRoomBillings: const [],
        menuItems: sampleMenu,
        qrStands: const [],
        venueEvents: const [],
        totalCustomersInDb: 10,
        range: AnalyticsRange.d7,
        clockNow: fixedNow,
      );
      expect(snap.totalRevenue, 1300); // 300 food + (1300 - 300) net room
      expect(snap.hotelRevenue, 1000);
      expect(snap.totalOrders, 1);
      expect(snap.uniqueCustomers, 1); // Room Guest A (NC Guest excluded)
    });

    test('CSV export guards formula injection', () {
      expect(escapeAnalyticsCsv('=SUM(A1:A2)'), "'=SUM(A1:A2)");
      expect(escapeAnalyticsCsv('+123'), "'+123");
    });
  });

  group('AnalyticsScreen widget tests', () {
    final bundle = AnalyticsBundle(
      orders: sampleOrders,
      roomOrders: const [],
      prevOrders: samplePrevOrders,
      roomBillings: const [],
      prevRoomBillings: const [],
      menuItems: sampleMenu,
      qrStands: sampleStands,
      venueEvents: sampleEvents,
      totalCustomersInDb: 42,
    );

    testWidgets('renders all 4 tabs at 360px light mode with zero overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AnalyticsScreen(initialBundle: bundle, clockNow: fixedNow),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('No prior period'), findsNothing);
      expect(find.text('+100.0% vs prev'), findsWidgets);

      await tester.tap(find.text('Sales'));
      await tester.pumpAndSettle();
      expect(find.text('Channel Breakdown'), findsOneWidget);

      await tester.tap(find.text('Stands'));
      await tester.pumpAndSettle();
      expect(find.text('Stand-by-Stand Activity'), findsOneWidget);

      await tester.tap(find.text('Forecast'));
      await tester.pumpAndSettle();
      expect(find.text('Key Takeaways'), findsOneWidget);
    });

    testWidgets('renders cleanly at 390px dark mode with zero overflow',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: AnalyticsScreen(initialBundle: bundle, clockNow: fixedNow),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Stands'));
      await tester.pumpAndSettle();
      expect(find.text('Table 1'), findsOneWidget);
    });
  });
}
