import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../models/menu_item_model.dart';

/// Pure helper: detect duplicate groups by lowercased trimmed item name.
List<List<MenuItem>> detectDuplicateGroups(List<MenuItem> items) {
  final groups = <String, List<MenuItem>>{};
  for (final item in items) {
    final key = item.name.trim().toLowerCase();
    if (key.isEmpty) continue;
    groups.putIfAbsent(key, () => []).add(item);
  }
  return groups.values.where((g) => g.length > 1).toList();
}

/// Pure helper: total extra duplicate copies (total - unique).
int countDuplicateCopies(List<List<MenuItem>> groups) =>
    groups.fold<int>(0, (sum, g) => sum + (g.length - 1));

/// Pure helper: filter menu items by category/diet pill & search query.
List<MenuItem> filterMenuItems({
  required List<MenuItem> items,
  required String activeCategory,
  required String searchQuery,
}) {
  final q = searchQuery.trim().toLowerCase();
  return items.where((item) {
    if (q.isNotEmpty) {
      final matchesName = item.name.toLowerCase().contains(q);
      final matchesCat = item.category.toLowerCase().contains(q);
      final matchesDesc = (item.description ?? '').toLowerCase().contains(q);
      if (!matchesName && !matchesCat && !matchesDesc) return false;
    }
    switch (activeCategory) {
      case 'all':
        return true;
      case 'veg':
        return item.isVeg == true;
      case 'non-veg':
        return item.isVeg == false;
      case 'special':
        return item.isSpecial;
      default:
        return item.category == activeCategory;
    }
  }).toList();
}

/// Pure helper: group items by category preserving insertion/sorted order.
Map<String, List<MenuItem>> groupMenuItemsByCategory(List<MenuItem> items) {
  final grouped = <String, List<MenuItem>>{};
  for (final item in items) {
    final cat = item.category.trim().isEmpty ? 'Other' : item.category.trim();
    grouped.putIfAbsent(cat, () => []).add(item);
  }
  return grouped;
}

/// Supabase data layer for Menu Management (1:1 with web `src/components/Menu/`).
class MenuManagementService {
  static const _uuid = Uuid();

  Future<List<MenuItem>> fetchMenuItems(String restaurantId) async {
    if (restaurantId.isEmpty) return [];
    List<Map<String, dynamic>> rows = [];
    final variantsByItem = <String, List<MenuItemVariant>>{};

    if (ConnectivityService().isOnline.value) {
      var itemsOk = false;
      var varsOk = false;
      Object? firstErr;
      await Future.wait<void>([
        () async {
          try {
            final itemRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('menu_items')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .order('created_at', ascending: false),
            );
            rows = List<Map<String, dynamic>>.from(itemRes);
            itemsOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('menu_items', restaurantId, rows)
                  .catchError((Object e) {
                debugPrint('[MenuManagementService] snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[MenuManagementService] fetchMenuItems error: $e');
          }
        }(),
        () async {
          try {
            final varRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('menu_item_variants')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .order('sort_order'),
            );
            for (final raw in List<Map<String, dynamic>>.from(varRes)) {
              final mid = raw['menu_item_id']?.toString() ?? '';
              if (mid.isNotEmpty) {
                variantsByItem
                    .putIfAbsent(mid, () => [])
                    .add(MenuItemVariant.fromMap(raw));
              }
            }
            varsOk = true;
          } catch (e) {
            firstErr ??= e;
            debugPrint('[MenuManagementService] variants fetch skipped: $e');
          }
        }(),
      ]);
      if (itemsOk || varsOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot('menu_items', restaurantId);
    }

    return rows.map((r) {
      final item = MenuItem.fromMap(r);
      final vars = variantsByItem[item.id];
      return vars != null ? item.copyWith(variants: vars) : item;
    }).toList();
  }

  Future<List<CategoryMetaModel>> fetchCategories(String restaurantId) async {
    if (restaurantId.isEmpty) return [];
    try {
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('categories')
            .select('id, name, menu_type, active_start_time, active_end_time')
            .eq('restaurant_id', restaurantId)
            .order('name'),
      );
      return List<Map<String, dynamic>>.from(res)
          .map(CategoryMetaModel.fromMap)
          .where((c) => c.name.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('[MenuManagementService] fetchCategories note: $e');
      return [];
    }
  }

  Future<void> upsertCategoryMeta({
    required String restaurantId,
    required String categoryName,
    String menuType = 'all_day',
    String? activeStartTime,
    String? activeEndTime,
  }) async {
    final trimmed = categoryName.trim();
    if (restaurantId.isEmpty || trimmed.isEmpty) return;

    final existing = await SupabaseConfig.client
        .from('categories')
        .select('id')
        .eq('restaurant_id', restaurantId)
        .ilike('name', trimmed)
        .limit(1);

    final payload = <String, dynamic>{
      'name': trimmed,
      'menu_type': menuType,
      'active_start_time':
          (activeStartTime ?? '').trim().isEmpty ? null : activeStartTime!.trim(),
      'active_end_time':
          (activeEndTime ?? '').trim().isEmpty ? null : activeEndTime!.trim(),
    };

    if (existing.isNotEmpty) {
      await SupabaseConfig.client
          .from('categories')
          .update(payload)
          .eq('id', existing.first['id']);
    } else {
      await SupabaseConfig.client.from('categories').insert({
        ...payload,
        'restaurant_id': restaurantId,
      });
    }
  }

  Future<MenuItem> saveMenuItem({
    required String restaurantId,
    required MenuItem item,
    required bool isEditing,
    List<String> deletedVariantIds = const [],
  }) async {
    final payload = item.toRemoteJson();
    String savedId = item.id;
    Map<String, dynamic> savedRow;

    if (isEditing && item.id.isNotEmpty) {
      final updated = await SupabaseConfig.client
          .from('menu_items')
          .update(payload)
          .eq('id', item.id)
          .select()
          .maybeSingle();
      if (updated == null) {
        throw Exception('Failed to update menu item. Check permissions.');
      }
      savedRow = Map<String, dynamic>.from(updated);
    } else {
      final inserted = await SupabaseConfig.client
          .from('menu_items')
          .insert({
            ...payload,
            'restaurant_id': restaurantId,
          })
          .select()
          .single();
      savedRow = Map<String, dynamic>.from(inserted);
      savedId = savedRow['id']?.toString() ?? '';
    }

    // Sync variants
    if (savedId.isNotEmpty) {
      if (deletedVariantIds.isNotEmpty) {
        await SupabaseConfig.client
            .from('menu_item_variants')
            .delete()
            .inFilter('id', deletedVariantIds);
      }
      final validVars = item.variants
          .where((v) => v.name.trim().isNotEmpty && v.price > 0)
          .toList();
      final savedVars = <MenuItemVariant>[];
      for (int i = 0; i < validVars.length; i++) {
        final v = validVars[i];
        final vPayload = {
          'menu_item_id': savedId,
          'restaurant_id': restaurantId,
          'name': v.name.trim(),
          'price': v.price,
          'sort_order': i,
          'is_available': v.isAvailable,
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (v.isExisting && v.id.isNotEmpty) {
          await SupabaseConfig.client
              .from('menu_item_variants')
              .update(vPayload)
              .eq('id', v.id);
          savedVars.add(v.copyWith(sortOrder: i, isExisting: true));
        } else {
          final insertedVar = await SupabaseConfig.client
              .from('menu_item_variants')
              .insert(vPayload)
              .select()
              .single();
          savedVars.add(MenuItemVariant.fromMap(
            Map<String, dynamic>.from(insertedVar),
          ));
        }
      }
      return MenuItem.fromMap(savedRow).copyWith(variants: savedVars);
    }

    return MenuItem.fromMap(savedRow);
  }

  Future<void> toggleAvailability({
    required String itemId,
    required bool newStatus,
  }) async {
    await SupabaseConfig.client.from('menu_items').update({
      'is_available': newStatus,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', itemId);
  }

  Future<void> deleteMenuItem(String itemId) async {
    try {
      await SupabaseConfig.client
          .from('menu_item_variants')
          .delete()
          .eq('menu_item_id', itemId);
    } catch (_) {}
    await SupabaseConfig.client.from('menu_items').delete().eq('id', itemId);
  }

  Future<int> cleanupDuplicates(List<List<MenuItem>> duplicateGroups) async {
    final toDelete = <String>[];
    for (final group in duplicateGroups) {
      final sorted = [...group]..sort((a, b) {
          final ta = a.createdAt?.millisecondsSinceEpoch ?? 0;
          final tb = b.createdAt?.millisecondsSinceEpoch ?? 0;
          return ta.compareTo(tb);
        });
      for (int i = 1; i < sorted.length; i++) {
        toDelete.add(sorted[i].id);
      }
    }
    if (toDelete.isEmpty) return 0;
    await SupabaseConfig.client
        .from('menu_items')
        .delete()
        .inFilter('id', toDelete);
    return toDelete.length;
  }

  /// Upload dish photo to Supabase Storage `images` bucket; falls back to base64 data URI.
  Future<String> uploadDishImage({
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (bytes.length > 5 * 1024 * 1024) {
      throw Exception('File size must be less than 5MB');
    }
    final dot = fileName.lastIndexOf('.');
    final ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : 'jpg';
    final mime = switch (ext) {
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final objectName = '${_uuid.v4()}.$ext';
    try {
      await SupabaseConfig.client.storage.from('images').uploadBinary(
            objectName,
            bytes,
            fileOptions: FileOptions(
              cacheControl: '3600',
              upsert: true,
              contentType: mime,
            ),
          );
      return SupabaseConfig.client.storage
          .from('images')
          .getPublicUrl(objectName);
    } catch (e) {
      debugPrint('[MenuManagementService] storage fallback to data URI: $e');
      return 'data:$mime;base64,${base64Encode(bytes)}';
    }
  }

  /// Call `parse-menu` edge function (Gemini AI).
  Future<List<ParsedMenuItemDraft>> parseMenuWithAi({
    String? text,
    List<String>? base64Images,
    required List<String> existingCategories,
  }) async {
    final res = await SupabaseConfig.client.functions.invoke(
      'parse-menu',
      body: {
        'text': text,
        'images': base64Images,
      },
    );
    final data = res.data;
    if (data is! Map || data['items'] is! List) {
      throw Exception('Invalid response format from parsing service.');
    }

    final seen = <String>{};
    final out = <ParsedMenuItemDraft>[];
    for (final raw in data['items'] as List) {
      if (raw is! Map) continue;
      final draft = ParsedMenuItemDraft.fromMap(Map<String, dynamic>.from(raw));
      final key = draft.name.toLowerCase();
      if (key.isEmpty || seen.contains(key)) continue;
      seen.add(key);

      final matched = existingCategories.cast<String?>().firstWhere(
            (c) => c!.trim().toLowerCase() == draft.category.toLowerCase(),
            orElse: () => null,
          );
      if (matched != null) draft.category = matched;
      out.add(draft);
    }
    return out;
  }

  /// Bulk import AI-parsed items & create missing categories.
  Future<({int imported, int skipped})> importParsedItems({
    required String restaurantId,
    required List<ParsedMenuItemDraft> drafts,
    required Set<String> existingNamesLower,
  }) async {
    final selected = drafts.where((d) => d.selected && d.name.trim().isNotEmpty).toList();
    if (selected.isEmpty) return (imported: 0, skipped: 0);

    // Ensure categories exist (1 lookup + 1 batch insert, case-insensitive dedup).
    final catByLower = <String, String>{};
    for (final d in selected) {
      final c = d.category.trim();
      if (c.isNotEmpty) catByLower.putIfAbsent(c.toLowerCase(), () => c);
    }
    if (catByLower.isNotEmpty) {
      try {
        final existingCats = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('categories')
              .select('name')
              .eq('restaurant_id', restaurantId),
        );
        final existingLower = List<Map<String, dynamic>>.from(existingCats)
            .map((r) => (r['name'] ?? '').toString().trim().toLowerCase())
            .toSet();
        final missingRows = catByLower.entries
            .where((e) => !existingLower.contains(e.key))
            .map((e) => {'name': e.value, 'restaurant_id': restaurantId})
            .toList();
        if (missingRows.isNotEmpty) {
          await SupabaseConfig.client.from('categories').insert(missingRows);
        }
      } catch (e) {
        debugPrint('[MenuManagementService] category batch insert note: $e');
      }
    }

    int imported = 0;
    int skipped = 0;
    final seenInBatch = <String>{...existingNamesLower};
    final toInsert = <({ParsedMenuItemDraft draft, Map<String, dynamic> row})>[];
    final nowIso = DateTime.now().toIso8601String();

    for (final d in selected) {
      final key = d.name.trim().toLowerCase();
      if (seenInBatch.contains(key)) {
        skipped++;
        continue;
      }
      seenInBatch.add(key);
      toInsert.add((
        draft: d,
        row: {
          'restaurant_id': restaurantId,
          'name': d.name.trim(),
          'description': d.description.trim(),
          'price': d.price,
          'category':
              d.category.trim().isEmpty ? 'Main Course' : d.category.trim(),
          'is_veg': d.isVeg,
          'is_special': d.isSpecial,
          'is_available': true,
          'pricing_type': 'fixed',
          'updated_at': nowIso,
        },
      ));
    }

    // Batch insert menu items & their variants (bounded chunks of 50).
    const chunkSize = 50;
    for (var start = 0; start < toInsert.length; start += chunkSize) {
      final end = start + chunkSize > toInsert.length
          ? toInsert.length
          : start + chunkSize;
      final slice = toInsert.sublist(start, end);
      final insertedRows = List<Map<String, dynamic>>.from(
        await SupabaseConfig.client
            .from('menu_items')
            .insert(slice.map((e) => e.row).toList())
            .select('id, name'),
      );
      final idByName = <String, String>{};
      for (final row in insertedRows) {
        final n = (row['name'] ?? '').toString().trim().toLowerCase();
        final id = row['id']?.toString() ?? '';
        if (n.isNotEmpty && id.isNotEmpty) idByName[n] = id;
      }
      final variantRows = <Map<String, dynamic>>[];
      for (final entry in slice) {
        final d = entry.draft;
        if (d.variants.isEmpty) continue;
        final newId = idByName[d.name.trim().toLowerCase()] ?? '';
        if (newId.isEmpty) continue;
        for (int i = 0; i < d.variants.length; i++) {
          variantRows.add({
            'menu_item_id': newId,
            'restaurant_id': restaurantId,
            'name': d.variants[i].name,
            'price': d.variants[i].price,
            'sort_order': i,
            'is_available': true,
            'updated_at': nowIso,
          });
        }
      }
      if (variantRows.isNotEmpty) {
        try {
          await SupabaseConfig.client
              .from('menu_item_variants')
              .insert(variantRows);
        } catch (e) {
          // Only retry per-item when Postgres explicitly rejected the batch (22xxx/23xxx/PGRST102),
          // never on ambiguous HTTP 5xx/gateway or network errors where the batch may have committed.
          final code = e is PostgrestException ? (e.code ?? '').toUpperCase() : '';
          final isRejectedByDb = code.startsWith('22') ||
              code.startsWith('23') ||
              code == 'PGRST102';
          if (isRejectedByDb) {
            debugPrint('[MenuManagementService] variant batch constraint error, falling back per item: $e');
            final byItem = <String, List<Map<String, dynamic>>>{};
            for (final vr in variantRows) {
              final mid = vr['menu_item_id']?.toString() ?? '';
              if (mid.isNotEmpty) byItem.putIfAbsent(mid, () => []).add(vr);
            }
            for (final itemVariants in byItem.values) {
              try {
                await SupabaseConfig.client
                    .from('menu_item_variants')
                    .insert(itemVariants);
              } catch (itemErr) {
                debugPrint('[MenuManagementService] variant item import note: $itemErr');
              }
            }
          } else {
            debugPrint('[MenuManagementService] variant batch ambiguous/network error (skipping retry to avoid dupes): $e');
          }
        }
      }
      imported += insertedRows.length;
    }

    return (imported: imported, skipped: skipped);
  }
}
