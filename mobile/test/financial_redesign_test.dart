import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:swadeshi_pos/core/access/access_controller.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/financial/data/financial_models.dart';
import 'package:swadeshi_pos/features/financial/presentation/financial_screen.dart';
import 'package:swadeshi_pos/features/financial/presentation/widgets/financial_sub_screens.dart';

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
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5.0,
          pricesIncludeTax: true,
          stateCode: '29-Karnataka',
        ),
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
      expect(gst.placeOfSupply, '29-Karnataka');
    });

    test('Non-GST cafe never invents 5% tax when tax_amount is null', () {
      final gst = computeGstOverview(
        [
          {'id': 'o1', 'status': 'completed', 'total': 1050},
          {'id': 'o2', 'status': 'completed', 'total': 500, 'tax_amount': null},
        ],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.none,
          stateCode: '14-Manipur',
        ),
      );
      expect(gst.totalTax, 0);
      expect(gst.cgst, 0);
      expect(gst.sgst, 0);
      expect(gst.totalTaxable, 1550);
      expect(gst.fyTurnover, 1550);
      expect(gstThresholdForState('14-Manipur'), 1000000);
      expect(gstThresholdForState('27-Maharashtra'), 2000000);
    });

    test('Composition 5% computes 2.5% CGST + 2.5% SGST and charges ₹0 customer tax', () {
      final gst = computeGstOverview(
        [
          {'id': 'o1', 'status': 'completed', 'total': 10000},
        ],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.composition,
          gstin: '27AABCK4821F1Z3',
          stateCode: '27-Maharashtra',
        ),
        now: DateTime(2027, 1, 15),
      );
      expect(gst.totalTax, 0);
      expect(gst.cmp08, isNotNull);
      expect(gst.cmp08!.taxRate, 5.0);
      expect(gst.cmp08!.quarterTurnover, 10000);
      expect(gst.cmp08!.totalTax, 500);
      expect(gst.cmp08!.cgst, 250);
      expect(gst.cmp08!.sgst, 250);
      expect(gst.cmp08!.annualCap, 15000000.0);
      expect(GstRegistrationMode.composition.label, 'Composition 5%');
    });

    test('Composition cap uses ₹75L for special category states per Notification 14/2019-CT', () {
      for (final code in [
        '05-Uttarakhand',
        '11-Sikkim',
        '12-Arunachal Pradesh',
        '13-Nagaland',
        '14-Manipur',
        '15-Mizoram',
        '16-Tripura',
        '17-Meghalaya',
      ]) {
        expect(compositionCapForState(code), 7500000.0, reason: code);
      }
      expect(compositionCapForState('27-Maharashtra'), 15000000.0);

      final uk = computeCmp08Summary(
        quarterTurnover: 100000,
        fyTurnover: 8000000,
        stateCode: '05-Uttarakhand',
        now: DateTime(2027, 1, 15),
      );
      expect(uk.annualCap, 7500000.0);
      expect(uk.totalTax, 5000.0);
      expect(uk.cgst, 2500.0);
      expect(uk.sgst, 2500.0);
    });

    test('FY and quarter helpers include final-second milliseconds via exclusive upper bound', () {
      final ref = DateTime(2027, 3, 31, 12, 0);
      final gst = computeGstOverview(
        [
          {
            'id': 'o_last_sec',
            'status': 'completed',
            'total': 1000,
            'created_at': DateTime(2027, 3, 31, 23, 59, 59, 500).toIso8601String(),
          },
          {
            'id': 'o_next_fy',
            'status': 'completed',
            'total': 500,
            'created_at': DateTime(2027, 4, 1, 0, 0, 0).toIso8601String(),
          },
        ],
        const [],
        gstSettings: const GstSettings(mode: GstRegistrationMode.composition),
        now: ref,
      );
      expect(gst.fyTurnover, 1000);
      expect(gst.cmp08!.quarterTurnover, 1000);
    });

    test('GSTR-3B taxable31a excludes exempt/nil-rated supplies', () {
      final gst = computeGstOverview(
        [
          {'id': 'o_exempt', 'status': 'completed', 'total': 100, 'tax_amount': 0},
          {'id': 'o_taxable', 'status': 'completed', 'total': 105, 'tax_amount': 5},
        ],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5,
          pricesIncludeTax: true,
        ),
      );
      expect(gst.totalTaxable, closeTo(200, 0.01));
      expect(gst.exemptTaxable, closeTo(100, 0.01));
      expect(gst.taxable31a, closeTo(100, 0.01));
    });

    test('POS order with valid buyer_gstin is classified as B2B', () {
      final gst = computeGstOverview(
        [
          {
            'id': 'o_b2b',
            'status': 'completed',
            'total': 1050,
            'tax_amount': 50,
            'buyer_gstin': '27AABCK4821F1Z3',
          },
          {
            'id': 'o_bad_gstin',
            'status': 'completed',
            'total': 210,
            'tax_amount': 10,
            'buyer_gstin': 'INVALID',
          },
        ],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5,
          pricesIncludeTax: true,
        ),
      );
      expect(gst.b2bCount, 1);
      expect(gst.b2bTaxable, closeTo(1000, 0.01));
      expect(gst.b2cCount, 1);
      expect(gst.b2cTaxable, closeTo(200, 0.01));
    });

    test('Regular order missing tax_amount always extracts tax inclusively from final total', () {
      final gst = computeGstOverview(
        [
          {'id': 'o_final_105', 'status': 'completed', 'total': 105},
        ],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5,
          pricesIncludeTax: false,
        ),
      );
      expect(gst.totalTaxable, closeTo(100, 0.01));
      expect(gst.totalTax, closeTo(5, 0.01));
    });

    test('excludes canceled, void, pending_approval, rejected, and complimentary orders', () {
      final orders = [
        {'id': 'ok', 'status': 'completed', 'total': 500},
        {'id': 's1', 'status': 'cancelled', 'total': 100},
        {'id': 's2', 'status': 'canceled', 'total': 100},
        {'id': 's3', 'status': 'deleted', 'total': 100},
        {'id': 's4', 'status': 'held', 'total': 100},
        {'id': 's5', 'status': 'void', 'total': 100},
        {'id': 's6', 'status': 'pending_approval', 'total': 100},
        {'id': 's7', 'status': 'rejected', 'total': 100},
        {'id': 's8', 'status': 'complimentary', 'total': 100},
      ];
      final pl = computeProfitLoss(orders, const []);
      expect(pl.totalRevenue, 500);
      expect(pl.orderCount, 1);

      final gst = computeGstOverview(
        orders,
        const [],
        gstSettings: const GstSettings(mode: GstRegistrationMode.none),
      );
      expect(gst.posOrderCount, 1);
      expect(gst.totalTaxable, 500);
    });

    test('Regular 5% inclusive vs exclusive and ITC eligibility rule', () {
      final incl = calculateBillTax(
        amount: 210,
        rate: 5,
        inclusive: true,
        registrationType: 'regular',
      );
      expect(incl.taxable, closeTo(200, 0.01));
      expect(incl.tax, closeTo(10, 0.01));
      expect(incl.total, closeTo(210, 0.01));

      final excl = calculateBillTax(
        amount: 200,
        rate: 5,
        inclusive: false,
        registrationType: 'regular',
      );
      expect(excl.taxable, closeTo(200, 0.01));
      expect(excl.tax, closeTo(10, 0.01));
      expect(excl.total, closeTo(210, 0.01));

      expect(isItcEligibleForRate(5), isFalse);
      expect(isItcEligibleForRate(12), isFalse);
      expect(isItcEligibleForRate(18), isTrue);

      final reg5 = computeGstOverview(
        [{'id': 'o1', 'status': 'completed', 'total': 210}],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5,
          pricesIncludeTax: false,
        ),
        purchaseItc: 500,
      );
      expect(reg5.totalTaxable, closeTo(200, 0.01));
      expect(reg5.totalTax, closeTo(10, 0.01));
      expect(reg5.itcAllowed, isFalse);
      expect(reg5.eligibleItc, 0);

      final reg18 = computeGstOverview(
        [{'id': 'o1', 'status': 'completed', 'total': 1180}],
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 18,
          pricesIncludeTax: false,
        ),
        purchaseItc: 100,
      );
      expect(reg18.totalTaxable, closeTo(1000, 0.01));
      expect(reg18.totalTax, closeTo(180, 0.01));
      expect(reg18.itcAllowed, isTrue);
      expect(reg18.eligibleItc, 100);
      expect(reg18.netPayable, closeTo(80, 0.01));
    });

    test('isValidGstin validates 15-char GSTIN and deduplicates linked invoice.order_id', () {
      expect(isValidGstin('27AABCK4821F1Z3'), isTrue);
      expect(isValidGstin('27aabck4821f1z3'), isTrue);
      expect(isValidGstin('NOT SET'), isFalse);
      expect(isValidGstin('27ABC'), isFalse);
      expect(deriveStateCodeFromGstin('29AABCK4821F1Z3'), '29-Karnataka');

      final gst = computeGstOverview(
        [
          {'id': 'ord-linked-1', 'status': 'completed', 'total': 1050},
          {'id': 'ord-free-2', 'status': 'completed', 'total': 210},
          {'id': 'ord-nc', 'status': 'completed', 'order_type': 'nc', 'total': 500},
          {'id': 'ord-cancelled', 'status': 'cancelled', 'total': 999},
        ],
        [
          {
            'id': 'inv-1',
            'order_id': 'ord-linked-1',
            'status': 'sent',
            'subtotal': 1000,
            'tax_amount': 50,
            'total_amount': 1050,
          },
        ],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5,
          pricesIncludeTax: true,
        ),
      );
      expect(gst.posOrderCount, 1); // ord-linked-1 deduped, nc & cancelled skipped
      expect(gst.invoiceCount, 1);
      expect(gst.totalTaxable, closeTo(1200, 0.01));
      expect(gst.totalTax, closeTo(60, 0.01));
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
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.regular,
          defaultGstRate: 5.0,
          pricesIncludeTax: true,
        ),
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
      AccessController().updateGstSettings(
        gstin: '27AABCK4821F1Z3',
        registrationType: 'regular',
        defaultGstRate: 5.0,
        pricesIncludeTax: true,
        stateCode: '27-Maharashtra',
      );
      addTearDown(AccessController().clear);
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

      // Drill into GST & Tax: active slabs shown by default, toggle reveals all 5
      await tester.ensureVisible(find.text('GST & Tax'));
      await tester.tap(find.text('GST & Tax'));
      await tester.pumpAndSettle();
      expect(find.text('GST & Tax Compliance'), findsOneWidget);
      expect(find.text('GSTR-1'), findsAtLeastNWidgets(1));
      expect(find.text('GSTR-3B'), findsAtLeastNWidgets(1));
      expect(find.text('ITC'), findsOneWidget);
      expect(find.text('HSN'), findsOneWidget);
      expect(find.text('Dates'), findsOneWidget);
      final gstScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.textContaining('Show empty slabs'),
        150,
        scrollable: gstScrollable,
      );
      await tester.tap(find.textContaining('Show empty slabs'));
      await tester.pumpAndSettle();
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

    testWidgets('GstSubView renders Non-GST and Composition modes cleanly at 360px',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const nonGstSettings = GstSettings(mode: GstRegistrationMode.none);
      final nonGst = computeGstOverview(
        const [{'id': 'o1', 'status': 'completed', 'total': 1000}],
        const [],
        gstSettings: nonGstSettings,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: GstSubView(
              gst: nonGst,
              filingDates: computeGstFilingDates(DateTime(2027, 1, 15)),
              periodLabel: 'Last 30 Days',
              gstSettings: nonGstSettings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹0 tax charged'), findsOneWidget);
      expect(tester.takeException(), isNull);

      const compSettings = GstSettings(
        mode: GstRegistrationMode.composition,
        gstin: '05AABCK4821F1Z3',
        stateCode: '05-Uttarakhand',
      );
      final comp = computeGstOverview(
        const [{'id': 'o1', 'status': 'completed', 'total': 10000}],
        const [],
        gstSettings: compSettings,
        fyTurnoverComplete: false,
        now: DateTime(2027, 1, 15),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: GstSubView(
              gst: comp,
              filingDates: computeGstFilingDates(DateTime(2027, 1, 15)),
              periodLabel: 'Last 30 Days',
              gstSettings: compSettings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy CMP-08'), findsOneWidget);
      expect(find.textContaining('5% Flat'), findsOneWidget);
      expect(find.textContaining('₹75L'), findsOneWidget);
      expect(find.textContaining('Partial window'), findsOneWidget);
      final compScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.textContaining('June 30'),
        150,
        scrollable: compScrollable,
      );
      expect(find.textContaining('June 30'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GstSubView flags stale settings on rate/inclusive/state change and separates 3.1(a) vs 3.1(c)',
        (tester) async {
      const baseSettings = GstSettings(
        mode: GstRegistrationMode.regular,
        gstin: '27AABCK4821F1Z3',
        defaultGstRate: 5.0,
        pricesIncludeTax: true,
        stateCode: '27-Maharashtra',
      );
      const updatedRateSettings = GstSettings(
        mode: GstRegistrationMode.regular,
        gstin: '27AABCK4821F1Z3',
        defaultGstRate: 18.0,
        pricesIncludeTax: true,
        stateCode: '27-Maharashtra',
      );
      final mixed = computeGstOverview(
        const [
          {'id': 'o_ex', 'status': 'completed', 'total': 100, 'tax_amount': 0},
          {'id': 'o_tx', 'status': 'completed', 'total': 105, 'tax_amount': 5},
        ],
        const [],
        gstSettings: baseSettings,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: GstSubView(
              gst: mixed,
              filingDates: computeGstFilingDates(DateTime(2027, 1, 15)),
              periodLabel: 'Last 30 Days',
              gstSettings: updatedRateSettings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('GST settings updated'), findsOneWidget);
      await tester.tap(find.text('GSTR-3B'));
      await tester.pumpAndSettle();
      expect(find.text('3.1(a)'), findsOneWidget);
      expect(find.text('3.1(c)'), findsOneWidget);
      expect(find.textContaining('Taxable ₹100'), findsOneWidget);
      expect(find.textContaining('Nil/Exempt ₹100'), findsOneWidget);
      expect(tester.takeException(), isNull);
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

    test('CR2 #5/#11/#14: excludes open kitchen orders, preserves recorded tax, separates quarter completeness', () {
      final ref = DateTime(2027, 1, 15, 12, 0);
      final orders = [
        {'id': 'done_reg', 'status': 'completed', 'total': 105, 'tax_amount': 5, 'gst_registration_type': 'regular', 'created_at': '2027-01-15T08:00:00Z'},
        {'id': 'done_none', 'status': 'completed', 'total': 200, 'tax_amount': 0, 'gst_registration_type': 'none', 'created_at': '2027-01-15T09:00:00Z'},
        {'id': 'open_pending', 'status': 'pending', 'total': 500, 'created_at': '2027-01-15T10:00:00Z'},
        {'id': 'open_prep', 'status': 'preparing', 'total': 300, 'created_at': '2027-01-15T10:05:00Z'},
        {'id': 'open_ready', 'status': 'ready', 'total': 200, 'created_at': '2027-01-15T10:10:00Z'},
        {'id': 'open_kot', 'status': 'kot_sent', 'total': 400, 'created_at': '2027-01-15T10:15:00Z'},
      ];

      final noneMode = computeGstOverview(
        orders,
        const [],
        gstSettings: const GstSettings(mode: GstRegistrationMode.none),
        now: ref,
      );
      expect(noneMode.posOrderCount, 2);
      expect(noneMode.fyTurnover, closeTo(300, 0.01));
      expect(noneMode.totalTax, closeTo(5, 0.01));
      expect(noneMode.cgst, closeTo(2.5, 0.01));
      expect(noneMode.sgst, closeTo(2.5, 0.01));

      final compOverride = computeGstOverview(
        orders,
        const [],
        gstSettings: const GstSettings(
          mode: GstRegistrationMode.composition,
          gstin: '27AABCK4821F1Z3',
          stateCode: '27-Maharashtra',
        ),
        fyTurnoverOverride: 5000000,
        now: ref,
      );
      expect(compOverride.totalTax, closeTo(5, 0.01));
      expect(compOverride.cmp08!.quarterTurnover, closeTo(300, 0.01));
      expect(isFullFyWindow(compOverride, 'Today'), isTrue);
      expect(isFullQuarterWindow(compOverride, 'Today'), isFalse);

      // P&L status policy stays unchanged.
      final pl = computeProfitLoss(orders, const []);
      expect(pl.foodSales, closeTo(1705, 0.01));
    });

    testWidgets('GstSubView keeps partial-quarter warning with FY override and resets checklists on period change',
        (tester) async {
      const compSettings = GstSettings(
        mode: GstRegistrationMode.composition,
        gstin: '27AABCK4821F1Z3',
        stateCode: '27-Maharashtra',
      );
      final gst = computeGstOverview(
        const [
          {'id': 'o1', 'status': 'completed', 'total': 1000, 'created_at': '2027-01-15T08:00:00Z'},
        ],
        const [],
        gstSettings: compSettings,
        fyTurnoverOverride: 5000000,
        now: DateTime(2027, 1, 15),
      );
      Widget build(String label) => MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: GstSubView(
                gst: gst,
                filingDates: computeGstFilingDates(DateTime(2027, 1, 15)),
                periodLabel: label,
                gstSettings: compSettings,
              ),
            ),
          );

      await tester.pumpWidget(build('Today'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Partial quarter:'), findsOneWidget);
      expect(find.text('Window Turnover'), findsOneWidget);

      final scroll = find.byType(Scrollable).first;
      final step2 = find.text('2. Copy numbers into CMP-08 Table 3(1)');
      await tester.scrollUntilVisible(step2, 150, scrollable: scroll);
      await tester.ensureVisible(step2);
      await tester.pumpAndSettle();
      await tester.tap(step2);
      await tester.pumpAndSettle();
      expect(find.text('2/3 done'), findsOneWidget);

      // Ordinary rebuild preserves checklist.
      await tester.pumpWidget(build('Today'));
      await tester.pumpAndSettle();
      expect(find.text('2/3 done'), findsOneWidget);

      // Period change resets checklist.
      await tester.pumpWidget(build('Last 7 Days'));
      await tester.pumpAndSettle();
      expect(find.text('1/3 done'), findsOneWidget);
      expect(tester.takeException(), isNull);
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
