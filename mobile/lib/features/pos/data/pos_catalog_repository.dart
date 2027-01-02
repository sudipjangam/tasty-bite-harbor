import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../models/pos_models.dart';

/// Shared catalog + size-variant loader with offline snapshot support
/// for both QSR POS and QuickServe Counter screens.
class PosCatalogRepository {
  static const String _itemsNamespace = 'menu_items';
  static const String _variantsNamespace = 'menu_item_variants';

  /// Fetches menu items and available size variants for [restaurantId],
  /// caching both snapshots in [OfflineSyncManager] for offline fallback.
  static Future<List<MenuItem>> loadCatalog(String restaurantId) async {
    if (restaurantId.isEmpty) return const [];

    List<Map<String, dynamic>> itemRows = [];
    List<Map<String, dynamic>> variantRows = [];

    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final itemsRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from(_itemsNamespace)
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .order('name'),
            );
            itemRows = List<Map<String, dynamic>>.from(itemsRes);
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot(_itemsNamespace, restaurantId, itemRows),
            );
            ConnectivityService().reportNetworkSuccess();
          } catch (e) {
            debugPrint('[PosCatalogRepository] menu_items query note: $e');
            ConnectivityService().reportNetworkFailure();
          }
        }(),
        () async {
          try {
            final variantsRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from(_variantsNamespace)
                  .select('id, menu_item_id, name, price, sort_order, is_available')
                  .eq('restaurant_id', restaurantId)
                  .eq('is_available', true)
                  .order('sort_order'),
            );
            variantRows = List<Map<String, dynamic>>.from(variantsRes);
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot(_variantsNamespace, restaurantId, variantRows),
            );
          } catch (e) {
            debugPrint('[PosCatalogRepository] menu_item_variants query note: $e');
          }
        }(),
      ]);
    }

    if (itemRows.isEmpty) {
      itemRows =
          await OfflineSyncManager().loadSnapshot(_itemsNamespace, restaurantId);
    }
    if (variantRows.isEmpty) {
      variantRows = await OfflineSyncManager()
          .loadSnapshot(_variantsNamespace, restaurantId);
    }

    return buildMenuItems(itemRows, variantRows);
  }

  /// Combines raw `menu_items` and `menu_item_variants` rows into [MenuItem]s.
  static List<MenuItem> buildMenuItems(
    List<Map<String, dynamic>> itemRows,
    List<Map<String, dynamic>> variantRows,
  ) {
    final variantsByItem = <String, List<MenuItemSizeVariant>>{};
    for (final row in variantRows) {
      final variant = MenuItemSizeVariant.fromJson(row);
      if (!variant.isAvailable || variant.menuItemId.isEmpty) continue;
      variantsByItem.putIfAbsent(variant.menuItemId, () => []).add(variant);
    }
    for (final list in variantsByItem.values) {
      list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    }

    return itemRows.map((row) {
      final id = row['id']?.toString() ?? '';
      final rawPrice = row['price'];
      final parsedPrice = rawPrice is num
          ? rawPrice.toDouble()
          : double.tryParse(rawPrice?.toString() ?? '0') ?? 0.0;

      return MenuItem(
        id: id,
        name: row['name']?.toString() ?? '',
        category: row['category']?.toString() ?? 'General',
        price: parsedPrice,
        description: row['description']?.toString(),
        imageUrl: row['image_url']?.toString(),
        isAvailable: row['is_available'] != false,
        isVeg: row['is_veg'] == true,
        modifiers: _parseModifiers(row['modifiers']),
        variants: variantsByItem[id] ?? const [],
      );
    }).toList();
  }

  static List<MenuItemModifier> _parseModifiers(dynamic rawMods) {
    dynamic decoded = rawMods;
    if (rawMods is String && rawMods.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(rawMods);
      } catch (_) {
        return const [];
      }
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((m) => MenuItemModifier.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }
}
