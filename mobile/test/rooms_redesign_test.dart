import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/rooms/data/rooms_models.dart';
import 'package:swadeshi_pos/features/rooms/data/rooms_service.dart';
import 'package:swadeshi_pos/features/rooms/presentation/rooms_screen.dart';
import 'package:swadeshi_pos/features/rooms/presentation/widgets/rooms_sheets.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  final sampleBundle = RoomsBundle(
    rooms: [
      {
        'id': 'r1',
        'name': 'Room 1 · Deluxe AC',
        'capacity': 4,
        'price': 4000,
        'status': 'occupied',
      },
      {
        'id': 'r2',
        'name': 'Room 2 · Standard',
        'capacity': 2,
        'price': 2000,
        'status': 'available',
      },
      {
        'id': 'r3',
        'name': 'Dhanvantari',
        'capacity': 1,
        'price': 1000,
        'status': 'cleaning',
      },
      {
        'id': 'r4',
        'name': 'Valley View',
        'capacity': 4,
        'price': 3499,
        'status': 'available',
      },
    ],
    reservations: [
      {
        'id': 'res1',
        'room_id': 'r1',
        'customer_name': 'Sunita Jangam',
        'customer_phone': '9146935932',
        'start_time': '2027-01-01T12:00:00Z',
        'end_time': '2027-01-03T11:00:00Z',
        'status': 'checked_in',
      },
      {
        'id': 'res2',
        'room_id': 'r2',
        'customer_name': 'Rajesh Kumar',
        'customer_phone': '9823456789',
        'start_time': '2027-01-04T12:00:00Z',
        'end_time': '2027-01-06T11:00:00Z',
        'status': 'confirmed',
      },
    ],
    foodOrders: [
      {
        'id': 'fo1',
        'room_id': 'r1',
        'order_id': 'ord-1',
        'customer_name': 'Sunita Jangam',
        'items': [
          {'name': 'Paneer Tikka', 'quantity': 2, 'price': 320},
        ],
        'total': 640,
        'status': 'pending',
      },
    ],
    posOrders: [
      // Duplicate linked order_id — must NOT double-count!
      {
        'id': 'ord-1',
        'reservation_id': 'res1',
        'total': 640,
        'status': 'pending',
        'payment_status': 'Pending - Room Charge',
      },
      // Separate unlinked POS order — MUST count!
      {
        'id': 'ord-2',
        'reservation_id': 'res1',
        'total': 160,
        'status': 'pending',
        'payment_status': 'Pending - Room Charge',
      },
    ],
    billings: [
      {
        'id': 'b1',
        'customer_name': 'Vikram Sawant',
        'days_stayed': 2,
        'payment_method': 'upi',
        'total_amount': 8418,
        'created_at': '2026-12-31T10:00:00Z',
      },
    ],
    menuItems: [
      {
        'id': 'm1',
        'name': 'Masala Chai',
        'category': 'Beverages',
        'price': 40,
        'is_veg': true,
      },
    ],
    cleaningTasks: const [],
  );

  group('Rooms models', () {
    test('computes real occupancy including active occupied rooms', () {
      final occ = computeRoomOccupancy(sampleBundle.rooms);
      expect(occ.totalRooms, 4);
      expect(occ.occupied, 1);
      expect(occ.available, 2);
      expect(occ.cleaning, 1);
      expect(occ.occupancyPct, 25.0);
    });

    test('deduplicates room_food_orders and linked POS orders', () {
      final food = computeDedupedRoomFoodTotal(
        roomFoodOrders: sampleBundle.foodOrders,
        posOrders: sampleBundle.posOrders,
        roomId: 'r1',
        reservationId: 'res1',
      );
      expect(food, 800.0); // 640 + 160 (does NOT double-count ord-1)
    });

    test('prefers checked_in reservation over confirmed for same room', () {
      final map = mapActiveReservationsByRoom([
        {'id': 'a', 'room_id': 'r1', 'status': 'confirmed'},
        {'id': 'b', 'room_id': 'r1', 'status': 'checked_in'},
      ]);
      expect(map['r1']?['id'], 'b');
    });
  });

  group('RoomsScreen widget tests', () {
    testWidgets('renders all 4 tabs cleanly at 360px light mode', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: RoomsScreen(initialBundle: sampleBundle),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rooms & Front Desk'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('Sunita Jangam'), findsOneWidget);

      await tester.tap(find.text('Food').first);
      await tester.pumpAndSettle();
      expect(find.text('Active Room Service Orders (1)'), findsOneWidget);

      await tester.tap(find.text('Stays'));
      await tester.pumpAndSettle();
      expect(find.text('Rajesh Kumar'), findsOneWidget);

      await tester.tap(find.text('Bills'));
      await tester.pumpAndSettle();
      expect(find.text('Vikram Sawant'), findsOneWidget);
    });

    testWidgets('renders cleanly at 390px dark mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: RoomsScreen(initialBundle: sampleBundle),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Room 1 · Deluxe AC'), findsOneWidget);
    });

    testWidgets('RoomCheckoutSheet adds Jungle Safari extra activity into total', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: RoomCheckoutSheet(
              restaurantId: 'rest-1',
              service: RoomsService(),
              room: sampleBundle.rooms.first,
              reservation: sampleBundle.reservations.first,
              roomFoodOrders: sampleBundle.foodOrders,
              posOrders: sampleBundle.posOrders,
              activePromotions: const [],
              onCheckedOut: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to summary to verify base: 2N × 4000 (8000) + Food 640 + Unlinked POS 160 = 8800.00
      expect(find.textContaining('8,800.00'), findsWidgets);

      // Tap Jungle Safari preset and tap the '+' IconButton.filled (+2500 -> 11300.00)
      final safariChip = find.text('+ Jungle Safari (₹2,500)');
      await tester.ensureVisible(safariChip);
      await tester.tap(safariChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.plus).first);
      await tester.pumpAndSettle();

      expect(find.textContaining('11,300.00'), findsWidgets);
    });
  });
}
