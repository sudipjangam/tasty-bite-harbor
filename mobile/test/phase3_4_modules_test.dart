import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/navigation/app_navigation_registry.dart';
import 'package:swadeshi_pos/core/offline/offline_sync_manager.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/aggregators/presentation/aggregators_screen.dart';
import 'package:swadeshi_pos/features/expenses/presentation/expenses_screen.dart';
import 'package:swadeshi_pos/features/financial/presentation/financial_screen.dart';
import 'package:swadeshi_pos/features/housekeeping/presentation/housekeeping_screen.dart';
import 'package:swadeshi_pos/features/kitchen/presentation/kds_screen.dart';
import 'package:swadeshi_pos/features/nc_orders/presentation/nc_orders_screen.dart';
import 'package:swadeshi_pos/features/reservations/presentation/reservations_screen.dart';
import 'package:swadeshi_pos/features/rooms/data/rooms_service.dart';
import 'package:swadeshi_pos/features/rooms/presentation/rooms_screen.dart';
import 'package:swadeshi_pos/features/suppliers/presentation/suppliers_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 3 & 4 Registry and Offline Support', () {
    test('Navigation registry marks Phase 3 & 4 routes as native ready', () {
      const ids = [
        'kitchen-tv',
        'nc-orders',
        'aggregators',
        'reservations',
        'rooms',
        'housekeeping',
        'financial',
        'expenses',
        'suppliers',
      ];
      for (final id in ids) {
        final item =
            AppNavigationRegistry.allItems.firstWhere((e) => e.id == id);
        expect(item.isNativeReady, isTrue);
        expect(item.route, isNotNull);
      }
    });

    test('OfflineSyncManager queues and mirrors Phase 3 & 4 entities', () async {
      SharedPreferences.setMockInitialValues({});
      final sync = OfflineSyncManager();
      await sync.enqueueWrite(
        type: 'expense',
        operation: 'upsert',
        payload: {'id': 'exp-1', 'restaurant_id': 'r1', 'amount': 450},
      );
      await sync.enqueueWrite(
        type: 'table_reservation',
        operation: 'upsert',
        payload: {'id': 'res-1', 'restaurant_id': 'r1', 'customer_name': 'Kabir'},
      );
      await sync.upsertLocalMirror('expenses', 'r1', {
        'id': 'exp-1',
        'restaurant_id': 'r1',
        'amount': 450,
      });
      final merged = await sync.mergeWithMirrors('expenses', 'r1', const []);
      expect(merged.length, equals(1));
      expect(merged.first['amount'], equals(450));
    });
  });

  group('Phase 3 & 4 Responsive Screens', () {
    testWidgets('Phase 3 screens render without overflow on phone and tablet',
        (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ReservationsScreen(
            initialTableReservations: [
              {
                'id': 'tr1',
                'customer_name': 'Ananya Rao',
                'customer_phone': '9811223344',
                'party_size': 4,
                'reservation_date': '2026-11-27',
                'reservation_time': '20:00',
                'status': 'confirmed',
              },
            ],
            initialWaitlist: [],
            initialRoomReservations: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reservations & Waitlist'), findsOneWidget);
      expect(find.text('Ananya Rao'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const AggregatorsScreen(
            initialStores: [
              {'id': 's1', 'provider': 'swiggy', 'is_store_open': true},
            ],
            initialOrders: [
              {
                'id': 'ao1',
                'aggregator_order_id': 'SW-991',
                'display_order_id': '991',
                'provider': 'swiggy',
                'channel_status': 'placed',
                'customer_name': 'Rohan',
                'items': [
                  {'name': 'Biryani', 'quantity': 1},
                ],
                'net_payout': 320,
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Online Aggregators'), findsOneWidget);
      expect(find.text('#991'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const NCOrdersScreen(
            initialOrders: [
              {
                'id': 'nc1',
                'order_number': 77,
                'customer_name': 'Owner Guest',
                'order_type': 'non-chargeable',
                'nc_reason': 'VIP Tasting',
                'original_subtotal': 650,
                'created_at': '2026-11-27T11:00:00Z',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Non-Chargeable (NC)'), findsOneWidget);

      tester.view.physicalSize = const Size(960, 800);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const KDSScreen(
            initialTvMode: true,
            initialTickets: [
              {
                'id': '205',
                'table': 'Table 3',
                'elapsed': '4m',
                'status': 'cooking',
                'items': [
                  {'qty': 2, 'name': 'Naan', 'notes': 'Garlic', 'station': 'Tandoor'},
                ],
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kitchen TV Display'), findsOneWidget);
      expect(find.text('#205'), findsOneWidget);
    });

    testWidgets('Phase 4 screens render without overflow in light and dark mode',
        (tester) async {
      tester.view.physicalSize = const Size(920, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RoomsScreen(
            initialBundle: RoomsBundle(
              rooms: [
                {
                  'id': 'rm1',
                  'name': 'Suite 201',
                  'capacity': 3,
                  'price': 3500,
                  'status': 'available',
                },
              ],
              reservations: [],
              foodOrders: [],
              posOrders: [],
              billings: [],
              menuItems: [],
              cleaningTasks: [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rooms & Front Desk'), findsOneWidget);
      expect(find.text('Suite 201'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const HousekeepingScreen(
            initialSchedules: [
              {
                'id': 'hk1',
                'room_id': 'rm1',
                'cleaning_type': 'turnover',
                'scheduled_date': '2026-11-27',
                'scheduled_time': '11:00',
                'status': 'pending',
              },
            ],
            initialMaintenance: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Housekeeping'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ExpensesScreen(
            initialExpenses: [
              {
                'id': 'ex1',
                'category': 'Ingredients',
                'vendor_name': 'Fresh Dairy',
                'amount': 1200,
                'expense_date': '2026-11-27',
                'payment_method': 'upi',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Expenses & Payouts'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FinancialScreen(
            initialOrders: [
              {
                'id': 'fo1',
                'status': 'completed',
                'payment_method': 'upi',
                'total': 5000,
              },
            ],
            initialExpenses: [
              {'id': 'ex1', 'amount': 1200},
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Financial P&L & GST'), findsOneWidget);
      expect(find.text('Revenue vs Expenses'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SuppliersScreen(
            initialSuppliers: [
              {
                'id': 'sp1',
                'name': 'Metro Wholesale',
                'contact_person': 'Vikram',
                'phone': '9876500011',
                'payment_terms': 'Net 15',
              },
            ],
            initialOrders: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Suppliers & POs'), findsOneWidget);
      expect(find.text('Metro Wholesale'), findsOneWidget);
    });
  });
}
