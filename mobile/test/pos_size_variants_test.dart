import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/theme/app_theme.dart';
import 'package:swadeshi_pos/features/pos/bloc/cart_bloc.dart';
import 'package:swadeshi_pos/features/pos/data/pos_catalog_repository.dart';
import 'package:swadeshi_pos/features/pos/models/pos_models.dart';
import 'package:swadeshi_pos/features/quickserve/presentation/quickserve_counter_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('POS Menu Size Variants', () {
    test('PosCatalogRepository.buildMenuItems attaches sorted available variants', () {
      final items = PosCatalogRepository.buildMenuItems(
        [
          {
            'id': 'item-1',
            'name': 'Veg Schezwan Fried Rice',
            'category': 'Chinese Rice',
            'price': 130,
            'is_veg': true,
            'is_available': true,
          },
          {
            'id': 'item-2',
            'name': 'Samosa',
            'category': 'Appetizers',
            'price': 49,
            'is_veg': true,
            'is_available': true,
          },
        ],
        [
          {
            'id': 'v-full',
            'menu_item_id': 'item-1',
            'name': 'Full',
            'price': 210,
            'sort_order': 2,
            'is_available': true,
          },
          {
            'id': 'v-half',
            'menu_item_id': 'item-1',
            'name': 'Half',
            'price': 130,
            'sort_order': 1,
            'is_available': true,
          },
          {
            'id': 'v-hidden',
            'menu_item_id': 'item-1',
            'name': 'Family',
            'price': 350,
            'sort_order': 3,
            'is_available': false,
          },
        ],
      );

      expect(items.length, 2);
      expect(items[0].hasVariants, isTrue);
      expect(items[0].variants.map((v) => v.name).toList(), ['Half', 'Full']);
      expect(items[0].variants.map((v) => v.price).toList(), [130.0, 210.0]);
      expect(items[1].hasVariants, isFalse);
    });

    test('CartBloc keeps different sizes of same item as separate cart lines', () async {
      const rice = MenuItem(
        id: 'item-1',
        name: 'Veg Schezwan Fried Rice',
        category: 'Chinese Rice',
        price: 130,
        variants: [
          MenuItemSizeVariant(
            id: 'v-half',
            menuItemId: 'item-1',
            name: 'Half',
            price: 130,
            sortOrder: 1,
          ),
          MenuItemSizeVariant(
            id: 'v-full',
            menuItemId: 'item-1',
            name: 'Full',
            price: 210,
            sortOrder: 2,
          ),
        ],
      );

      final halfItem = rice.withSelectedVariant(rice.variants[0]);
      final fullItem = rice.withSelectedVariant(rice.variants[1]);

      expect(rice.matchesCartMenuItemId(halfItem.id), isTrue);
      expect(rice.matchesCartMenuItemId(fullItem.id), isTrue);

      final bloc = CartBloc();
      bloc.add(CartItemAdded(CartItem(
        id: 'c1',
        menuItemId: halfItem.id,
        name: halfItem.name,
        price: halfItem.price,
      )));
      bloc.add(CartItemAdded(CartItem(
        id: 'c2',
        menuItemId: fullItem.id,
        name: fullItem.name,
        price: fullItem.price,
      )));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(bloc.state.items.length, 2);
      expect(bloc.state.items[0].name, 'Veg Schezwan Fried Rice (Half)');
      expect(bloc.state.items[0].price, 130.0);
      expect(bloc.state.items[1].name, 'Veg Schezwan Fried Rice (Full)');
      expect(bloc.state.items[1].price, 210.0);
      await bloc.close();
    });

    testWidgets('QuickServeCounterScreen shows size badge and picker sheet',
        (tester) async {
      tester.view.physicalSize = const Size(960, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const catalog = [
        MenuItem(
          id: 'item-1',
          name: 'Veg Schezwan Fried Rice',
          category: 'Chinese Rice',
          price: 130,
          isVeg: true,
          variants: [
            MenuItemSizeVariant(
              id: 'v-half',
              menuItemId: 'item-1',
              name: 'Half',
              price: 130,
              sortOrder: 1,
            ),
            MenuItemSizeVariant(
              id: 'v-full',
              menuItemId: 'item-1',
              name: 'Full',
              price: 210,
              sortOrder: 2,
            ),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const QuickServeCounterScreen(initialCatalog: catalog),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 Sizes'), findsOneWidget);

      await tester.tap(find.text('Veg Schezwan Fried Rice'));
      await tester.pumpAndSettle();

      expect(find.text('Choose a size'), findsOneWidget);
      expect(find.text('Half'), findsOneWidget);
      expect(find.text('Full'), findsOneWidget);
      expect(find.text('Regular — ₹130'), findsOneWidget);

      await tester.tap(find.text('Full'));
      await tester.pumpAndSettle();

      expect(find.text('Veg Schezwan Fried Rice (Full)'), findsOneWidget);
    });
  });
}
