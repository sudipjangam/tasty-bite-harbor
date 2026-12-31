import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/menu/data/menu_management_service.dart';
import 'package:swadeshi_pos/features/menu/models/menu_item_model.dart';
import 'package:swadeshi_pos/features/menu/presentation/menu_management_screen.dart';
import 'package:swadeshi_pos/features/menu/presentation/widgets/add_edit_menu_item_sheet.dart';
import 'package:swadeshi_pos/features/menu/presentation/widgets/ai_menu_import_dialog.dart';
import 'package:swadeshi_pos/features/menu/presentation/widgets/menu_helpers.dart';

Widget _wrap(Widget child, {double width = 390, double height = 844}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: SizedBox(width: width, height: height, child: child),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('MenuItem model & pure helpers', () {
    test('roundtrips dietary_tags, translations, nullable is_veg, variants', () {
      final item = MenuItem.fromMap({
        'id': 'm1',
        'restaurant_id': 'r1',
        'name': 'Jain Cheese Corn Pizza',
        'price': 140,
        'category': 'Jain Pizza',
        'description': 'Fresh cheese & corn',
        'is_available': true,
        'is_veg': null, // Other diet type
        'is_special': true,
        'dietary_tags': ['jain', 'bestseller'],
        'translations': {
          'hi': {'name': 'जैन चीज़ कॉर्न पिज़्ज़ा'},
          'mr': {'name': 'जैन चीज कॉर्न पिझ्झा'},
        },
        'pricing_type': 'weight',
        'pricing_unit': 'kg',
        'base_unit_quantity': 0.5,
        'variants': [
          {'id': 'v1', 'name': 'Half', 'price': 140, 'sort_order': 0},
          {'id': 'v2', 'name': 'Full', 'price': 240, 'sort_order': 1},
        ],
      });

      expect(item.isVeg, isNull);
      expect(item.isSpecial, isTrue);
      expect(item.dietaryTags, ['jain', 'bestseller']);
      expect(item.translationField('hi', 'name'), 'जैन चीज़ कॉर्न पिज़्ज़ा');
      expect(item.translationField('mr', 'name'), 'जैन चीज कॉर्न पिझ्झा');
      expect(item.variants.length, 2);
      final remote = item.toRemoteJson();
      expect(remote['is_veg'], isNull);
      expect(remote['pricing_type'], 'weight');
      expect(remote['pricing_unit'], 'kg');
      expect(remote['base_unit_quantity'], 0.5);
    });

    test('detectDuplicateGroups & countDuplicateCopies', () {
      const items = [
        MenuItem(
            id: '1', restaurantId: 'r1', name: 'Paneer Tikka', price: 199, category: 'Starters'),
        MenuItem(
            id: '2', restaurantId: 'r1', name: ' paneer tikka ', price: 199, category: 'Starters'),
        MenuItem(
            id: '3', restaurantId: 'r1', name: 'Samosa', price: 49, category: 'Snacks'),
      ];
      final groups = detectDuplicateGroups(items);
      expect(groups.length, 1);
      expect(countDuplicateCopies(groups), 1);
    });

    test('filterMenuItems handles diet, special, category, and search', () {
      const items = [
        MenuItem(
            id: '1',
            restaurantId: 'r1',
            name: 'Paneer Pizza',
            price: 160,
            category: 'Pizza',
            isVeg: true,
            isSpecial: true),
        MenuItem(
            id: '2',
            restaurantId: 'r1',
            name: 'Chicken Wings',
            price: 220,
            category: 'Starters',
            isVeg: false),
      ];
      expect(
        filterMenuItems(items: items, activeCategory: 'veg', searchQuery: '')
            .length,
        1,
      );
      expect(
        filterMenuItems(
                items: items, activeCategory: 'non-veg', searchQuery: '')
            .length,
        1,
      );
      expect(
        filterMenuItems(
                items: items, activeCategory: 'special', searchQuery: '')
            .length,
        1,
      );
      expect(
        filterMenuItems(items: items, activeCategory: 'all', searchQuery: 'wings')
            .first
            .id,
        '2',
      );
    });

    test('getCategoryEmoji maps common categories', () {
      expect(getCategoryEmoji('Jain Pizza'), '🍕');
      expect(getCategoryEmoji('Cold Beverages'), '🥤');
      expect(getCategoryEmoji('Desserts'), '🍨');
    });
  });

  group('MenuManagementScreen parity', () {
    testWidgets('renders header, duplicate banner, list & grid toggle cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const items = [
        MenuItem(
          id: '1',
          restaurantId: 'r1',
          name: 'Jain Cheese Corn Pizza',
          price: 140,
          category: 'Jain Pizza',
          isVeg: true,
          isSpecial: true,
        ),
        MenuItem(
          id: '2',
          restaurantId: 'r1',
          name: 'Jain Cheese Corn Pizza',
          price: 140,
          category: 'Jain Pizza',
          isVeg: true,
        ),
      ];

      await tester.pumpWidget(
        _wrap(
          const MenuManagementScreen(
            restaurantId: 'r1',
            restaurantName: 'KIWI',
            initialItems: items,
            initialCategories: ['Jain Pizza'],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('KIWI'), findsOneWidget);
      expect(find.text('Menu Management ✨'), findsOneWidget);
      expect(find.text('1 duplicate item(s) found'), findsOneWidget);
      expect(find.text('Showing 2 items'), findsOneWidget);
      expect(find.text('AI'), findsOneWidget);

      // Switch to grid view
      await tester.tap(find.byIcon(LucideIcons.layoutGrid));
      await tester.pump();
      expect(find.text('Stock'), findsWidgets);
    });
  });

  group('AddEditMenuItemSheet parity', () {
    testWidgets('shows diet tabs, tags, translations accordion, pricing & variants',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AddEditMenuItemSheet(
              restaurantId: 'r1',
              categories: const ['Jain Pizza', 'Pizza'],
              onSaved: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Add New Item'), findsOneWidget);
      expect(find.text('Veg'), findsOneWidget);
      expect(find.text('Non-Veg'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('🪷 Jain'), findsOneWidget);
      expect(find.text('Add Size Variant'), findsOneWidget);
      expect(find.text('Upload Dish Image'), findsOneWidget);

      // Expand translations accordion
      await tester.ensureVisible(
          find.text('HINDI & MARATHI TRANSLATIONS (OPTIONAL)'));
      await tester.tap(find.text('HINDI & MARATHI TRANSLATIONS (OPTIONAL)'));
      await tester.pump();
      expect(find.text('Hindi Name (हिंदी)'), findsOneWidget);
      expect(find.text('Marathi Name (मराठी)'), findsOneWidget);
    });
  });

  group('AiMenuImportDialog parity', () {
    testWidgets('switches between Paste Menu List and Upload / Camera tabs',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiMenuImportDialog(
              restaurantId: 'r1',
              existingCategories: const ['Pizza'],
              existingNamesLower: const {},
              onImported: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('AI Menu Import & Parser'), findsOneWidget);
      expect(find.text('Paste Menu List'), findsOneWidget);
      expect(find.text('Upload / Camera'), findsOneWidget);
      expect(find.text('Parse Menu'), findsOneWidget);

      await tester.tap(find.text('Upload / Camera'));
      await tester.pump();
      expect(find.text('Gallery'), findsOneWidget);
      expect(find.text('Camera'), findsOneWidget);
    });
  });
}
