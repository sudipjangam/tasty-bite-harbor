import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/reports/data/reports_service.dart';
import 'package:swadeshi_pos/features/reports/models/reports_models.dart';
import 'package:swadeshi_pos/features/reports/presentation/reports_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final cur = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  group('Reports pure math & builders', () {
    test('computePaymentBreakdown handles cash/upi/card/split & skips NC/cancelled', () {
      final res = computePaymentBreakdown([
        {'status': 'completed', 'payment_method': 'cash', 'total': 500},
        {'status': 'completed', 'payment_method': 'upi', 'total': 300},
        {
          'status': 'completed',
          'payment_method': 'split',
          'split_payments': {'cash': 100, 'upi': 50, 'card': 150},
          'total': 300,
        },
        {'status': 'completed', 'order_type': 'nc', 'total': 999},
        {'status': 'cancelled', 'payment_method': 'cash', 'total': 888},
        {'status': 'pending', 'total': 200},
      ]);

      expect(res.cash, 600);
      expect(res.upi, 350);
      expect(res.card, 150);
      expect(res.total, 1300);
      expect(res.unsettled, 200);
    });

    test('buildOrdersSalesReport & buildMenuItemsReport populate KPIs and rows', () {
      final orders = [
        {
          'status': 'completed',
          'order_type': 'dine-in',
          'payment_method': 'cash',
          'customer_name': 'Sudip',
          'total': 400,
          'discount_amount': 50,
          'created_at': '2026-12-26T12:00:00Z',
          'kitchen_items': [
            {'name': 'Paneer Tikka', 'quantity': 2, 'price': 200},
          ],
        },
      ];
      final sales = buildOrdersSalesReport(orders, cur);
      expect(sales.title, 'Orders & Sales Report');
      expect(sales.rows.length, 1);
      expect(sales.showPaymentBreakdown, isTrue);
      expect(sales.cashTotal, 400);

      final menuRep = buildMenuItemsReport(
        orders: orders,
        menuItems: [
          {'name': 'Paneer Tikka', 'category': 'Appetizers', 'price': 200},
          {'name': 'Lassi', 'category': 'Beverages', 'price': 79},
        ],
        cur: cur,
      );
      expect(menuRep.rows.length, 2);
      expect(menuRep.kpis[1].value, '2');
    });

    test('buildCancelPatternAnalysis flags Watch vs Normal staff', () {
      final patterns = buildCancelPatternAnalysis([
        BillCancelLogModel(
          id: '1',
          restaurantName: 'Kiwi',
          billNumber: '#10',
          customerName: 'A',
          billAmount: 915,
          paymentMethod: 'cash',
          attemptStatus: 'approved',
          staffName: 'Sudip Jangam',
          staffRole: 'cashier',
          reason: 'mistake',
          itemsSummary: '',
          createdAt: DateTime.now(),
        ),
      ]);
      expect(patterns.first.isWatch, isTrue);
      expect(patterns.first.cashCancels, 1);
    });

    test('rowsToCsv escapes commas and quotes properly', () {
      final csv = rowsToCsv(['Name', 'Note'], [
        ['Paneer, Tikka', 'He said "extra spicy"'],
      ]);
      expect(csv, contains('"Paneer, Tikka"'));
      expect(csv, contains('"He said ""extra spicy"""'));
    });
  });

  group('ReportsScreen 6-tab parity', () {
    testWidgets('switches across Reports, Analytics, Builder, Center, Orders, Cancel & Cash Match',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ReportsScreen(
            initialOrders: [
              {
                'status': 'completed',
                'order_type': 'dine-in',
                'payment_method': 'cash',
                'customer_name': 'Walk-in',
                'total': 500,
                'created_at': '2026-12-26T12:00:00Z',
              },
              {
                'status': 'completed',
                'order_type': 'nc',
                'payment_status': 'nc',
                'nc_reason': 'Staff meal',
                'customer_name': 'Staff',
                'original_subtotal': 200,
                'total': 0,
                'created_at': '2026-12-26T13:00:00Z',
              },
            ],
          ),
        ),
      );
      await tester.pump();

      // Default tab: Reports
      expect(find.text('Reporting & Business Intelligence'), findsOneWidget);
      expect(find.text('Default Reports'), findsOneWidget);
      expect(find.text('Orders & Sales'), findsOneWidget);
      expect(find.text('Repeat Customers'), findsOneWidget);

      // Analytics tab
      await tester.tap(find.text('Analytics'));
      await tester.pump();
      expect(find.text('Advanced Analytics & Reporting'), findsOneWidget);

      // Builder tab
      await tester.tap(find.text('Builder'));
      await tester.pump();
      expect(find.text('Custom Report Builder'), findsOneWidget);
      expect(find.text('MANDATORY COLUMNS (ALWAYS INCLUDED)'), findsOneWidget);

      // Center tab
      await tester.tap(find.text('Center'));
      await tester.pump();
      expect(find.text('Export Center'), findsOneWidget);

      // NC Orders tab
      await tester.tap(find.text('Orders').first);
      await tester.pump();
      expect(find.text('Non-Chargeable Orders'), findsOneWidget);
      expect(find.text('TOTAL NC VALUE'), findsOneWidget);

      // Cancel & Cash Match tab
      await tester.tap(find.text('Cancel & Cash Match'));
      await tester.pump();
      expect(find.text('CASH BILLS CANCELLED'), findsOneWidget);
    });
  });
}
