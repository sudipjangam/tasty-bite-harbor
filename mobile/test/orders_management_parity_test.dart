import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/core/offline/connectivity_service.dart';
import 'package:swadeshi_pos/core/security/manager_pin_helper.dart';
import 'package:swadeshi_pos/features/orders/data/orders_bill_actions.dart';
import 'package:swadeshi_pos/features/orders/presentation/widgets/manager_pin_cancel_dialog.dart';
import 'package:swadeshi_pos/features/orders/presentation/widgets/order_card.dart';
import 'package:swadeshi_pos/features/orders/presentation/widgets/orders_filter_bar.dart';

Widget _wrap(Widget child, {double width = 390, double height = 844}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: Size(width, height)),
      child: Scaffold(
        body: SingleChildScrollView(child: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('orders_bill_actions', () {
    test('parseOrderItems parses JSONB kitchen_items with modifiers, half, comp', () {
      final order = <String, dynamic>{
        'kitchen_items': [
          {
            'id': 'li-1',
            'menuItemId': 'm-1',
            'name': 'Paneer Tikka',
            'quantity': 2,
            'price': 250,
            'is_half': true,
            'notes': 'Extra spicy',
            'modifiers': [
              {'id': 'mod-1', 'name': 'Cheese Dip', 'price': 40},
            ],
          },
          {
            'id': 'li-2',
            'menu_item_id': 'm-2',
            'name': 'Masala Papad',
            'quantity': 1,
            'price': 80,
            'is_complimentary': true,
          },
        ],
      };

      final items = parseOrderItems(order);
      expect(items, hasLength(2));

      expect(items[0].name, 'Paneer Tikka');
      expect(items[0].quantity, 2);
      expect(items[0].unitPrice, 250);
      expect(items[0].isHalf, isTrue);
      expect(items[0].notes, 'Extra spicy');
      expect(items[0].modifiers, hasLength(1));
      expect(items[0].modifiersTotal, 40);
      expect(items[0].lineTotal, 580);

      expect(items[1].name, 'Masala Papad');
      expect(items[1].isComplimentary, isTrue);
      expect(items[1].effectiveUnitPrice, 0);
      expect(items[1].lineTotal, 0);
    });

    test('parseOrderItems parses legacy orders.items strings with @₹ and notes', () {
      final order = <String, dynamic>{
        'items': [
          '2x Veg Burger @₹120',
          '1x Cold Coffee @95 (Less sugar)',
        ],
      };

      final items = parseOrderItems(order);
      expect(items, hasLength(2));

      expect(items[0].quantity, 2);
      expect(items[0].name, 'Veg Burger');
      expect(items[0].unitPrice, 120);
      expect(items[0].lineTotal, 240);

      expect(items[1].quantity, 1);
      expect(items[1].name, 'Cold Coffee');
      expect(items[1].unitPrice, 95);
      expect(items[1].notes, 'Less sugar');
    });

    test('resolveOrderLocation strips duplicate Table Table prefix and falls back cleanly', () {
      expect(
        resolveOrderLocation({'entity_name': 'Table Table 5'}),
        'Table 5',
      );
      expect(
        resolveOrderLocation({'table_name': 'Table Table Table 12'}),
        'Table 12',
      );
      expect(
        resolveOrderLocation({'table_number': '7'}),
        contains('7'),
      );
      expect(
        resolveOrderLocation({'customer_name': 'Aarav'}),
        'Aarav',
      );
      expect(
        resolveOrderLocation({'source': 'qr'}),
        isNotEmpty,
      );
    });

    test('buildOrdersCsv includes Source column, split payment expansion, and SUMMARY row', () {
      final csv = buildOrdersCsv(
        [
          {
            'id': 'ord-1',
            'customer_name': 'Riya',
            'source': 'qr',
            'items': ['2x Chai @₹30'],
            'total': 500,
            'discount_amount': 50,
            'discount_percentage': 10,
            'payment_method': 'split',
            'split_payments': [
              {'method': 'cash', 'amount': 200},
              {'method': 'upi', 'amount': 300},
            ],
            'status': 'completed',
            'created_at': '2026-12-26T10:15:00Z',
          },
          {
            'id': 'ord-2',
            'customer_name': 'Kabir',
            'source': 'pos',
            'items': ['1x Thali @₹250'],
            'total': 250,
            'payment_method': 'cash',
            'status': 'completed',
            'created_at': '2026-12-26T11:00:00Z',
          },
        ],
        currencySymbol: '₹',
        dateRangeLabel: 'Today',
      );

      final lines = csv.trimRight().split('\n');
      expect(lines.first, contains('Source'));
      expect(lines[1], contains('SPLIT (CASH: ₹200, UPI: ₹300)'));
      expect(lines[lines.length - 2].replaceAll(',', ''), isEmpty);
      expect(lines.last, startsWith('SUMMARY,Total Orders: 2'));
      expect(lines.last, contains('750.00'));
      expect(lines.last, contains('50.00'));
      expect(lines.last, contains('Today'));
    });

    test('orderStatusColor maps pending_approval purple and key statuses', () {
      expect(orderStatusColor('pending_approval'), const Color(0xFF7C3AED));
      expect(orderStatusColor('pending'), const Color(0xFFF59E0B));
      expect(orderStatusColor('preparing'), const Color(0xFF2563EB));
      expect(orderStatusColor('ready'), const Color(0xFF10B981));
      expect(orderStatusColor('completed'), const Color(0xFF059669));
      expect(orderStatusColor('cancelled'), const Color(0xFFEF4444));
    });
  });

  group('OrdersFilterBar', () {
    testWidgets('renders 4 KPIs when showRevenue is true and hides revenue when false', (tester) async {
      final searchCtrl = TextEditingController();
      addTearDown(searchCtrl.dispose);

      await tester.pumpWidget(_wrap(
        OrdersFilterBar(
          activeCount: 4,
          completedCount: 12,
          totalCount: 16,
          revenue: 8450,
          showRevenue: true,
          searchController: searchCtrl,
          onSearchChanged: (_) {},
          sourceFilter: 'all',
          onSourceChanged: (_) {},
          dateFilter: 'today',
          onDateChanged: (_) {},
          selectedStatus: 'all',
          statusCounts: const {
            'all': 16,
            'pending': 2,
            'preparing': 1,
            'ready': 1,
            'completed': 12,
            'held': 0,
            'cancelled': 0,
            'pay_later': 0,
            'pending_approval': 1,
          },
          onStatusChanged: (_) {},
          sortBy: 'newest',
          onSortChanged: (_) {},
          showingCount: 16,
          onClearFilters: () {},
          pendingApprovalCount: 1,
        ),
        width: 420,
      ));

      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('TOTAL'), findsOneWidget);
      expect(find.text('REVENUE'), findsOneWidget);
      expect(find.text('+1 QR'), findsOneWidget);

      await tester.pumpWidget(_wrap(
        OrdersFilterBar(
          activeCount: 4,
          completedCount: 12,
          totalCount: 16,
          revenue: 8450,
          showRevenue: false,
          searchController: searchCtrl,
          onSearchChanged: (_) {},
          sourceFilter: 'all',
          onSourceChanged: (_) {},
          dateFilter: 'today',
          onDateChanged: (_) {},
          selectedStatus: 'all',
          statusCounts: const {'all': 16},
          onStatusChanged: (_) {},
          sortBy: 'newest',
          onSortChanged: (_) {},
          showingCount: 16,
          onClearFilters: () {},
        ),
        width: 420,
      ));

      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('TOTAL'), findsOneWidget);
      expect(find.text('REVENUE'), findsNothing);
    });

    testWidgets('triggers status, source, date, sort, and clear callbacks', (tester) async {
      final searchCtrl = TextEditingController(text: 'abc');
      addTearDown(searchCtrl.dispose);

      String? lastStatus;
      String? lastSource;
      String? lastDate;
      String? lastSort;
      var cleared = false;

      await tester.pumpWidget(_wrap(
        OrdersFilterBar(
          activeCount: 2,
          completedCount: 3,
          totalCount: 5,
          revenue: 1200,
          showRevenue: true,
          searchController: searchCtrl,
          onSearchChanged: (_) {},
          sourceFilter: 'all',
          onSourceChanged: (v) => lastSource = v,
          dateFilter: 'today',
          onDateChanged: (v) => lastDate = v,
          selectedStatus: 'all',
          statusCounts: const {
            'all': 5,
            'pending': 2,
            'completed': 3,
          },
          onStatusChanged: (v) => lastStatus = v,
          sortBy: 'newest',
          onSortChanged: (v) => lastSort = v,
          showingCount: 5,
          onClearFilters: () => cleared = true,
        ),
        width: 430,
      ));

      // Status pill tap
      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();
      expect(lastStatus, 'completed');

      // Clear chip tap
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(cleared, isTrue);

      // Source dropdown
      await tester.tap(find.text('All Sources'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Swiggy').last);
      await tester.pumpAndSettle();
      expect(lastSource, 'swiggy');

      // Date dropdown
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last 7 Days').last);
      await tester.pumpAndSettle();
      expect(lastDate, 'last7days');

      // Sort dropdown
      await tester.tap(find.text('Sort: Newest first'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Highest amount').last);
      await tester.pumpAndSettle();
      expect(lastSort, 'highest');
    });
  });

  group('OrderCard', () {
    Map<String, dynamic> baseOrder(String status, {String paymentMethod = 'cash'}) {
      return {
        'id': '12345678-abcd-efgh-1234-567890abcdef',
        'order_number': '1042',
        'status': status,
        'source': 'pos',
        'entity_name': 'Table 4',
        'customer_name': 'Vikram',
        'customer_phone': '9876543210',
        'payment_method': paymentMethod,
        'payment_status': paymentMethod == 'pay_later' ? 'pending' : 'paid',
        'total': 1420,
        'created_at': DateTime.now().subtract(const Duration(minutes: 6)).toIso8601String(),
        'items': [
          '2x Butter Chicken Masala Extra Rich @₹320',
          '4x Garlic Butter Naan @₹60',
          '1x Fresh Lime Soda Sweet & Salted @₹80',
          '2x Gulab Jamun With Rabri @₹110',
        ],
      };
    }

    testWidgets('shows Revert only on completed and no overflow at 360px', (tester) async {
      await tester.pumpWidget(_wrap(
        SizedBox(
          width: 360,
          child: OrderCard(
            order: baseOrder('completed'),
            onRevert: () {},
            onRemind: () {},
            onApprove: () {},
            onReject: () {},
            onEdit: () {},
            onPrint: () {},
            onCancelOrDelete: () {},
          ),
        ),
        width: 360,
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Revert'), findsOneWidget);
      expect(find.text('Remind'), findsNothing);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Reject'), findsNothing);
    });

    testWidgets('shows Remind only on pay_later orders', (tester) async {
      await tester.pumpWidget(_wrap(
        SizedBox(
          width: 360,
          child: OrderCard(
            order: baseOrder('pending', paymentMethod: 'pay_later'),
            onRevert: () {},
            onRemind: () {},
            onComplete: () {},
          ),
        ),
        width: 360,
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Remind'), findsOneWidget);
      expect(find.text('Revert'), findsNothing);
    });

    testWidgets('shows Approve and Reject on pending_approval orders', (tester) async {
      await tester.pumpWidget(_wrap(
        SizedBox(
          width: 360,
          child: OrderCard(
            order: baseOrder('pending_approval'),
            onApprove: () {},
            onReject: () {},
            onRevert: () {},
          ),
        ),
        width: 360,
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Approve'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Revert'), findsNothing);
    });
  });

  group('ManagerPinCancelDialog', () {
    testWidgets('renders summary badges, default reason, and requires text for Other', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ConnectivityService().isOnline.value = false;
      FlutterSecureStorage.setMockInitialValues({
        ManagerPinHelper.reqKey('rest-test'): 'true',
        ManagerPinHelper.digestKey('rest-test'):
            ManagerPinHelper.hashPin('rest-test', '1234'),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ManagerPinCancelDialog(
              order: const {
                'id': 'ord-9999-aaaa',
                'order_number': '505',
                'table_name': 'Table 7',
                'total': 640,
                'payment_method': 'cash',
                'status': 'completed',
              },
              restaurantId: 'rest-test',
              itemsSummary: const ['2x Paneer Roll', '1x Lassi'],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Summary card badges & default preset reason
      expect(find.textContaining('Table 7'), findsWidgets);
      expect(find.textContaining('640'), findsWidgets);
      expect(find.text('CASH'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Wrong items punched'), findsOneWidget);

      // Select 'Other' from reason dropdown
      await tester.tap(find.text('Wrong items punched'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();

      // Try submitting without custom reason text
      final authBtn = find.text('Authorize & Cancel Bill');
      await tester.ensureVisible(authBtn);
      await tester.tap(authBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please specify a cancellation reason.'), findsOneWidget);
    });
  });
}
