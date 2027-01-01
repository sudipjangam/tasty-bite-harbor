import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/marketing/data/marketing_models.dart';
import 'package:swadeshi_pos/features/marketing/data/marketing_service.dart';
import 'package:swadeshi_pos/features/marketing/presentation/marketing_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  final fixedNow = DateTime(2027, 1, 15, 12, 0);

  final sampleBundle = MarketingBundle(
    campaigns: [
      {
        'id': 'c1',
        'name': 'Weekend Paneer Combo',
        'description': '15% off on paneer dishes',
        'discount_percentage': 15,
        'discount_amount': 0,
        'promotion_code': 'WEEKEND15',
        'start_date': '2027-01-01',
        'end_date': '2027-01-31',
        'status': 'active',
        'is_active': true,
      },
      {
        'id': 'c2',
        'name': 'Old Summer Offer',
        'discount_percentage': 20,
        'discount_amount': 0,
        'promotion_code': 'SUMMER20',
        'start_date': '2026-04-01',
        'end_date': '2026-04-30',
        'status': 'active',
        'is_active': true,
      },
    ],
    waSends: [
      {
        'id': 's1',
        'campaign_id': 'c1',
        'customer_name': 'Sunita Jangam',
        'customer_phone': '9146935932',
        'template_name': 'loyalty_earned',
        'status': 'delivered',
        'sent_at': '2027-01-12T10:00:00',
      },
      {
        'id': 's2',
        'campaign_id': 'c1',
        'customer_name': 'Sudip Jangam',
        'customer_phone': '8369863224',
        'template_name': 'loyalty_earned',
        'status': 'failed',
        'failure_reason': 'Variable count mismatch',
        'sent_at': '2027-01-12T10:01:00',
      },
    ],
    templates: [
      {
        'id': 't1',
        'name': 'loyalty_earned',
        'display_name': 'Loyalty Earned',
        'category': 'MARKETING',
        'status': 'approved',
        'body': 'Hi {{customer_name}}, enjoy {{amount}} with {{discount_code}}!',
      },
    ],
    customers: [
      {'id': 'u1', 'name': 'Sunita Jangam', 'phone': '9146935932', 'visit_count': 12, 'total_spent': 8400, 'last_visit_date': '2027-01-10'},
      {'id': 'u2', 'name': 'Rohan Patil', 'phone': '9822145678', 'visit_count': 1, 'total_spent': 450, 'last_visit_date': '2026-11-01'},
      {'id': 'g1', 'name': 'POS', 'phone': '9999999999', 'visit_count': 0, 'total_spent': 0},
      {'id': 'g2', 'name': 'T3', 'phone': '8888888888', 'visit_count': 0, 'total_spent': 0},
      {'id': 'g3', 'name': 'Table Stone 2', 'phone': '7777777777', 'visit_count': 0, 'total_spent': 0},
    ],
    orders: [
      {'id': 'o1', 'total': 1200, 'status': 'completed', 'discount_notes': 'Promo WEEKEND15 applied', 'created_at': '2027-01-13T18:00:00'},
    ],
    walletBalance: 90.80,
    walletTxns: [
      {'id': 'tx1', 'amount': -0.93, 'transaction_type': 'deduction', 'description': 'WA broadcast'},
    ],
    restaurantPhone: '9876543210',
  );

  group('Marketing models', () {
    test('filters ghost customers and keeps single WA rate truth', () {
      final segs = computeMarketingSegments(sampleBundle.customers, now: fixedNow);
      final all = segs.firstWhere((s) => s.key == MarketingSegmentKey.all);
      expect(all.customers.length, 2); // excludes POS, T3, Table Stone 2
      expect(rateForTemplateCategory('MARKETING'), kWaRateMarketing);
      expect(rateForTemplateCategory('UTILITY'), kWaRateUtility);
    });

    test('computes honest WA stats and promo ROI', () {
      final roi = computeMarketingRoi(
        campaigns: sampleBundle.campaigns,
        waSends: sampleBundle.waSends,
        templates: sampleBundle.templates,
        customers: sampleBundle.customers,
        orders: sampleBundle.orders,
        range: MarketingRange.d30,
        now: fixedNow,
      );
      expect(roi.totalSent, 2);
      expect(roi.delivered, 1);
      expect(roi.failed, 1);
      expect(roi.totalRedemptions, 1);
      expect(roi.promoRevenue, 1200);
    });

    test('interpolates template preview and guards CSV formulas', () {
      final msg = renderWaTemplatePreview(
        body: 'Hi {{customer_name}}, {{amount}} with {{discount_code}}',
        customerName: 'Sunita',
        offerText: '15% off',
        promoCode: 'weekend15',
      );
      expect(msg, 'Hi Sunita, 15% off with WEEKEND15');
      expect(escapeMarketingCsv('=1+1'), "'=1+1");
    });
  });

  group('MarketingScreen widget tests', () {
    testWidgets('renders all 4 tabs & WA sub-tabs at 360px light mode', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MarketingScreen(initialBundle: sampleBundle, clockNow: fixedNow),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Weekend Paneer Combo'), findsOneWidget);
      expect(find.text('WEEKEND15'), findsOneWidget);

      await tester.tap(find.text('WhatsApp'));
      await tester.pumpAndSettle();
      expect(find.text('WHATSAPP CREDITS'), findsOneWidget);

      await tester.tap(find.textContaining('Logs'));
      await tester.pumpAndSettle();
      expect(find.text('Variable count mismatch'), findsOneWidget);

      await tester.tap(find.text('Guests'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ghost/no-phone hidden'), findsOneWidget);

      await tester.tap(find.text('ROI'));
      await tester.pumpAndSettle();
      expect(find.text('Delivery Health'), findsOneWidget);
    });

    testWidgets('renders cleanly at 390px dark mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MarketingScreen(initialBundle: sampleBundle, clockNow: fixedNow),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('WhatsApp'));
      await tester.pumpAndSettle();
      expect(find.text('Send Now'), findsOneWidget);
    });
  });
}
