import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/features/expenses/data/expense_models.dart';
import 'package:swadeshi_pos/features/expenses/presentation/expenses_screen.dart';

void main() {
  group('Expense models parity', () {
    test('normalizes legacy Title Case categories and payment methods', () {
      expect(normalizeExpenseCategory('Ingredients'), 'ingredients');
      expect(normalizeExpenseCategory('Salaries'), 'staff_salary');
      expect(normalizeExpenseCategory('Transport & Fuel'), 'transport');
      expect(normalizePaymentMethod('bank'), 'bank_transfer');
      expect(normalizePaymentMethod('UPI'), 'upi');
      expect(normalizePaymentMethod('unknown'), 'cash');
    });

    test('activeCategoriesCount is 0 when empty (fixes Web No Data bug)', () {
      final summary = computeExpenseSummary(
        const [],
        now: DateTime(2027, 1, 2),
      );
      expect(summary.activeCategoriesCount, 0);
      expect(summary.topCategoryLabel, 'None');
      expect(summary.isNewMonthZero, isTrue);
      expect(summary.budgetIsConfigured, isFalse);
    });

    test('computes due recurring templates not logged this month', () {
      final ref = DateTime(2027, 1, 15);
      final expenses = [
        {
          'id': 'rec-rent',
          'category': 'rent',
          'vendor_name': 'Landlord',
          'amount': 35000,
          'expense_date': '2026-12-05',
          'is_recurring': true,
          'recurring_frequency': 'monthly',
        },
        {
          'id': 'rec-mkt',
          'category': 'marketing',
          'vendor_name': 'Meta',
          'amount': 500,
          'expense_date': '2026-12-10',
          'is_recurring': true,
          'recurring_frequency': 'monthly',
        },
        {
          'id': 'log-mkt',
          'category': 'marketing',
          'vendor_name': 'Meta',
          'amount': 500,
          'expense_date': '2027-01-04',
          'is_recurring': false,
        },
      ];
      final due = computeDueRecurring(expenses, now: ref);
      expect(due.length, 1);
      expect(due.first['id'], 'rec-rent');
    });

    test('computeEffectiveSalary clips approved leaves for monthly & daily staff', () {
      final target = DateTime(2027, 1, 1); // 31 days
      final monthly = computeEffectiveSalary(
        staff: {'id': 's1', 'salary': 31000, 'salary_type': 'monthly'},
        approvedLeaves: [
          {
            'staff_id': 's1',
            'status': 'approved',
            'start_date': '2026-12-30',
            'end_date': '2027-01-03', // 3 days in Jan
          },
          {
            'staff_id': 's1',
            'status': 'pending',
            'start_date': '2027-01-10',
            'end_date': '2027-01-12',
          },
        ],
        targetMonth: target,
      );
      expect(monthly.leaveDays, 3);
      expect(monthly.workingDays, 28);
      expect(monthly.deduction, closeTo(3000, 0.01));
      expect(monthly.effectiveSalary, closeTo(28000, 0.01));

      final daily = computeEffectiveSalary(
        staff: {'id': 's2', 'salary': 600, 'salary_type': 'daily'},
        approvedLeaves: [
          {
            'staff_id': 's2',
            'status': 'approved',
            'start_date': '2027-01-05',
            'end_date': '2027-01-06',
          },
        ],
        targetMonth: target,
      );
      expect(daily.leaveDays, 2);
      expect(daily.workingDays, 29);
      expect(daily.effectiveSalary, closeTo(17400, 0.01));
    });

    test('computes analytics 6-month trend, comparison & payment split', () {
      final ref = DateTime(2027, 1, 15);
      final analytics = computeExpenseAnalytics([
        {
          'category': 'groceries',
          'amount': 2000,
          'expense_date': '2026-12-10',
          'payment_method': 'cash',
        },
        {
          'category': 'groceries',
          'amount': 1500,
          'expense_date': '2027-01-05',
          'payment_method': 'upi',
        },
        {
          'category': 'staff_salary',
          'amount': 3500,
          'expense_date': '2027-01-08',
          'payment_method': 'bank',
        },
      ], now: ref);

      expect(analytics.sixMonthTrend.length, 6);
      expect(analytics.sixMonthTrend.last.amount, closeTo(5000, 0.01));
      expect(analytics.sixMonthTrend[4].amount, closeTo(2000, 0.01));
      expect(analytics.momChangePct, closeTo(150.0, 0.01));
      expect(analytics.staffThisPeriod, closeTo(3500, 0.01));
      expect(analytics.paymentMethodSplit.length, 2);
    });

    test('computes wastage summary & FIFO import summary', () {
      final ref = DateTime(2027, 1, 15);
      final txns = [
        {
          'inventory_item_id': 'i1',
          'transaction_type': 'waste',
          'quantity_change': -0.5,
          'total_cost': -60,
          'created_at': '2027-01-04T10:00:00Z',
          'inventory_items': {'name': 'Broccoli', 'unit': 'kg', 'category': 'Produce'},
        },
        {
          'inventory_item_id': 'i2',
          'transaction_type': 'usage',
          'quantity_change': -2.0,
          'total_cost': -140,
          'created_at': '2027-01-04T12:00:00Z',
          'inventory_items': {'name': 'Milk', 'unit': 'L', 'category': 'Dairy'},
        },
      ];
      final w = computeWastageSummary(txns, monthOffset: 0, now: ref);
      expect(w.totalCost, closeTo(60, 0.01));
      expect(w.totalEntries, 1);
      expect(w.topWastedName, 'Broccoli');

      final imp = computeInventoryImportSummary(txns, monthOffset: 0, now: ref);
      expect(imp.totalUsage, closeTo(140, 0.01));
      expect(imp.totalWaste, closeTo(60, 0.01));
      expect(imp.grandTotal, closeTo(200, 0.01));
    });

    test('escapeCsvCell guards formula injection', () {
      expect(escapeCsvCell('=SUM(A1:A2)'), "'=SUM(A1:A2)");
      expect(escapeCsvCell('Paneer, Fresh'), '"Paneer, Fresh"');
    });
  });

  group('ExpensesScreen widget tests', () {
    final sampleExpenses = [
      {
        'id': 'e1',
        'category': 'groceries',
        'subcategory': 'Vegetables',
        'vendor_name': 'Fresh Mart',
        'amount': 2400,
        'expense_date': '2027-01-01',
        'payment_method': 'upi',
        'status': 'paid',
        'is_recurring': false,
      },
      {
        'id': 'e2',
        'category': 'marketing',
        'vendor_name': 'Instagram Ads',
        'amount': 500,
        'expense_date': '2026-12-10',
        'payment_method': 'card',
        'status': 'paid',
        'is_recurring': true,
        'recurring_frequency': 'monthly',
      },
    ];
    final sampleTxns = [
      {
        'inventory_item_id': 'i1',
        'transaction_type': 'waste',
        'quantity_change': -0.5,
        'total_cost': -60,
        'created_at': '2027-01-01T10:00:00Z',
        'inventory_items': {'name': 'Broccoli', 'unit': 'kg', 'category': 'Produce'},
      },
    ];

    testWidgets('renders all 4 tabs at 360px in light mode with zero overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: ExpensesScreen(
            initialExpenses: sampleExpenses,
            initialInventoryTxns: sampleTxns,
            clockNow: DateTime(2027, 1, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Expenses & Payouts'), findsOneWidget);
      expect(find.text('Expense Trend (30 Days)'), findsOneWidget);

      await tester.tap(find.text('Expenses'));
      await tester.pumpAndSettle();
      expect(find.text('Recurring Expenses Reminder'), findsOneWidget);
      expect(find.text('Fresh Mart'), findsOneWidget);

      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('Monthly Expense Trend'), findsOneWidget);
      expect(find.text('Payment Method Split'), findsOneWidget);

      await tester.tap(find.text('Wastage'));
      await tester.pumpAndSettle();
      expect(find.text('Total Wastage'), findsOneWidget);
      expect(find.text('Items Affected'), findsOneWidget);
      expect(find.text('Broccoli'), findsWidgets);

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly in dark mode and pre-fills Recurring Log sheet', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ExpensesScreen(
            initialExpenses: sampleExpenses,
            initialInventoryTxns: sampleTxns,
            clockNow: DateTime(2027, 1, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Expenses'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('· Log'));
      await tester.pumpAndSettle();
      expect(find.text('Log / Duplicate Expense'), findsOneWidget);
      expect(find.text('Save Expense'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
