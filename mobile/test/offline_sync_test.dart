import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/offline/connectivity_service.dart';
import 'package:swadeshi_pos/core/offline/offline_status_banner.dart';
import 'package:swadeshi_pos/core/offline/offline_sync_manager.dart';
import 'package:swadeshi_pos/core/offline/order_payload_helper.dart';
import 'package:swadeshi_pos/features/pos/bloc/cart_bloc.dart';
import 'package:swadeshi_pos/features/pos/models/pos_models.dart';
import 'package:swadeshi_pos/features/tables/models/table_model.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ConnectivityService().isOnline.value = true;
  });

  group('OrderPayloadHelper & Schema Safety', () {
    test('formats order item strings and parses both string and json formats',
        () {
      const items = [
        CartItem(
          id: 'c1',
          menuItemId: 'm1',
          name: 'Paneer Roll',
          price: 140,
          quantity: 2,
          notes: 'Extra spicy',
        ),
      ];

      final formatted = OrderPayloadHelper.formatOrderItemStrings(items);
      expect(formatted, equals(['2x Paneer Roll @₹140 (Extra spicy)']));

      final parsedFromStrings =
          OrderPayloadHelper.parseOrderItems({'items': formatted});
      expect(parsedFromStrings.length, equals(1));
      expect(parsedFromStrings.first['name'], equals('Paneer Roll'));
      expect(parsedFromStrings.first['quantity'], equals(2));
      expect(parsedFromStrings.first['price'], equals(140.0));
      expect(parsedFromStrings.first['notes'], equals('Extra spicy'));

      final kitchenJson = OrderPayloadHelper.buildKitchenItemsJson(items);
      final parsedFromJson =
          OrderPayloadHelper.parseOrderItems({'kitchen_items': kitchenJson});
      expect(parsedFromJson.length, equals(1));
      expect(parsedFromJson.first['name'], equals('Paneer Roll'));
    });

    test('extractTableNumber normalizes table strings properly', () {
      expect(OrderPayloadHelper.extractTableNumber('Table T1'), equals('T1'));
      expect(
        OrderPayloadHelper.extractTableNumber('Table Stone 2'),
        equals('Stone 2'),
      );
      expect(OrderPayloadHelper.extractTableNumber('Takeaway'), isNull);
      expect(OrderPayloadHelper.extractTableNumber('Delivery'), isNull);
      expect(OrderPayloadHelper.extractTableNumber('NC'), isNull);
    });

    test('RestaurantTable.toRemoteJson omits non-existent DB columns', () {
      const table = RestaurantTable(
        id: 't1',
        restaurantId: 'r1',
        name: 'T1',
        capacity: 4,
        status: 'occupied',
        currentOrderId: 'ord_1',
        section: 'Main Dining',
        activeTotal: 450,
      );

      final remote = table.toRemoteJson();
      expect(remote.containsKey('current_order_id'), isFalse);
      expect(remote.containsKey('section'), isFalse);
      expect(remote.containsKey('active_total'), isFalse);
      expect(remote['status'], equals('occupied'));
      expect(remote['name'], equals('T1'));
    });
  });

  group('OfflineSyncManager & CartBloc Persistence', () {
    test('enqueues offline writes, manages snapshots & merges local mirrors',
        () async {
      final sync = OfflineSyncManager();
      await sync.init();

      await sync.saveSnapshot('menu_items', 'r1', [
        {'id': 'm1', 'name': 'Chai', 'price': 40.0},
      ]);
      final snap = await sync.loadSnapshot('menu_items', 'r1');
      expect(snap.length, equals(1));
      expect(snap.first['name'], equals('Chai'));

      await sync.enqueueWrite(
        type: 'order',
        operation: 'insert',
        payload: {'id': 'ord_local_1', 'total': 150},
      );
      expect(sync.pendingCount.value, greaterThanOrEqualTo(1));

      await sync.upsertLocalMirror('orders', 'r1', {
        'id': 'ord_local_1',
        'total': 150,
        'status': 'completed',
        'created_at': DateTime.now().toIso8601String(),
      });
      final merged = await sync.mergeWithMirrors('orders', 'r1', []);
      expect(merged.any((o) => o['id'] == 'ord_local_1'), isTrue);
    });

    test('CartBloc persists heldOrders across restarts', () async {
      final bloc1 = CartBloc();
      bloc1.setCustomerOrTable('Table T5', tableId: 'tbl_5');
      bloc1.addItem(
        const CartItem(
          id: 'i1',
          menuItemId: 'm1',
          name: 'Masala Chai',
          price: 40,
          quantity: 2,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc1.state.tableId, equals('tbl_5'));

      bloc1.holdOrder();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc1.state.heldOrders.length, equals(1));
      await bloc1.close();

      // Simulate restart with fresh CartBloc hydrating from SharedPreferences
      final bloc2 = CartBloc();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(bloc2.state.heldOrders.length, equals(1));
      expect(
        bloc2.state.heldOrders.first.tableOrCustomer,
        equals('Table T5'),
      );
      await bloc2.close();
    });

    testWidgets('OfflineStatusBanner shows when offline and hides when synced',
        (tester) async {
      ConnectivityService().isOnline.value = false;
      OfflineSyncManager().pendingCount.value = 2;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                OfflineStatusBanner(),
                Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('Offline Mode'), findsOneWidget);
      expect(find.textContaining('2 pending sync'), findsOneWidget);

      ConnectivityService().isOnline.value = true;
      OfflineSyncManager().pendingCount.value = 0;
      await tester.pump();
      expect(find.textContaining('Offline Mode'), findsNothing);
    });
  });
}
