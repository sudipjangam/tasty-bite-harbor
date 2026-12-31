import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/settings/data/settings_service.dart';
import 'package:swadeshi_pos/features/settings/presentation/settings_screen.dart';
import 'package:swadeshi_pos/features/settings/presentation/widgets/settings_shared.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('SettingsScreen displays all 10 labeled tabs without clipping on 360px phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const bundle = SettingsBundle(
      profile: {
        'role': 'admin',
        'first_name': 'Sudip',
        'last_name': 'Jangam',
        'email': 'jangamsudip@gmail.com',
        'created_at': '2025-10-18T10:00:00Z',
      },
      restaurant: {
        'name': 'Kiwi',
        'address': 'Wai - Satara Rd, Chilai Nagar, Ozarde, Maharashtra 412803',
        'phone': '8308903224',
        'email': 'jangamsudip@gmail.com',
        'owner_name': 'Sunita',
        'seating_capacity': 80,
        'rating': 4.6,
        'total_reviews': 3675,
        'description': 'Best in quality',
        'created_at': '2025-10-21T10:00:00Z',
      },
      subscription: {
        'current_period_start': '2026-11-13T00:00:00Z',
        'current_period_end': '2027-12-13T00:00:00Z',
        'subscription_plans': {
          'name': 'Restaurant Starter',
          'price': 1,
          'features': ['POS System', 'Order Management', '5 Staff Accounts'],
        },
      },
      paymentSettings: {
        'upi_id': 'test@upi',
        'upi_name': 'Kiwi Cafe',
        'is_active': true,
      },
      restaurantSettings: {
        'timezone': 'Asia/Kolkata',
        'require_manager_pin_for_cancel': true,
        'alert_owner_on_cancel': true,
      },
      managerPinConfigured: true,
      auditLogs: [
        {
          'action': 'update',
          'table_name': 'menu_items',
          'user_email': 'owner@kiwi.in',
          'created_at': '2026-12-30T10:00:00Z',
        },
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const SettingsScreen(initialBundle: bundle),
      ),
    );
    await tester.pump();

    // All 10 tab labels visible simultaneously!
    for (final tab in SettingsTab.values) {
      expect(find.text(tab.label), findsOneWidget);
    }

    // Account full details (no truncation)
    expect(find.text('Account Information'), findsOneWidget);
    expect(find.text('jangamsudip@gmail.com'), findsOneWidget);
    expect(find.text('Sudip'), findsOneWidget);
    expect(find.text('Jangam'), findsOneWidget);

    // Switch through remaining tabs
    await tester.tap(find.text('Restaurant'));
    await tester.pumpAndSettle();
    expect(find.text('Restaurant Information'), findsOneWidget);
    expect(find.text('Auto Daily Report'), findsOneWidget);

    await tester.tap(find.text('Subscription'));
    await tester.pumpAndSettle();
    expect(find.text('Restaurant Starter'), findsOneWidget);
    expect(find.text('5 Staff Accounts'), findsOneWidget);

    await tester.tap(find.text('Payments'));
    await tester.pumpAndSettle();
    expect(find.text('Payment Gateway'), findsOneWidget);
    expect(find.text('How UPI QR Payments Work'), findsOneWidget);

    await tester.tap(find.text('Location'));
    await tester.pumpAndSettle();
    expect(find.text('Location Management'), findsOneWidget);
    expect(find.text('Fixed Location'), findsOneWidget);
    expect(find.text('Mobile / Food Truck'), findsOneWidget);

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance & Theme'), findsOneWidget);
    expect(find.text('Receipt & KOT Printer'), findsOneWidget);

    await tester.tap(find.text('Audit'));
    await tester.pumpAndSettle();
    expect(find.text('Audit Activity Log'), findsOneWidget);

    await tester.tap(find.text('Branding'));
    await tester.pumpAndSettle();
    expect(find.text('Branding & Theme'), findsOneWidget);

    await tester.tap(find.text('QR & NFC'));
    await tester.pumpAndSettle();
    expect(find.text('QR Ordering Settings'), findsOneWidget);

    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();
    expect(find.text('Bill Cancel Theft Prevention'), findsOneWidget);
    expect(find.text('PIN Active'), findsOneWidget);
    expect(find.text('Biometric App Lock'), findsOneWidget);
  });
}
