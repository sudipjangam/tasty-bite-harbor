import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/features/pos/bloc/cart_bloc.dart';
import 'package:swadeshi_pos/features/pos/presentation/widgets/qsr_bill_preview_dialog.dart';
import 'package:swadeshi_pos/features/pos/presentation/widgets/qsr_mode_selector.dart';
import 'package:swadeshi_pos/features/pos/presentation/widgets/qsr_table_card.dart';

Widget _wrap(Widget child, {Size size = const Size(390, 844)}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            child: child,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('QsrTableCard parity', () {
    test('resolveStatus marks LATE only when elapsedMinutes >= 30', () {
      expect(
        QsrTableCard.resolveStatus(
          rawStatus: 'available',
          elapsedMinutes: 45,
          pendingCount: 0,
        ),
        QsrTableCardStatus.available,
      );
      expect(
        QsrTableCard.resolveStatus(
          rawStatus: 'occupied',
          elapsedMinutes: 15,
          pendingCount: 2,
        ),
        QsrTableCardStatus.occupied,
      );
      expect(
        QsrTableCard.resolveStatus(
          rawStatus: 'occupied',
          elapsedMinutes: 29,
          pendingCount: 2,
        ),
        QsrTableCardStatus.occupied,
      );
      expect(
        QsrTableCard.resolveStatus(
          rawStatus: 'occupied',
          elapsedMinutes: 30,
          pendingCount: 2,
        ),
        QsrTableCardStatus.late,
      );
      expect(
        QsrTableCard.resolveStatus(
          rawStatus: 'occupied',
          elapsedMinutes: 50,
          pendingCount: 2,
          hasReadyOrder: true,
        ),
        QsrTableCardStatus.ready,
      );
    });

    test('formatElapsed produces human-readable elapsed durations', () {
      expect(QsrTableCard.formatElapsed(null), isNull);
      expect(QsrTableCard.formatElapsed(-1), isNull);
      expect(QsrTableCard.formatElapsed(0), 'Just now');
      expect(QsrTableCard.formatElapsed(18), '18m');
      expect(QsrTableCard.formatElapsed(60), '1h');
      expect(QsrTableCard.formatElapsed(95), '1h 35m');
      expect(QsrTableCard.formatElapsed(1500), '1d 1h');
    });

    testWidgets(
        'renders full "Pending" label, hides LATE under 30m, and fires Shift',
        (tester) async {
      var shiftTapped = false;
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 170,
            height: 136,
            child: QsrTableCard(
              name: 'T4',
              capacity: 4,
              status: QsrTableCard.resolveStatus(
                rawStatus: 'occupied',
                elapsedMinutes: 12,
                pendingCount: 3,
              ),
              pendingCount: 3,
              pendingAmount: 480,
              elapsedMinutes: 12,
              onTap: () {},
              onShift: () => shiftTapped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3 Pending'), findsOneWidget);
      expect(find.textContaining('Pendin '), findsNothing);
      expect(find.text('LATE'), findsNothing);
      expect(find.text('12m'), findsOneWidget);
      expect(find.text('Shift'), findsOneWidget);

      await tester.tap(find.text('Shift'));
      await tester.pump();
      expect(shiftTapped, isTrue);
    });

    testWidgets('shows LATE badge when occupied >= 30m', (tester) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 170,
            height: 136,
            child: QsrTableCard(
              name: 'Stone 2',
              capacity: 4,
              status: QsrTableCard.resolveStatus(
                rawStatus: 'occupied',
                elapsedMinutes: 35,
                pendingCount: 2,
              ),
              pendingCount: 2,
              pendingAmount: 620,
              elapsedMinutes: 35,
              onTap: () {},
              onShift: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LATE'), findsOneWidget);
      expect(find.text('2 Pending'), findsOneWidget);
      expect(find.text('35m'), findsOneWidget);
    });

    testWidgets('loading overlay blocks onTap', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 170,
            height: 136,
            child: QsrTableCard(
              name: 'T1',
              status: QsrTableCardStatus.occupied,
              pendingCount: 1,
              pendingAmount: 150,
              elapsedMinutes: 10,
              isLoading: true,
              onTap: () => tapped = true,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('T1'), warnIfMissed: false);
      expect(tapped, isFalse);
    });
  });

  group('QsrModeSelector parity', () {
    test('normalizeMode maps legacy and dash-separated values', () {
      expect(QsrModeSelector.normalizeMode('dine-in'), 'dine_in');
      expect(QsrModeSelector.normalizeMode('DineIn'), 'dine_in');
      expect(QsrModeSelector.normalizeMode('Take-Away'), 'takeaway');
      expect(QsrModeSelector.normalizeMode('delivery'), 'delivery');
      expect(QsrModeSelector.normalizeMode('non-chargeable'), 'nc');
      expect(QsrModeSelector.normalizeMode('N-C'), 'nc');
    });

    testWidgets('renders 4 pills on 360px screen and notifies mode changes',
        (tester) async {
      String? picked;
      await tester.pumpWidget(
        _wrap(
          QsrModeSelector(
            selectedMode: 'dine_in',
            onModeChanged: (m) => picked = m,
            modeCounts: const {'takeaway': 2},
          ),
          size: const Size(360, 800),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Dine In'), findsOneWidget);
      expect(find.text('Takeaway'), findsOneWidget);
      expect(find.text('Delivery'), findsOneWidget);
      expect(find.text('N-C'), findsOneWidget);

      await tester.tap(find.text('N-C'));
      await tester.pump();
      expect(picked, 'nc');
    });
  });

  group('QsrBillPreviewDialog parity', () {
    test('BillPreviewLineItem handles complimentary and decimal qty', () {
      const compItem = BillPreviewLineItem(
        name: 'Masala Chai',
        quantity: 2,
        unitPrice: 40,
        isComplimentary: true,
      );
      expect(compItem.lineTotal, 0.0);

      const halfItem = BillPreviewLineItem(
        name: 'Dal Makhani',
        quantity: 0.5,
        unitPrice: 240,
      );
      expect(halfItem.formattedQuantity, '0.5');
      expect(halfItem.lineTotal, 120.0);
    });

    testWidgets('renders breakdown rows and fires proceed callback',
        (tester) async {
      var proceeded = false;
      var printed = false;
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: QsrBillPreviewDialog(
              items: const [
                BillPreviewLineItem(
                  name: 'Paneer Tikka',
                  quantity: 2,
                  unitPrice: 250,
                  modifiersSummary: 'Extra Mint',
                ),
                BillPreviewLineItem(
                  name: 'Water Bottle',
                  quantity: 1,
                  unitPrice: 20,
                  isComplimentary: true,
                ),
              ],
              subtotal: 500,
              promotionDiscountAmount: 50,
              promoLabel: 'SAVE50',
              manualDiscountAmount: 45,
              manualDiscountPercent: 10,
              loyaltyDiscountAmount: 25,
              gstAmount: 19,
              tipAmount: 20,
              roundOffAmount: 0.25,
              total: 419.25,
              restaurantName: 'Spice Garden',
              tableOrCustomer: 'Table T4',
              closeOnProceed: false,
              onPrint: () => printed = true,
              onProceedToPayment: () => proceeded = true,
            ),
          ),
          size: const Size(420, 900),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bill Preview'), findsOneWidget);
      expect(find.textContaining('Spice Garden'), findsOneWidget);
      expect(find.text('Paneer Tikka'), findsOneWidget);
      expect(find.text('Print Bill'), findsOneWidget);
      expect(find.text('Send WhatsApp'), findsOneWidget);

      final printBtn = find.text('Print Bill');
      await tester.ensureVisible(printBtn);
      await tester.tap(printBtn);
      await tester.pump();
      expect(printed, isTrue);

      final proceedBtn = find.textContaining('Choose Payment Method');
      await tester.ensureVisible(proceedBtn);
      await tester.tap(proceedBtn);
      await tester.pump();
      expect(proceeded, isTrue);
    });
  });

  group('calculateOrderTotals stacking parity', () {
    test('stacks promo -> exclusive manual % -> loyalty -> GST -> tip -> round-off',
        () {
      // Subtotal: 1000
      // Promo: -100 -> 900
      // Manual %: 10% of 900 = -90 (flat 50 ignored because pct > 0) -> 810
      // Loyalty: -10 -> 800 taxable
      // GST 5% of 800 = 40 -> 840
      // Tip: +15.30 -> 855.30
      // Auto round-off: 855.00 (roundOff = -0.30)
      final res = calculateOrderTotals(
        subtotal: 1000,
        promoDiscount: 100,
        manualDiscountPct: 10,
        manualDiscountFlat: 50,
        loyaltyDiscount: 10,
        gstPercent: 5,
        tipAmount: 15.30,
        isAutoRoundOff: true,
      );

      expect(res.promoDiscountAmount, closeTo(100, 0.001));
      expect(res.manualDiscountAmount, closeTo(90, 0.001));
      expect(res.loyaltyDiscountAmount, closeTo(10, 0.001));
      expect(res.totalDiscountAmount, closeTo(200, 0.001));
      expect(res.netTaxableAmount, closeTo(800, 0.001));
      expect(res.taxAmount, closeTo(40, 0.001));
      expect(res.cgstAmount, closeTo(20, 0.001));
      expect(res.sgstAmount, closeTo(20, 0.001));
      expect(res.tipAmount, closeTo(15.30, 0.001));
      expect(res.roundOffAmount, closeTo(-0.30, 0.001));
      expect(res.customAdjustmentAmount, closeTo(0, 0.001));
      expect(res.total, closeTo(855, 0.001));
    });

    test('applies manual flat when pct is 0 and respects netTotalOverride', () {
      // Subtotal: 500
      // Promo: -50 -> 450
      // Manual flat: -50 -> 400
      // Loyalty: -20 -> 380 taxable
      // GST 5% = 19 -> 399
      // Tip: +10 -> 409
      // Net override: 400 -> customAdjustment = -9, roundOff = 0
      final res = calculateOrderTotals(
        subtotal: 500,
        promoDiscount: 50,
        manualDiscountPct: 0,
        manualDiscountFlat: 50,
        loyaltyDiscount: 20,
        gstPercent: 5,
        tipAmount: 10,
        isAutoRoundOff: true,
        netTotalOverride: 400,
      );

      expect(res.manualDiscountAmount, closeTo(50, 0.001));
      expect(res.totalDiscountAmount, closeTo(120, 0.001));
      expect(res.roundOffAmount, 0.0);
      expect(res.customAdjustmentAmount, closeTo(-9.0, 0.001));
      expect(res.total, 400.0);
    });

    test('handles tax-inclusive pricing without double-taxing', () {
      final res = calculateOrderTotals(
        subtotal: 210,
        gstPercent: 5,
        isTaxInclusive: true,
        isAutoRoundOff: false,
      );

      expect(res.taxAmount, closeTo(10.0, 0.001));
      expect(res.total, closeTo(210.0, 0.001));
    });

    test('handles non-chargeable orders by zeroing bill and recording discount',
        () {
      final res = calculateOrderTotals(
        subtotal: 650,
        promoDiscount: 50,
        manualDiscountPct: 10,
        loyaltyDiscount: 20,
        gstPercent: 5,
        tipAmount: 50,
        isNonChargeable: true,
      );

      expect(res.total, 0.0);
      expect(res.taxAmount, 0.0);
      expect(res.tipAmount, 0.0);
      expect(res.totalDiscountAmount, 650.0);
    });
  });
}
