import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/features/inventory/data/bill_matching_utils.dart';
import 'package:swadeshi_pos/features/inventory/models/inventory_item_model.dart';
import 'package:swadeshi_pos/features/inventory/presentation/widgets/inventory_alerts_tab.dart';
import 'package:swadeshi_pos/features/inventory/presentation/widgets/inventory_item_form_dialog.dart';
import 'package:swadeshi_pos/features/inventory/presentation/widgets/inventory_stocktake_tab.dart';

Widget _wrap(Widget child, {double width = 390}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(width: width, child: child),
      ),
    ),
  );
}

void main() {
  final sampleItems = [
    const InventoryItem(
      id: 'i1',
      name: 'baking soda',
      category: 'Other',
      quantity: 0.96,
      unit: 'kg',
      reorderLevel: 1.0,
      costPerUnit: 200,
      restaurantId: 'r1',
    ),
    const InventoryItem(
      id: 'i2',
      name: 'cow ghee',
      category: 'Dairy',
      quantity: 4.960000000000001,
      unit: 'kg',
      reorderLevel: 2.0,
      costPerUnit: 650,
      restaurantId: 'r1',
    ),
  ];

  group('BillMatchingUtils', () {
    test('formatQty strips IEEE-754 float noise', () {
      expect(BillMatchingUtils.formatQty(4.960000000000001), '4.96');
      expect(BillMatchingUtils.formatQty(4.0), '4');
      expect(BillMatchingUtils.formatQty(2.50), '2.5');
    });

    test('normalizeForMatching strips brand and size tokens', () {
      expect(
        BillMatchingUtils.normalizeForMatching('Aashirvaad Cow Ghee 500 ml'),
        'cow ghee',
      );
    });

    test('findBestInventoryMatch matches branded invoice item', () {
      final match = BillMatchingUtils.findBestInventoryMatch(
        'Amul Cow Ghee 1 kg',
        sampleItems,
      );
      expect(match, isNotNull);
      expect(match!.item.id, 'i2');
      expect(match.confidence, 100);
    });

    test('normalizeExtractedItem extracts package size from pcs name', () {
      final raw = ExtractedBillItem(
        itemName: 'Amul Butter 500g',
        quantity: 3,
        unit: 'pcs',
        rate: 280,
        amount: 840,
      );
      final norm = BillMatchingUtils.normalizeExtractedItem(raw);
      expect(norm.packageSize, 500);
      expect(norm.packageUnit, 'g');
      expect(norm.actualQuantity, 1500);
      expect(norm.actualUnit, 'g');
    });

    test('buildInventoryCsv includes headers and low stock status', () {
      final csv = BillMatchingUtils.buildInventoryCsv(sampleItems);
      expect(csv, contains('Name,Category,Quantity,Unit'));
      expect(csv, contains('baking soda,Other,0.96,kg,1,200.00,192.00,Low Stock'));
      expect(csv, contains('cow ghee,Dairy,4.96,kg,2,650.00,3224.00,In Stock'));
    });

    test('InventoryItem.toRemoteJson omits barcode & last_restocked', () {
      final json = sampleItems.first.copyWith(barcode: '12345').toRemoteJson();
      expect(json.containsKey('barcode'), isFalse);
      expect(json.containsKey('last_restocked'), isFalse);
      expect(json['name'], 'baking soda');
    });
  });

  group('InventoryAlertsTab', () {
    testWidgets('shows All Clear card when no alerts exist', (tester) async {
      await tester.pumpWidget(
        _wrap(
          InventoryAlertsTab(
            alerts: const [],
            onDismissOne: (_) async {},
            onDismissAll: () async {},
          ),
        ),
      );

      expect(find.text('All Clear!'), findsOneWidget);
      expect(
        find.text(
          'No inventory alerts at this time. All items are properly stocked.',
        ),
        findsOneWidget,
      );
    });
  });

  group('InventoryStocktakeTab', () {
    testWidgets('renders clean float qty and updates variance count',
        (tester) async {
      Map<String, double>? submitted;
      await tester.pumpWidget(
        _wrap(
          InventoryStocktakeTab(
            items: sampleItems,
            onProcessAdjustments: (actuals) async {
              submitted = actuals;
            },
          ),
          width: 420,
        ),
      );

      expect(find.text('Physical Stocktake Audit'), findsOneWidget);
      expect(find.text('4.96 kg'), findsOneWidget);
      expect(find.text('4.960000000000001 kg'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('st_i1')), '2');
      await tester.pump();
      expect(find.text('Process Adjustments (1)'), findsOneWidget);
      expect(find.text('Surplus'), findsOneWidget);

      await tester.tap(find.text('Process Adjustments (1)'));
      await tester.pumpAndSettle();
      expect(submitted?['i1'], 2.0);
    });
  });

  group('InventoryItemFormDialog', () {
    testWidgets('renders Add Stock batch header and submits', (tester) async {
      double? submittedQty;
      await tester.pumpWidget(
        _wrap(
          InventoryItemFormDialog(
            mode: InventoryFormMode.addStock,
            existingItem: sampleItems.first,
            onSubmit: ({
              required name,
              required category,
              required quantity,
              required unit,
              reorderLevel,
              required costPerUnit,
              expiryDate,
              isHomemade = false,
              rawMaterials = const [],
            }) async {
              submittedQty = quantity;
            },
          ),
          width: 420,
        ),
      );

      expect(find.text('Add Stock to baking soda'), findsOneWidget);
      expect(find.text('Add a new lot/batch for this item'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, '0').first,
        '5',
      );
      await tester.ensureVisible(find.text('Add Stock'));
      await tester.tap(find.text('Add Stock'));
      await tester.pumpAndSettle();
      expect(submittedQty, 5.0);
    });
  });
}
