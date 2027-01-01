import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/financial/data/financial_models.dart';
import 'package:swadeshi_pos/features/financial/presentation/financial_screen.dart';

void main() {
  group('Financial models parity', () {
    test('computeProfitLoss counts NC orders once and excludes from revenue', () {
      final pl = computeProfitLoss(
        [
          {'id': 'o1', 'status': 'completed', 'total': 1000},
          {'id': 'o2', 'status': 'completed', 'order_type': 'non-chargeable', 'total': 250},
          {'id': 'o3', 'status': 'cancelled', 'total': 999},
        ],
        [
          {'amount': 300, 'category': 'ingredients'},
          {'amount': 150, 'category': 'utilities'},
        ],
      );

      expect(pl.totalRevenue, 1000);
      expect(pl.ncOrderCount, 1);
      expect(pl.ncOrderAmount, 250);
      expect(pl.totalCogs, 300);
      expect(pl.grossProfit, 700);
      expect(pl.totalOpex, 400); // 150 utilities + 250 NC
      expect(pl.netProfit, 300);
      expect(pl.profitMarginPct, closeTo(30.0, 0.01));
    });

    test('computeGstOverview exposes all 5 slabs 0/5/12/18/28 without duplicates', () {
      final gst = computeGstOverview(
        [
          {'id': 'o1', 'status': 'completed', 'total': 1050},
        ],
        [
          {
            'id': 'i1',
            'status': 'sent',
            'customer_gstin': '27ABCDE1234F1Z5',
            'subtotal': 1000,
            'tax_amount': 180,
            'cgst_amount': 90,
            'sgst_amount': 90,
            'invoice_line_items': [
              {
                'description': 'Event Hall',
                'hsn_code': '996331',
                'quantity': 1,
                'unit_price': 1000,
                'tax_rate': 18,
              }
            ],
          }
        ],
      );

      expect(gst.slabs.map((s) => s.key).toList(), [
        'exempt',
        'gst5',
        'gst12',
        'gst18',
        'gst28',
      ]);
      expect(gst.slabs[1].tax, closeTo(50, 0.01)); // 5% of 1000
      expect(gst.slabs[3].tax, closeTo(180, 0.01)); // 18% of 1000
      expect(gst.b2bCount, 1);
      expect(gst.b2cCount, 1);
    });

    test('computeProfitLoss sums both staff and salaries categories', () {
      final pl = computeProfitLoss(
        [
          {'id': 'o1', 'status': 'completed', 'total': 3000},
        ],
        [
          {'amount': 1000, 'category': 'staff'},
          {'amount': 500, 'category': 'salaries'},
        ],
      );
      expect(pl.staffSalaries, 1500);
      expect(pl.totalOpex, 1500);
      expect(pl.netProfit, 1500);
    });

    test('computeGstOverview handles explicit zero tax, rounding tolerance, and non-5% HSN', () {
      final gst = computeGstOverview(
        [
          {'id': 'o_zero', 'status': 'completed', 'total': 1000, 'tax_amount': 0},
          {'id': 'o_18', 'status': 'completed', 'total': 1180, 'tax_amount': 180},
        ],
        [
          {
            'id': 'i_round',
            'status': 'sent',
            'subtotal': 2380.95,
            'tax_amount': 119.05,
          },
        ],
      );
      expect(gst.slabs[0].taxable, closeTo(1000, 0.01)); // explicit zero tax -> exempt
      expect(gst.slabs[0].tax, 0);
      expect(gst.slabs[1].tax, closeTo(119.05, 0.01)); // 5.0001% -> gst5 (not gst12)
      expect(gst.slabs[3].tax, closeTo(180, 0.01)); // 18% order -> gst18
      expect(gst.hsnRows.any((r) => r.rate == 18 && r.totalTax == 180), isTrue);
    });

    test('computeGstFilingDates handles Indian FY boundary and overdue reminders', () {
      final janDates = computeGstFilingDates(DateTime(2027, 1, 15));
      expect(janDates[0].period, 'January 2027');
      expect(janDates[2].period, 'FY 2026-27');
      expect(janDates[2].date, DateTime(2027, 12, 31));

      final aprDates = computeGstFilingDates(DateTime(2027, 4, 5));
      expect(aprDates[0].period, 'March 2027');
      expect(aprDates[0].date, DateTime(2027, 4, 11));
      expect(aprDates[2].period, 'FY 2027-28');
      expect(aprDates[2].date, DateTime(2028, 12, 31));
    });

    test('isDateBeforeToday keeps due-today invoices out of overdue', () {
      final ref = DateTime(2027, 1, 15, 18, 0);
      expect(isDateBeforeToday('2027-01-15', ref), isFalse);
      expect(isDateBeforeToday('2027-01-14', ref), isTrue);
    });

    test('computeRecentTrendBuckets excludes yesterday orders from Today chart', () {
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day - 1, 18, 0);
      final points = computeRecentTrendBuckets(
        [
          {
            'id': 'y1',
            'status': 'completed',
            'total': 500,
            'created_at': yesterday.toUtc().toIso8601String(),
          },
        ],
        const [],
        daysWindow: 1,
      );
      expect(points.fold<double>(0, (s, p) => s + p.revenue), 0);
    });

    test('computeCashFlowSummary flags overdue invoices accurately', () {
      final cf = computeCashFlowSummary(
        [
          {
            'id': 'inv1',
            'status': 'sent',
            'total_amount': 2000,
            'paid_amount': 500,
            'due_date': '2025-01-01',
          },
          {
            'id': 'inv2',
            'status': 'paid',
            'total_amount': 1000,
            'paid_amount': 1000,
            'due_date': '2025-01-01',
          },
          {
            'id': 'inv3',
            'status': 'sent',
            'total_amount': 800,
            'paid_amount': 0,
            'due_date': '2027-01-20',
          },
        ],
        [
          {'amount': 1500, 'payment_date': '2026-12-25'},
          {'amount': 999, 'payment_date': '2026-06-01'},
        ],
        now: DateTime(2027, 1, 1),
      );

      expect(cf.unpaidCount, 2);
      expect(cf.overdueCount, 1);
      expect(cf.receivables, 2300);
      expect(cf.dueNext30d, 800);
      expect(cf.overdueAmount, 1500);
      expect(cf.collectedAmount, 2499);
      expect(cf.collectedLast30d, 1500);
    });
  });

  group('FinancialScreen hub & drill-down', () {
    testWidgets('shows all 6 tools without horizontal scroll and drills into P&L and GST',
        (tester) async {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: FinancialScreen(
            initialOrders: [
              {
                'id': 'o1',
                'status': 'completed',
                'total': 5000,
                'created_at': nowIso,
              },
              {
                'id': 'o2',
                'status': 'completed',
                'order_type': 'non-chargeable',
                'total': 500,
                'created_at': nowIso,
              },
            ],
            initialExpenses: const [
              {'id': 'e1', 'amount': 1000, 'category': 'ingredients'},
            ],
            initialInvoices: [
              {
                'id': 'i1',
                'invoice_number': 'INV-001',
                'customer_name': 'Apex Events',
                'status': 'sent',
                'total_amount': 2500,
                'paid_amount': 0,
                'invoice_date': DateTime.now().toIso8601String().split('T').first,
                'due_date': '2025-12-01',
                'subtotal': 2380.95,
                'tax_amount': 119.05,
              },
            ],
            initialPayments: const [
              {'id': 'p1', 'amount': 1200, 'payment_method': 'upi'},
            ],
            initialBudgets: const [
              {
                'id': 'b1',
                'budget_name': 'Kitchen Opex',
                'budget_type': 'monthly',
                'budget_year': 2027,
                'budget_line_items': [
                  {'budgeted_amount': 10000, 'actual_amount': 4500},
                ],
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Test invariants preserved
      expect(find.text('Financial P&L & GST'), findsOneWidget);

      // All 6 tools visible directly on Hub
      expect(find.text('Profit & Loss'), findsOneWidget);
      expect(find.text('Cash Flow'), findsOneWidget);
      expect(find.text('Invoices'), findsOneWidget);
      expect(find.text('Budgets'), findsOneWidget);
      expect(find.text('GST & Tax'), findsOneWidget);
      expect(find.text('Reports & Drawer'), findsOneWidget);

      final mainScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Revenue vs Expenses'),
        200,
        scrollable: mainScrollable,
      );
      expect(find.text('Revenue vs Expenses'), findsOneWidget);

      // Scroll back up to drill into Profit & Loss: % margin + single NC row
      await tester.scrollUntilVisible(
        find.text('Profit & Loss'),
        -200,
        scrollable: mainScrollable,
      );
      await tester.tap(find.text('Profit & Loss'));
      await tester.pumpAndSettle();
      expect(find.text('Profit & Loss Statement'), findsOneWidget);
      expect(find.text('70.0%'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Non-Chargeable (NC) Orders'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Non-Chargeable (NC) Orders'), findsOneWidget);

      // Navigate back to Hub
      await tester.tap(find.byIcon(LucideIcons.chevronLeft));
      await tester.pumpAndSettle();
      expect(find.text('ALL FINANCIAL TOOLS'), findsOneWidget);

      // Drill into GST & Tax: all 5 slabs visible without horizontal scrolling
      await tester.ensureVisible(find.text('GST & Tax'));
      await tester.tap(find.text('GST & Tax'));
      await tester.pumpAndSettle();
      expect(find.text('GST & Tax Compliance'), findsOneWidget);
      expect(find.text('GSTR-1'), findsOneWidget);
      expect(find.text('GSTR-3B'), findsOneWidget);
      expect(find.text('ITC'), findsOneWidget);
      expect(find.text('HSN'), findsOneWidget);
      expect(find.text('Dates'), findsOneWidget);
      final gstScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('0% Exempt'), 150, scrollable: gstScrollable);
      expect(find.text('0% Exempt'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('GST @ 5%'), 150, scrollable: gstScrollable);
      expect(find.text('GST @ 5%'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('GST @ 12%'), 150, scrollable: gstScrollable);
      expect(find.text('GST @ 12%'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('GST @ 18%'), 150, scrollable: gstScrollable);
      expect(find.text('GST @ 18%'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('GST @ 28%'), 150, scrollable: gstScrollable);
      expect(find.text('GST @ 28%'), findsOneWidget);
    });

    testWidgets('renders without overflow on 390x844 phone screen', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nowIso = DateTime.now().toUtc().toIso8601String();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: FinancialScreen(
            initialOrders: [
              {
                'id': 'o1',
                'status': 'completed',
                'total': 12500,
                'created_at': nowIso,
              },
            ],
            initialExpenses: const [
              {'id': 'e1', 'amount': 3200, 'category': 'ingredients'},
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Financial P&L & GST'), findsOneWidget);
      expect(find.text('Profit & Loss'), findsOneWidget);
      expect(find.text('Reports & Drawer'), findsOneWidget);
    });

    testWidgets('renders cleanly in dark mode', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const FinancialScreen(
            initialOrders: [],
            initialExpenses: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Financial P&L & GST'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
