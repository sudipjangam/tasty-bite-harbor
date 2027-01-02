import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../models/inventory_item_model.dart';
import 'bill_matching_utils.dart';

class InventoryService {
  static String _barcodePrefKey(String rid) => 'inventory_barcode_map_$rid';
  static String _pendingBarcodePrefKey(String rid) =>
      'inventory_barcode_pending_$rid';

  static String _shortLotCode(String prefix) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random();
    final code =
        List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
    return '$prefix-$code';
  }

  // ===== Barcode Helpers (Postgres `inventory_items.barcode` + local fallback) =====

  static bool isMissingBarcodeColumnError(Object error) {
    if (error is PostgrestException) {
      final code = (error.code ?? '').toUpperCase();
      final text =
          '${error.message} ${error.details ?? ''} ${error.hint ?? ''}'
              .toLowerCase();
      if (code == '42703' || code == 'PGRST204') {
        return text.contains('barcode') || text.contains('schema cache');
      }
      return text.contains('barcode') &&
          (text.contains('does not exist') ||
              text.contains('could not find') ||
              text.contains('schema cache') ||
              text.contains('unknown column'));
    }
    final text = error.toString().toLowerCase();
    return text.contains('barcode') &&
        (text.contains('42703') ||
            text.contains('pgrst204') ||
            text.contains('does not exist') ||
            text.contains('could not find') ||
            text.contains('schema cache'));
  }

  static bool isDuplicateBarcodeError(Object error) {
    if (error is PostgrestException) {
      final code = (error.code ?? '').toUpperCase();
      final text = '${error.message} ${error.details ?? ''}'.toLowerCase();
      return code == '23505' &&
          (text.contains('barcode') ||
              text.contains('idx_inventory_items_restaurant_barcode'));
    }
    final text = error.toString().toLowerCase();
    return text.contains('23505') && text.contains('barcode');
  }

  static Future<Map<String, String>> loadBarcodeMap(String restaurantId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_barcodePrefKey(restaurantId));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  static Future<Map<String, String>> loadPendingBarcodeOverrides(
    String restaurantId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingBarcodePrefKey(restaurantId));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  static Future<void> _setPendingBarcodeOverride({
    required String restaurantId,
    required String itemId,
    required bool pending,
    String? barcode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final map = await loadPendingBarcodeOverrides(restaurantId);
    if (pending) {
      final clean = (barcode ?? '').trim();
      if (clean.isNotEmpty) {
        // Enforce single effective owner: suppress any previous local owner of this code
        // with an explicit empty-string clear override so stale DB values cannot reclaim it.
        final prevOwners = map.entries
            .where((e) => e.key != itemId && e.value.trim() == clean)
            .map((e) => e.key)
            .toList();
        for (final owner in prevOwners) {
          map[owner] = '';
        }
      }
      map[itemId] = clean;
    } else {
      map.remove(itemId);
    }
    await prefs.setString(
      _pendingBarcodePrefKey(restaurantId),
      jsonEncode(map),
    );
  }

  /// Pure helper for resolving DB barcodes + pending local replacements + legacy map.
  /// Pending overrides win over stale DB values until a DB update succeeds, and
  /// suppress stale DB/legacy owners claiming the same barcode.
  /// Legacy links are skipped when their barcode is already claimed by DB or pending overrides.
  static List<InventoryItem> mergeBarcodeMaps({
    required List<InventoryItem> items,
    required Map<String, String> legacyBarcodeMap,
    required Map<String, String> pendingOverrides,
  }) {
    final reverseLegacy = <String, String>{};
    legacyBarcodeMap.forEach((code, itemId) {
      final clean = code.trim();
      if (clean.isNotEmpty && itemId.isNotEmpty) {
        reverseLegacy[itemId] = clean;
      }
    });

    final pendingAssigned = <String, String>{};
    pendingOverrides.forEach((itemId, rawCode) {
      final clean = rawCode.trim();
      if (clean.isNotEmpty) {
        pendingAssigned[clean] = itemId;
      }
    });

    final dbAssigned = <String, String>{};
    for (final item in items) {
      if (pendingOverrides.containsKey(item.id)) continue;
      final dbCode = item.barcode?.trim() ?? '';
      if (dbCode.isNotEmpty && !pendingAssigned.containsKey(dbCode)) {
        dbAssigned[dbCode] = item.id;
      }
    }

    return items.map((item) {
      if (pendingOverrides.containsKey(item.id)) {
        final override = pendingOverrides[item.id]!.trim();
        return override.isEmpty
            ? item.copyWith(clearBarcode: true)
            : item.copyWith(barcode: override);
      }
      final dbCode = item.barcode?.trim() ?? '';
      if (dbCode.isNotEmpty) {
        final pendingOwner = pendingAssigned[dbCode];
        if (pendingOwner != null && pendingOwner != item.id) {
          return item.copyWith(clearBarcode: true);
        }
        return dbCode == item.barcode ? item : item.copyWith(barcode: dbCode);
      }
      final localCode = reverseLegacy[item.id];
      if (localCode == null) return item;
      final pendingOwner = pendingAssigned[localCode];
      if (pendingOwner != null && pendingOwner != item.id) return item;
      final dbOwner = dbAssigned[localCode];
      if (dbOwner != null && dbOwner != item.id) return item;
      return item.copyWith(barcode: localCode);
    }).toList();
  }

  /// Updates the cached offline snapshot row so a subsequent offline read
  /// retains the committed DB barcode (or clearing) after pending overrides clear.
  static Future<void> _updateSnapshotBarcode({
    required String restaurantId,
    required String itemId,
    required String? barcode,
  }) async {
    try {
      final rows = await OfflineSyncManager().loadSnapshot(
        'inventory_items',
        restaurantId,
      );
      if (rows.isEmpty) return;
      final clean = (barcode?.trim().isNotEmpty == true)
          ? barcode!.trim()
          : null;
      var changed = false;
      final updated = rows.map((row) {
        final id = row['id']?.toString();
        if (id == itemId) {
          changed = true;
          final next = Map<String, dynamic>.from(row);
          if (clean == null) {
            next.remove('barcode');
          } else {
            next['barcode'] = clean;
          }
          return next;
        }
        if (clean != null && row['barcode']?.toString().trim() == clean) {
          changed = true;
          final next = Map<String, dynamic>.from(row);
          next.remove('barcode');
          return next;
        }
        return row;
      }).toList();
      if (changed) {
        await OfflineSyncManager().saveSnapshot(
          'inventory_items',
          restaurantId,
          updated,
        );
      }
    } catch (e) {
      debugPrint('[InventoryService] snapshot barcode update note: $e');
    }
  }

  static Future<void> _saveLocalBarcodeLink({
    required String restaurantId,
    required String itemId,
    String? barcode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final map = await loadBarcodeMap(restaurantId);
    map.removeWhere((_, id) => id == itemId);
    final clean = barcode?.trim() ?? '';
    if (clean.isNotEmpty) {
      map[clean] = itemId;
    }
    await prefs.setString(_barcodePrefKey(restaurantId), jsonEncode(map));
  }

  /// Links (or clears when empty) barcode on Postgres `inventory_items.barcode`.
  /// Falls back to device-local SharedPreferences + pending override if DB column
  /// is not migrated yet or a transient network error occurs.
  /// Returns `true` when persisted to DB, `false` when saved local-only.
  static Future<bool> bindBarcode({
    required String restaurantId,
    required String barcode,
    required String itemId,
  }) async {
    final clean = barcode.trim();
    final dbBarcode = clean.isEmpty ? null : clean;

    try {
      await SupabaseConfig.client
          .from('inventory_items')
          .update({'barcode': dbBarcode})
          .eq('id', itemId)
          .eq('restaurant_id', restaurantId);
      await _updateSnapshotBarcode(
        restaurantId: restaurantId,
        itemId: itemId,
        barcode: dbBarcode,
      );
      await _saveLocalBarcodeLink(
        restaurantId: restaurantId,
        itemId: itemId,
        barcode: null,
      );
      await _setPendingBarcodeOverride(
        restaurantId: restaurantId,
        itemId: itemId,
        pending: false,
      );
      return true;
    } catch (e) {
      if (isDuplicateBarcodeError(e)) {
        throw Exception('This barcode is already linked to another item.');
      }
      if (isMissingBarcodeColumnError(e) ||
          SupabaseConfig.isTransientNetworkError(e)) {
        await _saveLocalBarcodeLink(
          restaurantId: restaurantId,
          itemId: itemId,
          barcode: dbBarcode,
        );
        await _setPendingBarcodeOverride(
          restaurantId: restaurantId,
          itemId: itemId,
          pending: true,
          barcode: dbBarcode,
        );
        return false;
      }
      rethrow;
    }
  }

  // ===== Inventory Items =====

  static Future<
          ({List<InventoryItem> items, bool fromServer, String? errorMessage})>
      fetchInventoryItems(String restaurantId) async {
    List<Map<String, dynamic>> rows = [];
    var fromServer = false;
    String? errorMessage;

    if (ConnectivityService().isOnline.value) {
      try {
        // Run inventory_items and inventory_lots in parallel while isolating lot errors
        // so an embed/RLS error on `inventory_lots` never hides items behind TOTAL 0.
        final results = await Future.wait<dynamic>([
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('inventory_items')
                .select('*')
                .eq('restaurant_id', restaurantId)
                .order('name'),
          ),
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('inventory_lots')
                .select('inventory_item_id, expiry_date, quantity_remaining')
                .eq('restaurant_id', restaurantId)
                .gt('quantity_remaining', 0),
          )
              .then<List<dynamic>>((r) => r)
              .catchError((Object _) => <dynamic>[]),
        ]);
        rows = List<Map<String, dynamic>>.from(results[0] as List);
        fromServer = true;

        final lotRes = results[1] as List;
        if (lotRes.isNotEmpty) {
          final lotMap = <String, List<Map<String, dynamic>>>{};
          for (final raw in lotRes) {
            final lot = Map<String, dynamic>.from(raw as Map);
            final itemId = lot['inventory_item_id']?.toString();
            if (itemId == null || itemId.isEmpty) continue;
            lotMap.putIfAbsent(itemId, () => []).add({
              'expiry_date': lot['expiry_date'],
              'quantity_remaining': lot['quantity_remaining'],
            });
          }
          rows = rows.map((r) {
            final id = r['id']?.toString() ?? '';
            final attached = lotMap[id];
            if (attached == null) return r;
            return {...r, 'inventory_lots': attached};
          }).toList();
        }

        unawaited(
          OfflineSyncManager()
              .saveSnapshot('inventory_items', restaurantId, rows)
              .catchError((Object e) {
            debugPrint('[InventoryService] snapshot save note: $e');
          }),
        );
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[InventoryService] fetchInventoryItems fallback: $e');
        errorMessage = e is PostgrestException ? e.message : e.toString();
        if (SupabaseConfig.isTransientNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    if (!fromServer) {
      rows = await OfflineSyncManager().loadSnapshot(
        'inventory_items',
        restaurantId,
      );
    }

    final barcodeMap = await loadBarcodeMap(restaurantId);
    final pendingOverrides = await loadPendingBarcodeOverrides(restaurantId);
    final rawItems = rows.map(InventoryItem.fromJson).toList();
    final items = mergeBarcodeMaps(
      items: rawItems,
      legacyBarcodeMap: barcodeMap,
      pendingOverrides: pendingOverrides,
    );

    return (items: items, fromServer: fromServer, errorMessage: errorMessage);
  }

  static Future<String> createItem({
    required String restaurantId,
    required String name,
    required String category,
    required double quantity,
    required String unit,
    double? reorderLevel,
    required double costPerUnit,
    String? expiryDate,
    String? barcode,
    void Function(String warning)? onBarcodeWarning,
  }) async {
    final cleanName = name.trim().toLowerCase();
    final cleanBarcode = barcode?.trim() ?? '';
    final payload = <String, dynamic>{
      'restaurant_id': restaurantId,
      'name': cleanName,
      'category': category,
      'quantity': quantity < 0 ? 0 : quantity,
      'unit': unit,
      'reorder_level': reorderLevel,
      'cost_per_unit': costPerUnit < 0 ? 0 : costPerUnit,
      if (cleanBarcode.isNotEmpty) 'barcode': cleanBarcode,
    };

    Map<String, dynamic> created;
    var savedBarcodeLocal = false;
    try {
      created = await SupabaseConfig.client
          .from('inventory_items')
          .insert(payload)
          .select()
          .single();
    } catch (e) {
      if (isDuplicateBarcodeError(e)) {
        throw Exception('This barcode is already linked to another item.');
      }
      if (cleanBarcode.isNotEmpty && isMissingBarcodeColumnError(e)) {
        payload.remove('barcode');
        created = await SupabaseConfig.client
            .from('inventory_items')
            .insert(payload)
            .select()
            .single();
        savedBarcodeLocal = true;
      } else {
        rethrow;
      }
    }

    final itemId = created['id'].toString();
    if (savedBarcodeLocal && cleanBarcode.isNotEmpty) {
      try {
        await _saveLocalBarcodeLink(
          restaurantId: restaurantId,
          itemId: itemId,
          barcode: cleanBarcode,
        );
        await _setPendingBarcodeOverride(
          restaurantId: restaurantId,
          itemId: itemId,
          pending: true,
          barcode: cleanBarcode,
        );
      } catch (e) {
        debugPrint('[InventoryService] local barcode save note: $e');
        onBarcodeWarning?.call(
          'Item created, but barcode could not be saved locally.',
        );
      }
    }

    if (quantity > 0) {
      try {
        final lot = await SupabaseConfig.client
            .from('inventory_lots')
            .insert({
              'restaurant_id': restaurantId,
              'inventory_item_id': itemId,
              'quantity_purchased': quantity,
              'quantity_remaining': quantity,
              'unit_cost': costPerUnit,
              'lot_number': _shortLotCode('INITIAL'),
              'expiry_date': (expiryDate != null && expiryDate.isNotEmpty)
                  ? DateTime.tryParse(expiryDate)?.toIso8601String()
                  : null,
              'notes': 'Initial inventory setup',
            })
            .select()
            .single();

        await SupabaseConfig.client.from('inventory_transactions').insert({
          'restaurant_id': restaurantId,
          'inventory_item_id': itemId,
          'transaction_type': 'purchase',
          'quantity_change': quantity,
          'unit_cost_at_time': costPerUnit,
          'total_cost': quantity * costPerUnit,
          'lot_id': lot['id'],
          'notes': 'Initial stock entry',
        });
      } catch (e) {
        debugPrint('[InventoryService] initial lot note: $e');
      }
    }

    return itemId;
  }

  static Future<void> updateItem({
    required String itemId,
    String? restaurantId,
    required String name,
    required String category,
    required double quantity,
    required String unit,
    double? reorderLevel,
    required double costPerUnit,
    String? barcode,
    bool updateBarcode = false,
  }) async {
    final cleanBarcode = barcode?.trim() ?? '';
    final payload = <String, dynamic>{
      'name': name.trim().toLowerCase(),
      'category': category,
      'quantity': quantity < 0 ? 0 : quantity,
      'unit': unit,
      'reorder_level': reorderLevel,
      'cost_per_unit': costPerUnit < 0 ? 0 : costPerUnit,
      if (updateBarcode) 'barcode': cleanBarcode.isEmpty ? null : cleanBarcode,
    };

    try {
      await SupabaseConfig.client
          .from('inventory_items')
          .update(payload)
          .eq('id', itemId);
      if (updateBarcode && restaurantId != null && restaurantId.isNotEmpty) {
        await _updateSnapshotBarcode(
          restaurantId: restaurantId,
          itemId: itemId,
          barcode: cleanBarcode.isEmpty ? null : cleanBarcode,
        );
        await _saveLocalBarcodeLink(
          restaurantId: restaurantId,
          itemId: itemId,
          barcode: null,
        );
        await _setPendingBarcodeOverride(
          restaurantId: restaurantId,
          itemId: itemId,
          pending: false,
        );
      }
    } catch (e) {
      if (isDuplicateBarcodeError(e)) {
        throw Exception('This barcode is already linked to another item.');
      }
      if (updateBarcode && isMissingBarcodeColumnError(e)) {
        payload.remove('barcode');
        await SupabaseConfig.client
            .from('inventory_items')
            .update(payload)
            .eq('id', itemId);
        if (restaurantId != null && restaurantId.isNotEmpty) {
          await _saveLocalBarcodeLink(
            restaurantId: restaurantId,
            itemId: itemId,
            barcode: cleanBarcode.isEmpty ? null : cleanBarcode,
          );
          await _setPendingBarcodeOverride(
            restaurantId: restaurantId,
            itemId: itemId,
            pending: true,
            barcode: cleanBarcode.isEmpty ? null : cleanBarcode,
          );
        }
      } else {
        rethrow;
      }
    }
  }

  static Future<void> addStockBatch({
    required String restaurantId,
    required InventoryItem item,
    required double addQty,
    required double unitCost,
    String? expiryDate,
    String notes = 'New stock batch added',
  }) async {
    final safeQty = addQty < 0 ? 0.0 : addQty;
    final safeCost = unitCost < 0 ? 0.0 : unitCost;

    await SupabaseConfig.client.from('inventory_items').update({
      'quantity': item.quantity + safeQty,
      'cost_per_unit': safeCost > 0 ? safeCost : item.costPerUnit,
    }).eq('id', item.id);

    if (safeQty > 0) {
      final lot = await SupabaseConfig.client
          .from('inventory_lots')
          .insert({
            'restaurant_id': restaurantId,
            'inventory_item_id': item.id,
            'quantity_purchased': safeQty,
            'quantity_remaining': safeQty,
            'unit_cost': safeCost,
            'lot_number': _shortLotCode('LOT'),
            'expiry_date': (expiryDate != null && expiryDate.isNotEmpty)
                ? DateTime.tryParse(expiryDate)?.toIso8601String()
                : null,
            'notes': 'Added stock to existing item',
          })
          .select()
          .single();

      await SupabaseConfig.client.from('inventory_transactions').insert({
        'restaurant_id': restaurantId,
        'inventory_item_id': item.id,
        'transaction_type': 'purchase',
        'quantity_change': safeQty,
        'unit_cost_at_time': safeCost,
        'total_cost': safeQty * safeCost,
        'lot_id': lot['id'],
        'notes': notes,
      });
    }
  }

  /// Exact web child cleanup order (transactions reference lots via `lot_id` FK).
  static Future<void> deleteItem(String itemId) async {
    Future<void> safeCleanup(String table) async {
      try {
        await SupabaseConfig.client
            .from(table)
            .delete()
            .eq('inventory_item_id', itemId);
      } catch (e) {
        debugPrint('[InventoryService] cleanup $table note: $e');
      }
    }

    await safeCleanup('inventory_alerts');
    await SupabaseConfig.client
        .from('inventory_transactions')
        .delete()
        .eq('inventory_item_id', itemId);
    await SupabaseConfig.client
        .from('inventory_lots')
        .delete()
        .eq('inventory_item_id', itemId);
    await safeCleanup('purchase_order_items');
    await safeCleanup('recipe_ingredients');
    await safeCleanup('supplier_order_items');

    await SupabaseConfig.client
        .from('inventory_items')
        .delete()
        .eq('id', itemId);
  }

  // ===== Homemade Production =====

  static Future<({double wastageQty, String itemId})> createHomemadeItem({
    required String restaurantId,
    required String name,
    required String category,
    required double outputQty,
    required String outputUnit,
    double? reorderLevel,
    double? overrideCostPerUnit,
    required List<HomemadeMaterialInput> materials,
  }) async {
    // Re-check live stock before deducting
    for (final m in materials) {
      final live = await SupabaseConfig.client
          .from('inventory_items')
          .select('quantity')
          .eq('id', m.inventoryItemId)
          .single();
      final avail = (live['quantity'] as num?)?.toDouble() ?? 0;
      if (avail < m.quantity) {
        throw Exception(
          'Insufficient stock for ${m.name}. Need ${BillMatchingUtils.formatQty(m.quantity)} ${m.unit}, have ${BillMatchingUtils.formatQty(avail)}.',
        );
      }
    }

    final totalCost = materials.fold<double>(
      0,
      (s, m) => s + (m.quantity * m.costPerUnit),
    );
    final autoUnitCost = outputQty > 0 ? totalCost / outputQty : 0.0;
    final finalUnitCost = (overrideCostPerUnit != null && overrideCostPerUnit > 0)
        ? overrideCostPerUnit
        : autoUnitCost;

    final created = await SupabaseConfig.client
        .from('inventory_items')
        .insert({
          'restaurant_id': restaurantId,
          'name': name.trim().toLowerCase(),
          'category': category,
          'quantity': outputQty,
          'unit': outputUnit,
          'reorder_level': reorderLevel,
          'cost_per_unit': finalUnitCost,
          'is_produced': true,
        })
        .select()
        .single();

    final newItemId = created['id'].toString();
    final matNames = materials.map((m) => m.name).join(', ');

    if (outputQty > 0) {
      final lot = await SupabaseConfig.client
          .from('inventory_lots')
          .insert({
            'restaurant_id': restaurantId,
            'inventory_item_id': newItemId,
            'quantity_purchased': outputQty,
            'quantity_remaining': outputQty,
            'unit_cost': finalUnitCost,
            'lot_number': _shortLotCode('PROD'),
            'notes': 'Homemade production from: $matNames',
          })
          .select()
          .single();

      await SupabaseConfig.client.from('inventory_transactions').insert({
        'restaurant_id': restaurantId,
        'inventory_item_id': newItemId,
        'transaction_type': 'production_output',
        'quantity_change': outputQty,
        'unit_cost_at_time': finalUnitCost,
        'total_cost': totalCost,
        'lot_id': lot['id'],
        'notes': 'Homemade from: $matNames',
      });
    }

    // Process materials sequentially so duplicate item IDs read updated stock
    // and consumption transactions are only recorded after stock deduction succeeds.
    for (final m in materials) {
      final cur = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('inventory_items')
            .select('quantity')
            .eq('id', m.inventoryItemId)
            .single(),
      );
      final curQty = (cur['quantity'] as num?)?.toDouble() ?? 0;
      await SupabaseConfig.client.from('inventory_items').update({
        'quantity': (curQty - m.quantity).clamp(0, double.infinity),
      }).eq('id', m.inventoryItemId);

      await SupabaseConfig.client.from('inventory_transactions').insert({
        'restaurant_id': restaurantId,
        'inventory_item_id': m.inventoryItemId,
        'transaction_type': 'production_consumed',
        'quantity_change': -m.quantity,
        'unit_cost_at_time': m.costPerUnit,
        'total_cost': m.quantity * m.costPerUnit,
        'notes': 'Homemade: $name',
      });
    }

    final sameUnitInput = materials
        .where((m) => m.unit == outputUnit)
        .fold<double>(0, (s, m) => s + m.quantity);
    final wastageQty =
        sameUnitInput > 0 ? max(0.0, sameUnitInput - outputQty) : 0.0;

    if (wastageQty > 0) {
      await SupabaseConfig.client.from('inventory_transactions').insert({
        'restaurant_id': restaurantId,
        'inventory_item_id': newItemId,
        'transaction_type': 'waste',
        'quantity_change': -wastageQty,
        'unit_cost_at_time': finalUnitCost,
        'total_cost': wastageQty * finalUnitCost,
        'notes': 'Production wastage during homemade production of $name',
      });
    }

    try {
      final log = await SupabaseConfig.client
          .from('homemade_production_logs')
          .insert({
            'restaurant_id': restaurantId,
            'output_inventory_item_id': newItemId,
            'output_quantity': outputQty,
            'output_unit': outputUnit,
            'total_cost': totalCost,
            'cost_per_unit': finalUnitCost,
            'wastage_quantity': wastageQty,
            'wastage_unit': wastageQty > 0 ? outputUnit : null,
            'notes': 'Produced $name from ${materials.length} ingredients',
          })
          .select()
          .single();

      await SupabaseConfig.client.from('homemade_production_log_items').insert(
            materials
                .map((m) => {
                      'production_log_id': log['id'],
                      'inventory_item_id': m.inventoryItemId,
                      'quantity_consumed': m.quantity,
                      'unit': m.unit,
                      'cost_per_unit': m.costPerUnit,
                      'total_cost': m.quantity * m.costPerUnit,
                    })
                .toList(),
          );
    } catch (e) {
      debugPrint('[InventoryService] production log note: $e');
    }

    return (wastageQty: wastageQty, itemId: newItemId);
  }

  // ===== Lots & Waste =====

  static Future<List<InventoryLotModel>> fetchItemLots(String itemId) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('inventory_lots')
          .select()
          .eq('inventory_item_id', itemId)
          .order('purchase_date', ascending: true),
    );
    return List<Map<String, dynamic>>.from(res)
        .map(InventoryLotModel.fromJson)
        .toList();
  }

  static Future<List<InventoryLotModel>> fetchAllLots(
      String restaurantId) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('inventory_lots')
          .select('*, inventory_items(name, unit)')
          .eq('restaurant_id', restaurantId)
          .order('purchase_date', ascending: false)
          .limit(100),
    );
    return List<Map<String, dynamic>>.from(res)
        .map(InventoryLotModel.fromJson)
        .toList();
  }

  static Future<void> markLotAsWaste({
    required String restaurantId,
    required InventoryItem item,
    required InventoryLotModel lot,
  }) async {
    // Sequential order ensures lot/waste records are not written if stock deduction fails.
    // (Full multi-table atomicity requires a transactional Postgres RPC.)
    final wasteQty = lot.quantityRemaining;
    await SupabaseConfig.client.from('inventory_items').update({
      'quantity': max(0.0, item.quantity - wasteQty),
    }).eq('id', item.id);

    final nextNotes =
        '${(lot.notes ?? '').isNotEmpty ? '${lot.notes} | ' : ''}Marked as waste (expired)';
    await SupabaseConfig.client.from('inventory_lots').update({
      'quantity_remaining': 0,
      'notes': nextNotes,
    }).eq('id', lot.id);

    await SupabaseConfig.client.from('inventory_transactions').insert({
      'restaurant_id': restaurantId,
      'inventory_item_id': item.id,
      'transaction_type': 'waste',
      'quantity_change': -wasteQty,
      'unit_cost_at_time': lot.unitCost,
      'total_cost': wasteQty * lot.unitCost,
      'lot_id': lot.id,
      'notes': 'Expired batch marked as waste',
    });
  }

  // ===== Transactions & Wastage =====

  static Future<List<InventoryTransactionModel>> fetchTransactions(
    String restaurantId, {
    String? typeFilter,
  }) async {
    var query = SupabaseConfig.client
        .from('inventory_transactions')
        .select('*, inventory_items(name, unit)')
        .eq('restaurant_id', restaurantId);
    if (typeFilter != null && typeFilter.isNotEmpty) {
      query = query.eq('transaction_type', typeFilter);
    }
    final res = await SupabaseConfig.runRead(
      () => query.order('created_at', ascending: false).limit(100),
    );
    return List<Map<String, dynamic>>.from(res)
        .map(InventoryTransactionModel.fromJson)
        .toList();
  }

  // ===== Alerts =====

  static Future<List<InventoryAlertModel>> fetchAlerts(
      String restaurantId) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('inventory_alerts')
          .select(
              '*, inventory_item:inventory_items(name, quantity, unit, reorder_level)')
          .eq('restaurant_id', restaurantId)
          .eq('is_read', false)
          .order('created_at', ascending: false),
    );
    return List<Map<String, dynamic>>.from(res)
        .map(InventoryAlertModel.fromJson)
        .toList();
  }

  static Future<void> dismissAlert(String alertId) async {
    final userId = SupabaseConfig.client.auth.currentUser?.id;
    await SupabaseConfig.client.from('inventory_alerts').update({
      'is_read': true,
      'acknowledged_at': DateTime.now().toUtc().toIso8601String(),
      'acknowledged_by': ?userId,
    }).eq('id', alertId);
  }

  static Future<void> dismissAllAlerts(String restaurantId) async {
    final userId = SupabaseConfig.client.auth.currentUser?.id;
    await SupabaseConfig.client
        .from('inventory_alerts')
        .update({
          'is_read': true,
          'acknowledged_at': DateTime.now().toUtc().toIso8601String(),
          'acknowledged_by': ?userId,
        })
        .eq('restaurant_id', restaurantId)
        .eq('is_read', false);
  }

  static void triggerCheckLowStock(String restaurantId) {
    unawaited(_invokeCheckLowStock(restaurantId));
  }

  static Future<void> _invokeCheckLowStock(String restaurantId) async {
    try {
      await SupabaseConfig.client.functions.invoke(
        'check-low-stock',
        body: {'restaurant_id': restaurantId},
      );
    } catch (e) {
      debugPrint('[InventoryService] check-low-stock note: $e');
    }
  }

  // ===== Stocktake (FIFO Audit Adjustments) =====

  static Future<void> processStocktakeAdjustments({
    required String restaurantId,
    required List<InventoryItem> items,
    required Map<String, double> actualCounts,
  }) async {
    for (final item in items) {
      final actual = actualCounts[item.id];
      if (actual == null || actual == item.quantity) continue;
      final diff = actual - item.quantity;

      if (diff > 0) {
        final unitCost = item.costPerUnit;
        final lot = await SupabaseConfig.client
            .from('inventory_lots')
            .insert({
              'restaurant_id': restaurantId,
              'inventory_item_id': item.id,
              'quantity_purchased': diff,
              'quantity_remaining': diff,
              'unit_cost': unitCost,
              'lot_number': _shortLotCode('ADJ'),
              'notes': 'Stocktake Positive Adjustment',
            })
            .select()
            .single();

        await SupabaseConfig.client.from('inventory_transactions').insert({
          'restaurant_id': restaurantId,
          'inventory_item_id': item.id,
          'transaction_type': 'adjustment',
          'quantity_change': diff,
          'unit_cost_at_time': unitCost,
          'total_cost': diff * unitCost,
          'lot_id': lot['id'],
          'notes': 'Stocktake Audit Add',
        });
      } else {
        var remaining = diff.abs();
        final activeLotsRes = await SupabaseConfig.client
            .from('inventory_lots')
            .select()
            .eq('inventory_item_id', item.id)
            .gt('quantity_remaining', 0)
            .order('purchase_date', ascending: true);

        final activeLots = List<Map<String, dynamic>>.from(activeLotsRes);
        for (final lot in activeLots) {
          if (remaining <= 0) break;
          final lotRem = (lot['quantity_remaining'] as num?)?.toDouble() ?? 0;
          final lotCost = (lot['unit_cost'] as num?)?.toDouble() ?? 0;
          final consume = min(remaining, lotRem);

          await SupabaseConfig.client.from('inventory_lots').update({
            'quantity_remaining': lotRem - consume,
          }).eq('id', lot['id']);

          await SupabaseConfig.client.from('inventory_transactions').insert({
            'restaurant_id': restaurantId,
            'inventory_item_id': item.id,
            'transaction_type': 'adjustment',
            'quantity_change': -consume,
            'unit_cost_at_time': lotCost,
            'total_cost': consume * lotCost,
            'lot_id': lot['id'],
            'notes': 'Stocktake Audit Waste/Loss',
          });
          remaining -= consume;
        }

        if (remaining > 0) {
          await SupabaseConfig.client.from('inventory_transactions').insert({
            'restaurant_id': restaurantId,
            'inventory_item_id': item.id,
            'transaction_type': 'adjustment',
            'quantity_change': -remaining,
            'unit_cost_at_time': item.costPerUnit,
            'total_cost': remaining * item.costPerUnit,
            'notes': 'Stocktake Audit Waste/Loss (Fallback)',
          });
        }
      }

      await SupabaseConfig.client
          .from('inventory_items')
          .update({'quantity': actual}).eq('id', item.id);
    }
  }

  // ===== Purchase Orders & Suppliers =====

  static Future<List<PurchaseOrderModel>> fetchPurchaseOrders(
      String restaurantId) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('purchase_orders')
          .select('''
            *,
            supplier:suppliers(name, phone, contact_person),
            purchase_order_items(
              id, quantity, unit_cost, total_cost, received_quantity, expiry_date, inventory_item_id,
              inventory_item:inventory_items(name, unit, category)
            )
          ''')
          .eq('restaurant_id', restaurantId)
          .order('created_at', ascending: false),
    );
    return List<Map<String, dynamic>>.from(res)
        .map(PurchaseOrderModel.fromJson)
        .toList();
  }

  static Future<List<SupplierModel>> fetchSuppliers(String restaurantId) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('suppliers')
          .select('id, name, phone, contact_person')
          .eq('restaurant_id', restaurantId)
          .order('name'),
    );
    return List<Map<String, dynamic>>.from(res)
        .map(SupplierModel.fromJson)
        .toList();
  }

  static Future<void> createPurchaseOrder({
    required String restaurantId,
    required String supplierId,
    String? expectedDeliveryDate,
    String? notes,
    required List<({String itemId, double quantity, double unitCost})> items,
  }) async {
    final total = items.fold<double>(
      0,
      (s, i) => s + (i.quantity * i.unitCost),
    );
    final orderNumber =
        'PO-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';

    final po = await SupabaseConfig.client
        .from('purchase_orders')
        .insert({
          'restaurant_id': restaurantId,
          'supplier_id': supplierId,
          'order_number': orderNumber,
          'status': 'draft',
          'total_amount': total,
          'order_date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
          'expected_delivery_date':
              (expectedDeliveryDate != null && expectedDeliveryDate.isNotEmpty)
                  ? expectedDeliveryDate
                  : null,
          'notes': (notes != null && notes.trim().isNotEmpty) ? notes.trim() : null,
        })
        .select()
        .single();

    await SupabaseConfig.client.from('purchase_order_items').insert(
          items
              .map((i) => {
                    'purchase_order_id': po['id'],
                    'inventory_item_id': i.itemId,
                    'quantity': i.quantity,
                    'unit_cost': i.unitCost,
                    'total_cost': i.quantity * i.unitCost,
                    'received_quantity': 0,
                  })
              .toList(),
        );
  }

  static Future<void> updatePurchaseOrderStatus(
    String orderId,
    String status,
  ) async {
    final payload = <String, dynamic>{'status': status};
    if (status == 'approved') {
      payload['approved_at'] = DateTime.now().toUtc().toIso8601String();
    }
    await SupabaseConfig.client
        .from('purchase_orders')
        .update(payload)
        .eq('id', orderId);
  }

  /// Updates `purchase_order_items.received_quantity` (DB trigger updates inventory + FIFO lots).
  static Future<void> receivePurchaseOrderItems(
    List<({String poItemId, double receivedQty, String? expiryDate})> updates,
  ) async {
    for (final u in updates) {
      final payload = <String, dynamic>{
        'received_quantity': u.receivedQty,
        if (u.expiryDate != null && u.expiryDate!.isNotEmpty)
          'expiry_date': u.expiryDate,
      };
      await SupabaseConfig.client
          .from('purchase_order_items')
          .update(payload)
          .eq('id', u.poItemId);
    }
  }

  static Future<void> deletePurchaseOrder(String orderId) async {
    try {
      await SupabaseConfig.client
          .from('purchase_order_items')
          .delete()
          .eq('purchase_order_id', orderId);
    } catch (_) {}
    await SupabaseConfig.client
        .from('purchase_orders')
        .delete()
        .eq('id', orderId);
  }

  // ===== AI Bill Upload / Scan (`extract-bill-details`) =====

  static Future<ExtractedBillData> extractBillWithAi({
    required Uint8List imageBytes,
    String mimeType = 'image/jpeg',
  }) async {
    final dataUrl = 'data:$mimeType;base64,${base64Encode(imageBytes)}';
    final res = await SupabaseConfig.client.functions.invoke(
      'extract-bill-details',
      body: {'image': dataUrl},
    );
    if (res.status < 200 || res.status >= 300) {
      final err = res.data is Map ? res.data['error'] : res.data;
      throw Exception(err?.toString() ?? 'Failed to analyze bill image');
    }
    if (res.data is! Map) {
      throw Exception('Invalid response from AI bill extractor');
    }
    final map = Map<String, dynamic>.from(res.data as Map);
    if (map['error'] != null) {
      throw Exception(map['error'].toString());
    }
    if (map['items'] is! List) {
      throw Exception('Could not parse invoice items from this image');
    }
    return ExtractedBillData.fromJson(map);
  }

  static Future<int> saveExtractedBillToInventory({
    required String restaurantId,
    required String? vendorName,
    String? vendorAddress,
    String? vendorMobile,
    String? vendorEmail,
    String? existingSupplierId,
    String? invoiceNumber,
    String? invoiceDate,
    required List<ExtractedBillItem> items,
  }) async {
    final toSave = items
        .where((i) => i.addToInventory && i.itemName.trim().isNotEmpty)
        .toList();
    if (toSave.isEmpty) {
      throw Exception('Select at least one valid item to save.');
    }

    var supplierId = existingSupplierId;
    if ((supplierId == null || supplierId.isEmpty) &&
        (vendorName != null && vendorName.trim().isNotEmpty)) {
      final sup = await SupabaseConfig.client
          .from('suppliers')
          .insert({
            'restaurant_id': restaurantId,
            'name': vendorName.trim(),
            'address': vendorAddress?.trim().isNotEmpty == true
                ? vendorAddress!.trim()
                : null,
            'phone': vendorMobile?.trim().isNotEmpty == true
                ? vendorMobile!.trim()
                : null,
            'email': vendorEmail?.trim().isNotEmpty == true
                ? vendorEmail!.trim()
                : null,
          })
          .select()
          .single();
      supplierId = sup['id'].toString();
    }

    final billDate = (invoiceDate != null && invoiceDate.isNotEmpty)
        ? invoiceDate
        : DateFormat('yyyy-MM-dd').format(DateTime.now());

    for (final item in toSave) {
      final storeQty = item.actualQuantity ?? item.quantity;
      final storeUnit = BillMatchingUtils.normalizeUnitString(
        item.actualUnit ?? item.unit,
      );
      final ratePerUnit = storeQty > 0
          ? ((item.amount / storeQty) * 100).round() / 100
          : item.rate;

      Map<String, dynamic>? existing;
      if (item.existingItemId != null && item.existingItemId!.isNotEmpty) {
        existing = await SupabaseConfig.client
            .from('inventory_items')
            .select('id, quantity, cost_per_unit')
            .eq('id', item.existingItemId!)
            .maybeSingle();
      }
      existing ??= await SupabaseConfig.client
          .from('inventory_items')
          .select('id, quantity, cost_per_unit')
          .eq('restaurant_id', restaurantId)
          .ilike('name', item.itemName.trim())
          .maybeSingle();

      String targetItemId;
      if (existing != null) {
        targetItemId = existing['id'].toString();
        final eQty = (existing['quantity'] as num?)?.toDouble() ?? 0;
        final eCost = (existing['cost_per_unit'] as num?)?.toDouble() ?? 0;
        final nextQty = eQty + storeQty;
        final weightedCost = nextQty > 0
            ? (((eQty * eCost + storeQty * ratePerUnit) / nextQty) * 100)
                    .round() /
                100
            : ratePerUnit;

        await SupabaseConfig.client.from('inventory_items').update({
          'quantity': nextQty,
          'cost_per_unit': weightedCost,
          if (item.category.isNotEmpty && item.category != 'Other')
            'category': item.category,
        }).eq('id', targetItemId);
      } else {
        final created = await SupabaseConfig.client
            .from('inventory_items')
            .insert({
              'restaurant_id': restaurantId,
              'name': item.itemName.trim().toLowerCase(),
              'quantity': storeQty,
              'unit': storeUnit,
              'cost_per_unit': ratePerUnit,
              'category': item.category.isNotEmpty ? item.category : 'Other',
            })
            .select()
            .single();
        targetItemId = created['id'].toString();
      }

      // Insert purchase transaction BEFORE FIFO lot so a failed transaction never creates an orphan/duplicate lot on retry
      await SupabaseConfig.client.from('inventory_transactions').insert({
        'restaurant_id': restaurantId,
        'inventory_item_id': targetItemId,
        'transaction_type': 'purchase',
        'quantity_change': storeQty,
        'unit_cost_at_time': ratePerUnit,
        'total_cost': item.amount,
        'notes':
            'Bill #${invoiceNumber?.isNotEmpty == true ? invoiceNumber : "N/A"} from ${vendorName?.isNotEmpty == true ? vendorName : "Supplier"}${item.brand != null ? " (${item.brand})" : ""}',
      });

      try {
        final cleanInv =
            (invoiceNumber ?? '').replaceAll(RegExp(r'[^a-zA-Z0-9-]'), '');
        final suffix = DateTime.now().millisecondsSinceEpoch.toString();
        final lotNum =
            'BILL-$cleanInv-${suffix.substring(suffix.length - 4)}';
        await SupabaseConfig.client.from('inventory_lots').insert({
          'restaurant_id': restaurantId,
          'inventory_item_id': targetItemId,
          'lot_number': lotNum,
          'purchase_date': billDate,
          'quantity_purchased': storeQty,
          'quantity_remaining': storeQty,
          'unit_cost': ratePerUnit,
          'supplier_id': supplierId,
          'expiry_date':
              (item.expiryDate != null && item.expiryDate!.isNotEmpty)
                  ? item.expiryDate
                  : null,
          'notes':
              'Bill #${invoiceNumber?.isNotEmpty == true ? invoiceNumber : "N/A"}',
        });
      } catch (e) {
        debugPrint('[InventoryService] FIFO lot skipped: $e');
      }
    }

    return toSave.length;
  }
}
