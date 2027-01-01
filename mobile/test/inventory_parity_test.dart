import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/features/inventory/data/barcode_lookup_service.dart';
import 'package:swadeshi_pos/features/inventory/data/bill_matching_utils.dart';
import 'package:swadeshi_pos/features/inventory/data/inventory_service.dart';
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

    test('InventoryItem.toRemoteJson omits barcode by default and includes when opted in', () {
      final item = sampleItems.first.copyWith(barcode: '8904482800948');
      final defaultJson = item.toRemoteJson();
      expect(defaultJson.containsKey('barcode'), isFalse);
      expect(defaultJson.containsKey('last_restocked'), isFalse);
      expect(defaultJson['name'], 'baking soda');

      final withBarcode = item.toRemoteJson(includeBarcode: true);
      expect(withBarcode['barcode'], '8904482800948');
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
              barcode,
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

    testWidgets('prefills initialBarcode and submits barcode in add mode',
        (tester) async {
      String? submittedBarcode;
      await tester.pumpWidget(
        _wrap(
          InventoryItemFormDialog(
            mode: InventoryFormMode.add,
            initialBarcode: '8904482800948',
            onSubmit: ({
              required name,
              required category,
              required quantity,
              required unit,
              reorderLevel,
              required costPerUnit,
              expiryDate,
              barcode,
              isHomemade = false,
              rawMaterials = const [],
            }) async {
              submittedBarcode = barcode;
            },
          ),
          width: 420,
        ),
      );

      expect(find.text('8904482800948'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'e.g. baking soda'),
        'amul butter',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, '0').first,
        '2',
      );
      await tester.ensureVisible(find.text('Add to Inventory'));
      await tester.tap(find.text('Add to Inventory'));
      await tester.pumpAndSettle();
      expect(submittedBarcode, '8904482800948');
    });
  });

  group('BarcodeLookupService', () {
    test('parses OpenFoodFacts product response cleanly', () {
      final info = BarcodeLookupService.parseOpenFoodFactsResponse(
        '8904482800948',
        {
          'status': 1,
          'product': {
            'product_name': 'Gold Milk',
            'brands': 'Amul, Gujarat Dairy',
            'quantity': '1 L',
            'categories_tags': ['en:dairies', 'en:milks'],
          },
        },
      );
      expect(info, isNotNull);
      expect(info!.name, 'Amul Gold Milk 1 L');
      expect(info.category, 'Dairy');
      expect(info.suggestedUnit, 'pack');
      expect(info.packSize, '1 L');
    });

    test('returns null on status 0 or missing product', () {
      expect(
        BarcodeLookupService.parseOpenFoodFactsResponse('0000', {'status': 0}),
        isNull,
      );
    });

    test('does not classify plant-based-foods-and-beverages ancestor as Beverages', () {
      final info = BarcodeLookupService.parseOpenFoodFactsResponse(
        '8901234567890',
        {
          'status': 1,
          'product': {
            'product_name': 'Basmati Rice',
            'brands': 'India Gate',
            'quantity': '1 kg',
            'categories_tags': [
              'en:plant-based-foods-and-beverages',
              'en:plant-based-foods',
              'en:rices',
            ],
          },
        },
      );
      expect(info, isNotNull);
      expect(info!.category, 'Groceries');
    });

    test('does not classify peanut butter as Dairy', () {
      final info = BarcodeLookupService.parseOpenFoodFactsResponse(
        '8901112223334',
        {
          'status': 1,
          'product': {
            'product_name': 'Crunchy Peanut Butter',
            'brands': 'Pintola',
            'quantity': '500 g',
            'categories_tags': [
              'en:plant-based-foods-and-beverages',
              'en:spreads',
              'en:peanut-butters',
            ],
          },
        },
      );
      expect(info, isNotNull);
      expect(info!.category, isNot('Dairy'));
      expect(info.category, isNot('Beverages'));
    });
  });

  group('InventoryService.mergeBarcodeMaps', () {
    test('pending override wins over DB barcode and skips DB-owned legacy links', () {
      final dbItems = [
        sampleItems.first.copyWith(barcode: 'OLD-CODE'),
        sampleItems.last.copyWith(barcode: 'TAKEN-CODE'),
      ];
      final merged = InventoryService.mergeBarcodeMaps(
        items: dbItems,
        legacyBarcodeMap: const {
          'TAKEN-CODE': 'i1', // conflicts with i2's DB barcode
        },
        pendingOverrides: const {
          'i1': 'NEW-LOCAL-CODE', // replaces OLD-CODE locally
        },
      );
      expect(merged[0].barcode, 'NEW-LOCAL-CODE');
      expect(merged[1].barcode, 'TAKEN-CODE');

      final cleared = InventoryService.mergeBarcodeMaps(
        items: dbItems,
        legacyBarcodeMap: const {'TAKEN-CODE': 'i1'},
        pendingOverrides: const {'i1': ''},
      );
      expect(cleared[0].barcode, isNull);
    });

    test('pending override suppresses stale DB owner claiming the same barcode', () {
      final dbItems = [
        sampleItems.first.copyWith(barcode: 'SHARED-CODE'),
        sampleItems.last,
      ];
      final merged = InventoryService.mergeBarcodeMaps(
        items: dbItems,
        legacyBarcodeMap: const {'SHARED-CODE': 'i1'},
        pendingOverrides: const {'i2': 'SHARED-CODE'},
      );
      expect(merged[0].barcode, isNull);
      expect(merged[1].barcode, 'SHARED-CODE');
    });
  });
}
