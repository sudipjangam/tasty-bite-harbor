import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../network/supabase_config.dart';
import '../services/table_shift_service.dart';
import 'connectivity_service.dart';

/// Persistent offline mutation queue + local snapshot cache mirroring `src/utils/syncManager.ts`.
class OfflineSyncManager {
  static final OfflineSyncManager _instance = OfflineSyncManager._internal();
  factory OfflineSyncManager() => _instance;
  OfflineSyncManager._internal();

  static const int maxRetries = 10;
  static const _uuid = Uuid();
  static const _queueKey = 'offline_write_queue_v1';
  static const _deadLetterKey = 'offline_dead_letter_v1';
  static const _seqKey = 'offline_queue_seq_v1';

  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);
  final ValueNotifier<int> deadLetterCount = ValueNotifier<int>(0);
  final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);
  final ValueNotifier<String?> lastSyncError = ValueNotifier<String?>(null);

  bool _isFlushing = false;
  bool _initialized = false;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _refreshCounts();
  }

  Future<void> _refreshCounts() async {
    try {
      final prefs = await _prefs;
      final q = _decodeList(prefs.getString(_queueKey));
      final dl = _decodeList(prefs.getString(_deadLetterKey));
      pendingCount.value = q.length;
      deadLetterCount.value = dl.length;
    } catch (e) {
      debugPrint('[OfflineSync] count refresh note: $e');
    }
  }

  static List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  // ─── Snapshot Cache Helpers ────────────────────────────────────────────────

  Future<void> saveSnapshot(
    String namespace,
    String restaurantId,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(
        'cache_${namespace}_$restaurantId',
        jsonEncode(rows),
      );
    } catch (e) {
      debugPrint('[OfflineSync] saveSnapshot($namespace) error: $e');
    }
  }

  Future<List<Map<String, dynamic>>> loadSnapshot(
    String namespace,
    String restaurantId,
  ) async {
    try {
      final prefs = await _prefs;
      return _decodeList(prefs.getString('cache_${namespace}_$restaurantId'));
    } catch (e) {
      debugPrint('[OfflineSync] loadSnapshot($namespace) error: $e');
      return [];
    }
  }

  Future<void> upsertSnapshotRow(
    String namespace,
    String restaurantId,
    Map<String, dynamic> row,
  ) async {
    try {
      final prefs = await _prefs;
      final key = 'cache_${namespace}_$restaurantId';
      final list = _decodeList(prefs.getString(key));
      final id = row['id']?.toString();
      final idx =
          id != null ? list.indexWhere((r) => r['id']?.toString() == id) : -1;
      if (idx >= 0) {
        list[idx] = {...list[idx], ...row};
      } else {
        list.insert(0, row);
      }
      await prefs.setString(key, jsonEncode(list));
    } catch (e) {
      debugPrint('[OfflineSync] upsertSnapshotRow($namespace) error: $e');
    }
  }

  Future<void> removeSnapshotRow(
    String namespace,
    String restaurantId,
    String recordId,
  ) async {
    try {
      final prefs = await _prefs;
      final key = 'cache_${namespace}_$restaurantId';
      final list = _decodeList(prefs.getString(key));
      final remaining =
          list.where((r) => r['id']?.toString() != recordId).toList();
      await prefs.setString(key, jsonEncode(remaining));
    } catch (e) {
      debugPrint('[OfflineSync] removeSnapshotRow($namespace) error: $e');
    }
  }

  Future<bool> hasPendingWritesForRecords(
    Set<String> types,
    Set<String> recordIds,
  ) async {
    if (types.isEmpty || recordIds.isEmpty) return false;
    // Block during active flush so queue-to-dead-letter transitions cannot race past check.
    if (_isFlushing) return true;
    try {
      final prefs = await _prefs;
      if (_isFlushing) return true;
      for (final key in [_queueKey, _deadLetterKey]) {
        final items = _decodeList(prefs.getString(key));
        for (final item in items) {
          final type = item['type']?.toString() ?? '';
          if (!types.contains(type)) continue;
          final payload = item['payload'];
          if (payload is Map) {
            final pid = payload['id']?.toString();
            final cid = payload['customer_id']?.toString();
            if ((pid != null && recordIds.contains(pid)) ||
                (cid != null && recordIds.contains(cid))) {
              return true;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[OfflineSync] hasPendingWritesForRecords error: $e');
    }
    return false;
  }

  // ─── Local Optimistic Mirrors (Orders & Kitchen Tickets) ───────────────────

  Future<void> upsertLocalMirror(
    String namespace,
    String restaurantId,
    Map<String, dynamic> row,
  ) async {
    try {
      final prefs = await _prefs;
      final key = 'mirror_${namespace}_$restaurantId';
      final list = _decodeList(prefs.getString(key));
      final id = row['id']?.toString();
      final idx = id != null ? list.indexWhere((r) => r['id']?.toString() == id) : -1;
      if (idx >= 0) {
        list[idx] = {...list[idx], ...row};
      } else {
        list.insert(0, row);
      }
      await prefs.setString(key, jsonEncode(list));
    } catch (e) {
      debugPrint('[OfflineSync] upsertLocalMirror error: $e');
    }
  }

  Future<List<Map<String, dynamic>>> loadLocalMirrors(
    String namespace,
    String restaurantId,
  ) async {
    try {
      final prefs = await _prefs;
      return _decodeList(prefs.getString('mirror_${namespace}_$restaurantId'));
    } catch (_) {
      return [];
    }
  }

  Future<void> removeLocalMirror(
    String namespace,
    String restaurantId,
    String recordId,
  ) async {
    try {
      final prefs = await _prefs;
      final key = 'mirror_${namespace}_$restaurantId';
      final list = _decodeList(prefs.getString(key));
      final remaining =
          list.where((r) => r['id']?.toString() != recordId).toList();
      await prefs.setString(key, jsonEncode(remaining));
    } catch (e) {
      debugPrint('[OfflineSync] removeLocalMirror error: $e');
    }
  }

  Future<void> _pruneMirrorsSyncedToServer(Set<String> syncedIds) async {
    if (syncedIds.isEmpty) return;
    try {
      final prefs = await _prefs;
      for (final key in prefs.getKeys()) {
        if (!key.startsWith('mirror_')) continue;
        final items = _decodeList(prefs.getString(key));
        final remaining =
            items.where((m) => !syncedIds.contains(m['id']?.toString())).toList();
        await prefs.setString(key, jsonEncode(remaining));
      }
    } catch (_) {}
  }

  /// Merges remote/cached server rows with unsynced local mirror rows (local takes precedence).
  Future<List<Map<String, dynamic>>> mergeWithMirrors(
    String namespace,
    String restaurantId,
    List<Map<String, dynamic>> serverRows,
  ) async {
    final mirrors = await loadLocalMirrors(namespace, restaurantId);
    if (mirrors.isEmpty) return serverRows;
    final byId = <String, Map<String, dynamic>>{};
    for (final s in serverRows) {
      final id = s['id']?.toString() ?? '';
      if (id.isNotEmpty) byId[id] = s;
    }
    for (final m in mirrors) {
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      if (m['_pendingDelete'] == true) {
        byId.remove(id);
        continue;
      }
      if (byId.containsKey(id)) {
        byId[id] = {...byId[id]!, ...m};
      } else {
        byId[id] = m;
      }
    }
    final merged = byId.values.toList();
    merged.sort((a, b) =>
        (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    return merged;
  }

  // ─── Write Queue Enqueue ───────────────────────────────────────────────────

  Future<String> enqueueWrite({
    required String type,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final prefs = await _prefs;
    final seq = (prefs.getInt(_seqKey) ?? 0) + 1;
    await prefs.setInt(_seqKey, seq);

    final id = _uuid.v4();
    final queue = _decodeList(prefs.getString(_queueKey));
    queue.add({
      'id': id,
      'type': type,
      'operation': operation,
      'payload': payload,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'seq': seq,
      'retries': 0,
    });
    await prefs.setString(_queueKey, jsonEncode(queue));
    pendingCount.value = queue.length;
    return id;
  }

  /// Generates an offline token number for receipts while disconnected.
  Future<int> nextOfflineOrderNumber(String restaurantId) async {
    final prefs = await _prefs;
    final key = 'offline_order_seq_$restaurantId';
    final next = (prefs.getInt(key) ?? 9000) + 1;
    await prefs.setInt(key, next);
    return next;
  }

  // ─── Queue Flush (Chronological Replay) ────────────────────────────────────

  Future<void> flushQueue({bool force = false}) async {
    if (_isFlushing) return;
    if (!force && !ConnectivityService().isOnline.value) return;

    _isFlushing = true;
    isSyncing.value = true;
    lastSyncError.value = null;

    final syncedIds = <String>{};

    try {
      final prefs = await _prefs;
      final queue = _decodeList(prefs.getString(_queueKey));
      if (queue.isEmpty) {
        pendingCount.value = 0;
        return;
      }

      queue.sort((a, b) {
        final sa = (a['seq'] as num?)?.toInt() ?? 0;
        final sb = (b['seq'] as num?)?.toInt() ?? 0;
        if (sa != sb) return sa.compareTo(sb);
        return ((a['timestamp'] as num?)?.toInt() ?? 0)
            .compareTo((b['timestamp'] as num?)?.toInt() ?? 0);
      });

      final remaining = <Map<String, dynamic>>[];
      final deadLetters = _decodeList(prefs.getString(_deadLetterKey));

      for (var i = 0; i < queue.length; i++) {
        final item = Map<String, dynamic>.from(queue[i]);
        try {
          await _replayItem(item);
          ConnectivityService().reportNetworkSuccess();

          final payload = Map<String, dynamic>.from(item['payload'] as Map);
          final targetId = payload['id']?.toString();
          if (targetId != null && targetId.isNotEmpty) {
            // Remove deleted expense from cached snapshot before pruning its tombstone mirror.
            if (item['type'] == 'expense' && item['operation'] == 'delete') {
              final rid = payload['restaurant_id']?.toString() ?? '';
              if (rid.isNotEmpty) {
                await removeSnapshotRow('expenses', rid, targetId);
              }
            }
            syncedIds.add(targetId);
          }

          // Enqueue inventory deduction automatically when kitchen order enters prep/done
          final needsDeduct = item['type'] == 'kitchen_order' &&
              payload['_deductInventory'] == true &&
              targetId != null;
          if (needsDeduct) {
            queue.add({
              'id': 'deduct_$targetId',
              'type': 'deduct_inventory',
              'operation': 'invoke',
              'payload': {'order_id': targetId},
              'timestamp': DateTime.now().millisecondsSinceEpoch,
              'seq': (prefs.getInt(_seqKey) ?? 0) + 1,
              'retries': 0,
            });
          }
        } catch (err) {
          final retries = ((item['retries'] as num?)?.toInt() ?? 0) + 1;
          lastSyncError.value = err.toString();
          if (retries >= maxRetries) {
            deadLetters.add({
              ...item,
              'retries': retries,
              'dead_letter_reason': err.toString(),
              'failed_at': DateTime.now().toIso8601String(),
            });
          } else {
            item['retries'] = retries;
            remaining.add(item);
          }
        }
      }

      await prefs.setString(_queueKey, jsonEncode(remaining));
      await prefs.setString(_deadLetterKey, jsonEncode(deadLetters));
      pendingCount.value = remaining.length;
      deadLetterCount.value = deadLetters.length;

      if (syncedIds.isNotEmpty) {
        await _pruneMirrorsSyncedToServer(syncedIds);
      }
    } catch (e) {
      lastSyncError.value = e.toString();
      debugPrint('[OfflineSync] flushQueue error: $e');
    } finally {
      _isFlushing = false;
      isSyncing.value = false;
    }
  }

  Future<void> clearDeadLetters() async {
    final prefs = await _prefs;
    await prefs.remove(_deadLetterKey);
    deadLetterCount.value = 0;
  }

  /// Retries dead-letter items by moving them back into the active queue.
  Future<void> retryDeadLetters() async {
    final prefs = await _prefs;
    final dead = _decodeList(prefs.getString(_deadLetterKey));
    if (dead.isEmpty) return;
    final queue = _decodeList(prefs.getString(_queueKey));
    for (final d in dead) {
      d['retries'] = 0;
      d.remove('dead_letter_reason');
      d.remove('failed_at');
      queue.add(d);
    }
    await prefs.setString(_queueKey, jsonEncode(queue));
    await prefs.remove(_deadLetterKey);
    pendingCount.value = queue.length;
    deadLetterCount.value = 0;
    await flushQueue(force: true);
  }

  Map<String, dynamic> _stripInternalKeys(Map<String, dynamic> payload) {
    final clean = <String, dynamic>{};
    payload.forEach((key, value) {
      if (!key.startsWith('_')) {
        clean[key] = value;
      }
    });
    return clean;
  }

  static String? _normalizeKitchenOrderType(dynamic raw) {
    if (raw == null) return null;
    final norm = raw.toString().trim().toLowerCase();
    switch (norm) {
      case 'non-chargeable':
      case 'non_chargeable':
      case 'nc':
        return 'nc';
      case 'dine-in':
      case 'dine in':
      case 'dine_in':
        return 'dine_in';
      case 'take-away':
      case 'take_away':
      case 'takeaway':
        return 'takeaway';
      case 'room-service':
      case 'room service':
      case 'room_service':
        return 'room_service';
      default:
        return norm.isEmpty ? null : norm;
    }
  }

  static const List<String> _extendedOrderGstColumns = [
    'gst_rate',
    'prices_include_tax',
    'gst_registration_type',
    'buyer_gstin',
  ];

  static bool _isMissingOrderGstColError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('42703') ||
        msg.contains('pgrst204') ||
        (msg.contains('schema cache') &&
            (msg.contains('gst_rate') ||
                msg.contains('prices_include_tax') ||
                msg.contains('gst_registration_type') ||
                msg.contains('buyer_gstin') ||
                msg.contains('tax_amount'))) ||
        (msg.contains('column') &&
            msg.contains('does not exist') &&
            (msg.contains('gst_rate') ||
                msg.contains('prices_include_tax') ||
                msg.contains('gst_registration_type') ||
                msg.contains('buyer_gstin') ||
                msg.contains('tax_amount')));
  }

  Future<void> _replayOrderWithGstFallback(
    String operation,
    Map<String, dynamic> clean,
  ) async {
    final client = SupabaseConfig.client;
    Future<void> exec(Map<String, dynamic> candidate) async {
      if (operation == 'update' && candidate['id'] != null) {
        final id = candidate['id'].toString();
        final updateFields = Map<String, dynamic>.from(candidate)..remove('id');
        await client.from('orders').update(updateFields).eq('id', id);
      } else {
        await client.from('orders').upsert(candidate, onConflict: 'id');
      }
    }

    try {
      await exec(clean);
    } catch (e) {
      if (!_isMissingOrderGstColError(e)) rethrow;
      final tier1 = Map<String, dynamic>.from(clean);
      bool droppedExtended = false;
      for (final col in _extendedOrderGstColumns) {
        if (tier1.containsKey(col)) {
          tier1.remove(col);
          droppedExtended = true;
        }
      }
      if (droppedExtended) {
        try {
          await exec(tier1);
          return;
        } catch (e2) {
          if (!_isMissingOrderGstColError(e2)) rethrow;
        }
      }
      if (tier1.containsKey('tax_amount')) {
        tier1.remove('tax_amount');
        await exec(tier1);
        return;
      }
      rethrow;
    }
  }

  Future<void> _replayItem(Map<String, dynamic> item) async {
    final type = item['type']?.toString() ?? '';
    final operation = item['operation']?.toString() ?? 'upsert';
    final rawPayload = Map<String, dynamic>.from(item['payload'] as Map? ?? {});
    final clean = _stripInternalKeys(rawPayload);
    final client = SupabaseConfig.client;

    switch (type) {
      case 'order':
        await _replayOrderWithGstFallback(operation, clean);
        break;

      case 'kitchen_order':
        if (clean.containsKey('order_type') && clean['order_type'] != null) {
          clean['order_type'] = _normalizeKitchenOrderType(clean['order_type']);
        }
        if (rawPayload['_updateByOrderId'] != null) {
          final orderId = rawPayload['_updateByOrderId'].toString();
          await client
              .from('kitchen_orders')
              .update(clean)
              .eq('order_id', orderId);
        } else if (rawPayload['_completeByTable'] != null &&
            clean['restaurant_id'] != null) {
          await client
              .from('kitchen_orders')
              .update({
                'status': 'completed',
                'bumped_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('restaurant_id', clean['restaurant_id'].toString())
              .eq('table_number', rawPayload['_completeByTable'].toString())
              .neq('status', 'completed');
        } else if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client.from('kitchen_orders').update(updateFields).eq('id', id);
          // Reconcile linked parent order status from current sibling ticket states on replay.
          final parentOrderId = rawPayload['_reconcileParentOrderId']?.toString();
          if (parentOrderId != null && parentOrderId.isNotEmpty) {
            final siblings = await client
                .from('kitchen_orders')
                .select('id, status, bumped_at')
                .eq('order_id', parentOrderId);
            final list = List<Map<String, dynamic>>.from(siblings);
            final hasActivePrep = list.any((s) {
              if ((s['bumped_at']?.toString() ?? '').isNotEmpty) return false;
              final st = (s['status'] ?? '').toString().toLowerCase();
              return st == 'new' ||
                  st == 'pending' ||
                  st == 'cooking' ||
                  st == 'preparing';
            });
            final hasReady = list.any((s) {
              if ((s['bumped_at']?.toString() ?? '').isNotEmpty) return false;
              return (s['status'] ?? '').toString().toLowerCase() == 'ready';
            });
            final nextParentStatus =
                hasActivePrep ? 'preparing' : (hasReady ? 'ready' : 'completed');
            await client
                .from('orders')
                .update({
                  'status': nextParentStatus,
                  'updated_at': DateTime.now().toUtc().toIso8601String(),
                })
                .eq('id', parentOrderId);
          }
        } else {
          await client.from('kitchen_orders').upsert(clean, onConflict: 'id');
        }
        break;

      case 'pos_transaction':
        if (rawPayload['_updateByOrderId'] != null) {
          final orderId = rawPayload['_updateByOrderId'].toString();
          final updateFields = Map<String, dynamic>.from(clean)
            ..remove('id')
            ..remove('order_id');
          await client
              .from('pos_transactions')
              .update(updateFields)
              .eq('order_id', orderId);
        } else if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client
              .from('pos_transactions')
              .update(updateFields)
              .eq('id', id);
        } else {
          await client.from('pos_transactions').upsert(clean, onConflict: 'id');
        }
        break;

      case 'bill_cancellation_log':
        if (clean['id'] != null) {
          await client
              .from('bill_cancellation_logs')
              .upsert(clean, onConflict: 'id');
        } else {
          await client.from('bill_cancellation_logs').insert(clean);
        }
        break;

      case 'restaurant_table':
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client
              .from('restaurant_tables')
              .update(updateFields)
              .eq('id', id);
        } else {
          await client
              .from('restaurant_tables')
              .upsert(clean, onConflict: 'id');
        }
        break;

      case 'menu_item':
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client.from('menu_items').update(updateFields).eq('id', id);
        } else {
          await client.from('menu_items').upsert(clean, onConflict: 'id');
        }
        break;

      case 'inventory_item':
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client
              .from('inventory_items')
              .update(updateFields)
              .eq('id', id);
        } else {
          await client.from('inventory_items').upsert(clean, onConflict: 'id');
        }
        break;

      case 'inventory_transaction':
        await client.from('inventory_transactions').insert(clean);
        break;

      case 'deduct_inventory':
        final orderId = clean['order_id']?.toString();
        if (orderId != null && orderId.isNotEmpty) {
          await client.functions.invoke(
            'deduct-inventory-on-prep',
            body: {'order_id': orderId},
          );
        }
        break;

      case 'customer':
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client.from('customers').update(updateFields).eq('id', id);
        } else {
          await client.from('customers').upsert(clean, onConflict: 'id');
        }
        break;

      case 'loyalty_transaction':
        await client
            .from('loyalty_transactions')
            .upsert(clean, onConflict: 'id');
        break;

      case 'staff_member':
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client.from('staff').update(updateFields).eq('id', id);
        } else {
          await client.from('staff').upsert(clean, onConflict: 'id');
        }
        break;

      case 'staff_shift':
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          await client.from('shifts').update(updateFields).eq('id', id);
        } else {
          await client.from('shifts').upsert(clean, onConflict: 'id');
        }
        break;

      case 'staff_clock_entry':
        final action = rawPayload['_action']?.toString();
        if (operation == 'update' && clean['id'] != null) {
          final id = clean['id'].toString();
          final updateFields = Map<String, dynamic>.from(clean)..remove('id');
          final incomingNote = updateFields['notes']?.toString().trim() ?? '';
          if (incomingNote.isNotEmpty) {
            try {
              final existingRow = await client
                  .from('staff_time_clock')
                  .select('notes')
                  .eq('id', id)
                  .maybeSingle();
              final prevNote =
                  existingRow?['notes']?.toString().trim() ?? '';
              if (prevNote.isNotEmpty && !prevNote.contains(incomingNote)) {
                updateFields['notes'] = '$prevNote | $incomingNote';
              }
            } catch (_) {}
          }
          await client
              .from('staff_time_clock')
              .update(updateFields)
              .eq('id', id);
        } else {
          await client.from('staff_time_clock').upsert(clean, onConflict: 'id');
        }
        final staffId = clean['staff_id']?.toString();
        if (staffId != null && staffId.isNotEmpty && action != null) {
          await client
              .from('staff')
              .update({'status': action == 'in' ? 'working' : 'active'})
              .eq('id', staffId);
        }
        break;

      case 'table_reservation':
        await _upsertOrUpdateTable(client, 'table_reservations', operation, clean);
        break;

      case 'waitlist_entry':
        await _upsertOrUpdateTable(client, 'waitlist', operation, clean);
        break;

      case 'aggregator_order':
        final aggId = clean['aggregator_order_id']?.toString();
        if (operation == 'update' && aggId != null && aggId.isNotEmpty) {
          final fields = Map<String, dynamic>.from(clean)
            ..remove('aggregator_order_id')
            ..remove('id');
          await client
              .from('aggregator_orders')
              .update(fields)
              .eq('aggregator_order_id', aggId);
        } else {
          await _upsertOrUpdateTable(client, 'aggregator_orders', operation, clean);
        }
        break;

      case 'aggregator_store':
        await _upsertOrUpdateTable(client, 'aggregator_stores', operation, clean);
        break;

      case 'room':
        if (operation == 'update' && clean['id'] != null) {
          final expectedStatus = clean.remove('expected_status')?.toString();
          final disallowStatus = clean.remove('disallow_status')?.toString();
          final disallowStatusesRaw = clean.remove('disallow_statuses');
          final roomId = clean.remove('id');
          var query = client.from('rooms').update(clean).eq('id', roomId);
          if (expectedStatus != null && expectedStatus.isNotEmpty) {
            query = query.eq('status', expectedStatus);
          }
          if (disallowStatus != null && disallowStatus.isNotEmpty) {
            query = query.neq('status', disallowStatus);
          }
          if (disallowStatusesRaw is List) {
            for (final s in disallowStatusesRaw) {
              final val = s?.toString() ?? '';
              if (val.isNotEmpty) {
                query = query.neq('status', val);
              }
            }
          }
          await query;
        } else {
          await _upsertOrUpdateTable(client, 'rooms', operation, clean);
        }
        break;

      case 'room_reservation':
        await _upsertOrUpdateTable(client, 'reservations', operation, clean);
        break;

      case 'room_food_order':
        await _upsertOrUpdateTable(client, 'room_food_orders', operation, clean);
        break;

      case 'housekeeping_schedule':
        await _upsertOrUpdateTable(
          client,
          'room_cleaning_schedules',
          operation,
          clean,
        );
        break;

      case 'room_maintenance':
        await _upsertOrUpdateTable(
          client,
          'room_maintenance_requests',
          operation,
          clean,
        );
        break;

      case 'lost_found_item':
        await _upsertOrUpdateTable(
          client,
          'lost_found_items',
          operation,
          clean,
        );
        break;

      case 'expense':
        if (operation == 'delete' && clean['id'] != null) {
          await client.from('expenses').delete().eq('id', clean['id']);
        } else {
          await _upsertOrUpdateTable(client, 'expenses', operation, clean);
        }
        break;

      case 'supplier':
        await _upsertOrUpdateTable(client, 'suppliers', operation, clean);
        break;

      case 'supplier_order':
        await _upsertOrUpdateTable(client, 'supplier_orders', operation, clean);
        break;

      case 'promotion_campaign':
        await _upsertOrUpdateTable(
          client,
          'promotion_campaigns',
          operation,
          clean,
        );
        break;

      case 'sent_promotion':
        await _upsertOrUpdateTable(client, 'sent_promotions', operation, clean);
        break;

      case 'role':
        await _upsertOrUpdateTable(client, 'roles', operation, clean);
        break;

      case 'profile':
        await _upsertOrUpdateTable(client, 'profiles', operation, clean);
        break;

      case 'audit_log':
        await client.from('audit_logs').insert(clean);
        break;

      case 'cash_drawer_reconciliation':
        await _upsertOrUpdateTable(
          client,
          'cash_drawer_reconciliations',
          operation,
          clean,
        );
        break;

      case 'table_shift':
        final rid = clean['restaurant_id']?.toString() ?? '';
        final fId = clean['from_table_id']?.toString() ?? '';
        final tId = clean['to_table_id']?.toString() ?? '';
        if (rid.isNotEmpty && fId.isNotEmpty && tId.isNotEmpty) {
          await TableShiftService.executeOnlineShift(
            restaurantId: rid,
            fromTableId: fId,
            fromTableName: clean['from_table_name']?.toString() ?? '',
            toTableId: tId,
            toTableName: clean['to_table_name']?.toString() ?? '',
            mode: clean['mode']?.toString() ?? 'shift',
            vacatedStatus: clean['vacated_status']?.toString() ?? 'available',
            kitchenOrderId: clean['kitchen_order_id']?.toString(),
            reason: clean['reason']?.toString(),
          );
        }
        break;
    }
  }

  Future<void> _upsertOrUpdateTable(
    dynamic client,
    String table,
    String operation,
    Map<String, dynamic> clean,
  ) async {
    if (operation == 'update' && clean['id'] != null) {
      final id = clean['id'].toString();
      final updateFields = Map<String, dynamic>.from(clean)..remove('id');
      await client.from(table).update(updateFields).eq('id', id);
    } else {
      await client.from(table).upsert(clean, onConflict: 'id');
    }
  }
}
