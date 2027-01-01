import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/customers/models/customer_model.dart';
import 'package:swadeshi_pos/features/customers/presentation/customers_screen.dart';
import 'package:swadeshi_pos/features/customers/presentation/widgets/customer_crm_sheets.dart';

void main() {
  final sample = [
    CustomerModel(
      id: 'c1',
      restaurantId: 'r1',
      name: 'Priya Deshmukh',
      phone: '9822411905',
      email: 'priya@example.in',
      loyaltyPoints: 1240,
      loyaltyTier: 'Gold',
      totalSpent: 18450,
      visitCount: 14,
      lastVisitDate: DateTime.now().subtract(const Duration(days: 1)),
      tags: const ['VIP'],
    ),
    CustomerModel(
      id: 'c2',
      restaurantId: 'r1',
      name: 'Wahid Momin',
      phone: '8625821750',
      loyaltyPoints: 53,
      loyaltyTier: 'Silver',
      totalSpent: 530,
      visitCount: 1,
      lastVisitDate: DateTime.now().subtract(const Duration(days: 20)),
      tags: const ['Regular'],
    ),
    const CustomerModel(
      id: 'c3',
      restaurantId: 'r1',
      name: 'Wahid Duplicate',
      phone: '+91 8625821750',
      loyaltyPoints: 20,
      totalSpent: 400,
      visitCount: 2,
    ),
  ];

  group('Customer CRM models', () {
    test('filterAndSortCustomers sorts by spend and filters by tier', () {
      final bySpend = filterAndSortCustomers(
        customers: sample,
        query: '',
        sortBy: CustomerSortOption.spend,
      );
      expect(bySpend.first.name, 'Priya Deshmukh');

      final goldOnly = filterAndSortCustomers(
        customers: sample,
        query: '',
        sortBy: CustomerSortOption.name,
        tierFilter: 'Gold',
      );
      expect(goldOnly.length, 1);
      expect(goldOnly.first.id, 'c1');
    });

    test('findDuplicatePhoneGroups matches normalized 10-digit phones', () {
      final groups = findDuplicatePhoneGroups(sample);
      expect(groups.length, 1);
      expect(groups.first.length, 2);
    });

    test('hasTierSpendConflict flags descending spend thresholds', () {
      expect(
        hasTierSpendConflict([
          const LoyaltyTierModel(id: '1', restaurantId: 'r1', name: 'Silver', minSpent: 2500, displayOrder: 1),
          const LoyaltyTierModel(id: '2', restaurantId: 'r1', name: 'Diamond', minSpent: 500, displayOrder: 2),
        ]),
        isTrue,
      );
    });

    test('computeSmartSegments groups high value and loyal customers', () {
      final segs = computeSmartSegments(sample);
      final loyal = segs.firstWhere((s) => s.name == 'Loyal Customers');
      final high = segs.firstWhere((s) => s.name == 'High Value');
      expect(loyal.customers.length, 1);
      expect(high.customers.length, 1);
    });

    test('escapeCsvCell doubles embedded quotes and formatTierNumber keeps decimals', () {
      expect(escapeCsvCell('Jane "JJ" Doe'), '"Jane ""JJ"" Doe"');
      expect(escapeCsvCell('9822411905'), '"9822411905"');
      expect(formatTierNumber(2500.0), '2500');
      expect(formatTierNumber(2500.5), '2500.5');
    });

    test('filterAndSortCustomers supports literal All tag via sentinel', () {
      const taggedAll = CustomerModel(
        id: 'c4',
        restaurantId: 'r1',
        name: 'Tagged All',
        tags: ['All'],
      );
      final allList = [...sample, taggedAll];
      expect(
        filterAndSortCustomers(
          customers: allList,
          query: '',
          sortBy: CustomerSortOption.name,
        ).length,
        4,
      );
      final onlyAllTag = filterAndSortCustomers(
        customers: allList,
        query: '',
        sortBy: CustomerSortOption.name,
        tagFilter: 'All',
      );
      expect(onlyAllTag.length, 1);
      expect(onlyAllTag.first.id, 'c4');
    });
  });

  group('CustomersScreen mobile 390x844', () {
    testWidgets('renders compact top bar, 5 tools, sort/filter, and drills into profile & tiers',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: CustomersScreen(
            initialCustomers: sample,
            initialLoyaltyProgram: const LoyaltyProgramModel(
              restaurantId: 'r1',
              spendThreshold: 100,
              pointsPerAmount: 1,
              amountPerPoint: 1,
              maxRedemptionPercentage: 50,
            ),
            initialTiers: const [
              LoyaltyTierModel(
                id: 't1',
                restaurantId: 'r1',
                name: 'Silver',
                minSpent: 2500,
                minVisits: 1,
                pointsMultiplier: 1.2,
                color: 'bg-slate-500',
                displayOrder: 1,
              ),
              LoyaltyTierModel(
                id: 't2',
                restaurantId: 'r1',
                name: 'Diamond',
                minSpent: 500,
                minVisits: 4,
                pointsMultiplier: 2,
                color: 'bg-violet-600',
                displayOrder: 2,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Invariant kept for phase2_modules_test.dart
      expect(find.text('Customers & CRM'), findsOneWidget);
      expect(find.text('Priya Deshmukh'), findsOneWidget);
      expect(find.text('1 order'), findsOneWidget);
      expect(find.text('QR'), findsOneWidget);
      expect(find.text('Segments'), findsOneWidget);
      expect(find.text('Loyalty'), findsOneWidget);
      expect(find.text('Tiers (2)'), findsOneWidget);

      // Open Loyalty Settings sheet — live example visible
      await tester.tap(find.text('Loyalty'));
      await tester.pumpAndSettle();
      expect(find.text('Loyalty Program Settings'), findsOneWidget);
      expect(find.text('Example: ₹850 bill → earns 8 pts'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Open Tiers sheet — conflict warning visible + "1 visit" grammar
      await tester.tap(find.text('Tiers (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Manage Loyalty Tiers (2)'), findsOneWidget);
      expect(find.textContaining('Check order'), findsOneWidget);
      expect(find.textContaining('1 visit'), findsOneWidget);
    });
  });
}
