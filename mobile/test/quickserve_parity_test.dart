import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/features/pos/data/qsr_order_checkout_service.dart';
import 'package:swadeshi_pos/features/pos/models/pos_models.dart';
import 'package:swadeshi_pos/features/quickserve/presentation/widgets/qs_active_history_sheets.dart';
import 'package:swadeshi_pos/features/quickserve/presentation/widgets/qs_held_orders_sheet.dart';
import 'package:swadeshi_pos/features/quickserve/presentation/widgets/qs_order_sheet.dart';

Widget _wrap(Widget child, {double width = 390}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(width: width, child: child),
    ),
  );
}

void main() {
  group('QuickServe helpers', () {
    test('cleanOrderItemText strips empty modifier brackets ([])', () {
      expect(
        cleanOrderItemText('8x Paneer Tikka @₹199 ([])'),
        '8x Paneer Tikka @₹199',
      );
    });
  });

  group('QsOrderSheet', () {
    testWidgets('shows Redeem Points slider, Apply Coupon, and updated Pay total',
        (tester) async {
      final nameCtrl = TextEditingController(text: 'Sudip Jangam');
      final phoneCtrl = TextEditingController(text: '8308903224');
      String? appliedCode;

      await tester.pumpWidget(
        _wrap(
          QsOrderSheet(
            restaurantId: 'r1',
            items: const [
              CartItem(
                id: 'l1',
                menuItemId: 'm1',
                name: 'Paneer Tikka',
                price: 199,
                quantity: 1,
              ),
              CartItem(
                id: 'l2',
                menuItemId: 'm2',
                name: 'Samosa',
                price: 49,
                quantity: 1,
              ),
              CartItem(
                id: 'l3',
                menuItemId: 'm3',
                name: 'Lassi',
                price: 89,
                quantity: 1,
              ),
            ],
            nameController: nameCtrl,
            phoneController: phoneCtrl,
            checkoutService: QsrOrderCheckoutService(),
            loyaltyCustomer: const CustomerLoyaltyProfile(
              id: 'c1',
              name: 'Sudip Jangam',
              phone: '8308903224',
              loyaltyPoints: 71,
              totalSpent: 95774,
              visitCount: 192,
            ),
            loyaltyProgram: const LoyaltyProgramConfig(
              isEnabled: true,
              amountPerPoint: 5,
              maxRedemptionPercentage: 50,
            ),
            loyaltyPointsUsed: 22,
            loyaltyDiscountAmount: 110,
            discountAmount: 0,
            discountPercentage: 0,
            appliedCoupon: null,
            couponLoading: false,
            couponError: null,
            onCustomerResolved: (_) {},
            onRepeatLastOrder: (_) {},
            onIncrement: (_) {},
            onDecrement: (_) {},
            onRemove: (_) {},
            onSaveNote: (_, _) {},
            onCyclePriority: (_, _) {},
            onAddCustom: () {},
            onClear: () {},
            onDiscountChange: (_, _) {},
            onLoyaltyChange: (_, _) {},
            onApplyCoupon: (code) => appliedCode = code,
            onRemoveCoupon: () {},
            onHold: () {},
            onSendToKitchen: () {},
            onPay: () {},
          ),
          width: 400,
        ),
      );

      expect(find.text('Available: 71 pts'), findsOneWidget);
      expect(find.text('1pt = ₹5 • Max 50%'), findsOneWidget);
      expect(find.text('Using 22 pts'), findsOneWidget);
      expect(find.text('-₹110 off'), findsOneWidget);
      expect(find.text('Pay ₹227.00'), findsOneWidget);

      // Expand coupon & apply
      await tester.ensureVisible(find.text('Apply Coupon'));
      await tester.tap(find.text('Apply Coupon'));
      await tester.pump();
      await tester.ensureVisible(find.widgetWithText(TextField, 'ENTER CODE'));
      await tester.enterText(
        find.widgetWithText(TextField, 'ENTER CODE'),
        'SAVE20',
      );
      await tester.ensureVisible(find.text('Apply'));
      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(appliedCode, 'SAVE20');

      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
  });

  group('QsHeldOrdersSheet', () {
    testWidgets('renders held order chips and fires Resume Order',
        (tester) async {
      String? resumedId;
      await tester.pumpWidget(
        _wrap(
          QsHeldOrdersSheet(
            orders: [
              HeldOrder(
                id: 'h1',
                tableOrCustomer: 'Walk-in Customer',
                items: const [
                  CartItem(
                    id: 'l1',
                    menuItemId: 'm1',
                    name: 'Paneer Tikka',
                    price: 199,
                    quantity: 1,
                  ),
                ],
                timestamp: DateTime.now(),
                subtotal: 199,
                tax: 0,
                total: 199,
              ),
            ],
            onResume: (id) => resumedId = id,
            onDelete: (_) {},
          ),
        ),
      );

      expect(find.text('Held Orders'), findsOneWidget);
      expect(find.text('1 order on hold'), findsOneWidget);
      expect(find.text('1x Paneer Tikka'), findsOneWidget);

      await tester.tap(find.text('Resume Order'));
      expect(resumedId, 'h1');
    });
  });

  group('QsActiveOrdersSheet', () {
    testWidgets('filters orders cleanly and strips ([])', (tester) async {
      await tester.pumpWidget(
        _wrap(
          QsActiveOrdersSheet(
            orders: const [
              {
                'id': 'o1',
                'order_number': 524649,
                'customer_name': 'POS',
                'status': 'completed',
                'payment_status': 'paid',
                'total': 1672,
                'items': ['8x Paneer Tikka @₹199 ([])'],
              },
            ],
            onRefresh: () async {},
          ),
        ),
      );

      expect(find.text('#524649'), findsOneWidget);
      expect(find.text('• 8x Paneer Tikka @₹199'), findsOneWidget);
      expect(find.textContaining('([])'), findsNothing);
    });
  });
}
