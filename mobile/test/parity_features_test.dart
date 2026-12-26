import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:swadeshi_pos/core/security/manager_pin_helper.dart';
import 'package:swadeshi_pos/core/services/app_update_service.dart';
import 'package:swadeshi_pos/core/services/whatsapp_service.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/financial/presentation/widgets/cash_drawer_reconciliation_card.dart';
import 'package:swadeshi_pos/features/security/presentation/widgets/bill_cancellation_logs_sheet.dart';

void main() {
  group('ManagerPinHelper', () {
    test('produces deterministic restaurant-scoped pin digests', () {
      final d1 = ManagerPinHelper.hashPin('rest-1', '1234');
      final d2 = ManagerPinHelper.hashPin('rest-1', ' 1234 ');
      final d3 = ManagerPinHelper.hashPin('rest-2', '1234');
      final d4 = ManagerPinHelper.hashPin('rest-1', '9999');

      expect(d1, equals(d2));
      expect(d1.length, equals(32));
      expect(d1, isNot(equals(d3)));
      expect(d1, isNot(equals(d4)));
    });
  });

  group('CashDrawerReconciliation math & widget', () {
    test('computes cash sales from split payments and excludes NC orders', () {
      final now = DateTime.now();
      final todayIso = now.toUtc().toIso8601String();
      final dateStr = DateFormat('yyyy-MM-dd').format(now);

      final orders = [
        {
          'status': 'completed',
          'order_type': 'dine_in',
          'payment_method': 'cash',
          'total': 500,
          'created_at': todayIso,
        },
        {
          'status': 'completed',
          'order_type': 'takeaway',
          'payment_method': 'split',
          'split_payments': [
            {'method': 'Cash', 'amount': 200},
            {'method': 'UPI', 'amount': 300},
          ],
          'total': 500,
          'created_at': todayIso,
        },
        {
          'status': 'completed',
          'order_type': 'non-chargeable',
          'payment_method': 'cash',
          'total': 999,
          'created_at': todayIso,
        },
        {
          'status': 'cancelled',
          'order_type': 'dine_in',
          'payment_method': 'cash',
          'total': 400,
          'created_at': todayIso,
        },
      ];

      final expenses = [
        {'amount': 150, 'payment_method': 'cash', 'expense_date': dateStr},
        {'amount': 300, 'payment_method': 'upi', 'expense_date': dateStr},
      ];

      final cashSales = sumCashFromOrdersAndExpenses(orders: orders, day: now);
      final cashExp = sumTodayCashExpenses(expenses, day: now);

      expect(cashSales, equals(700.0));
      expect(cashExp, equals(150.0));

      final matched = computeCashDrawerReconciliation(
        openingCash: 1000,
        posCashSales: cashSales,
        cashExpenses: cashExp,
        actualCash: 1550,
      );
      expect(matched.expectedCash, equals(1550.0));
      expect(matched.variance, equals(0.0));
      expect(matched.isMatched, isTrue);

      final short = computeCashDrawerReconciliation(
        openingCash: 1000,
        posCashSales: cashSales,
        cashExpenses: cashExp,
        actualCash: 1500,
      );
      expect(short.isShort, isTrue);
      expect(short.variance, equals(-50.0));
    });

    testWidgets('CashDrawerReconciliationCard renders & updates variance on phone',
        (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final now = DateTime.now();
      final todayIso = now.toUtc().toIso8601String();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: CashDrawerReconciliationCard(
                orders: [
                  {
                    'status': 'completed',
                    'order_type': 'qsr',
                    'payment_method': 'cash',
                    'total': 500,
                    'created_at': todayIso,
                  },
                ],
                expenses: const [],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shift Cash Drawer Reconciliation'), findsOneWidget);
      expect(find.text('Enter Physical Cash'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Actual Cash Counted (₹)'),
        '500',
      );
      await tester.pumpAndSettle();

      expect(find.text('Matched ✓'), findsOneWidget);
    });
  });

  group('AppUpdateStatus version checks', () {
    test('detects mandatory & optional updates accurately', () {
      const status = AppUpdateStatus(
        enabled: true,
        currentVersion: '1.0.0',
        latestVersion: '1.0.137',
        requiredVersion: '1.0.136',
        downloadUrl: 'https://play.google.com/store',
      );
      expect(status.isMandatory, isTrue);
      expect(status.isUpdateAvailable, isTrue);

      const upToDate = AppUpdateStatus(
        enabled: true,
        currentVersion: '1.0.137',
        latestVersion: '1.0.137',
        requiredVersion: '1.0.136',
        downloadUrl: 'https://play.google.com/store',
      );
      expect(upToDate.isMandatory, isFalse);
      expect(upToDate.isUpdateAvailable, isFalse);
    });
  });

  group('BillCancellationLogsSheet', () {
    testWidgets('renders approved & denied logs cleanly on narrow screen',
        (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: BillCancellationLogsSheet(
              initialLogs: [
                {
                  'id': 'c1',
                  'bill_number': '1042',
                  'bill_amount': 850,
                  'attempt_status': 'approved',
                  'cancelled_by_name': 'Cashier Ravi',
                  'reason': 'Wrong table billed',
                  'payment_method': 'cash',
                  'created_at': '2026-12-16T12:00:00Z',
                },
                {
                  'id': 'c2',
                  'bill_number': '1043',
                  'bill_amount': 420,
                  'attempt_status': 'denied',
                  'cancelled_by_name': 'Cashier Ravi',
                  'reason': 'Incorrect PIN',
                  'created_at': '2026-12-16T12:05:00Z',
                },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bill Cancellation Report'), findsOneWidget);
      expect(find.text('APPROVED'), findsOneWidget);
      expect(find.text('DENIED'), findsOneWidget);
      expect(find.textContaining('Bill #1042'), findsOneWidget);
    });
  });

  group('WhatsAppBillService', () {
    test('normalizes 10-digit, leading-zero, and prefixed Indian numbers', () {
      expect(WhatsAppBillService.normalizePhone('9876543210'), equals('919876543210'));
      expect(WhatsAppBillService.normalizePhone('09876543210'), equals('919876543210'));
      expect(WhatsAppBillService.normalizePhone('+91 98765-43210'), equals('919876543210'));
    });
  });
}
