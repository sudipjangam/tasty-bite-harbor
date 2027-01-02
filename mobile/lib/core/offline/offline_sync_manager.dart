import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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
  static const Duration itemReplayTimeout = Duration(seconds: 12);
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
  Timer? _retryTimer;
  // Fence timed-out replay operations until their source future settles on the server.
  final Set<String> _inFlightTimedOutKeys = {};

  // In-memory mirrors prevent repeated full-list JSON encode/decode on UI isolate.
  final Map<String, List<Map<String, dynamic>>> _snapshotCache = {};
  final Map<String, List<Map<String, dynamic>>> _mirrorCache = {};
  List<Map<String, dynamic>>? _queueCache;
  List<Map<String, dynamic>>? _deadLetterCache;
  int? _seqCache;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _refreshCounts();
  }

  Future<void> _refreshCounts() async {
    try {
      final prefs = await _prefs;
      final q = _getQueue(prefs);
      final dl = _getDeadLetters(prefs);
      pendingCount.value = q.length;
      deadLetterCount.value = dl.length;
    } catch (e) {
      debugPrint('[OfflineSync] count refresh note: $e');
    }
  }

  static List<Map<String, dynamic>> _cloneList(List<Map<String, dynamic>> src) =>
      src.map((m) => Map<String, dynamic>.from(m)).toList();

  List<Map<String, dynamic>> _getQueue(SharedPreferences prefs) {
    return _queueCache ??= _decodeList(prefs.getString(_queueKey));
  }

  List<Map<String, dynamic>> _getDeadLetters(SharedPreferences prefs) {
    return _deadLetterCache ??= _decodeList(prefs.getString(_deadLetterKey));
  }

  Future<int> _nextSeq(SharedPreferences prefs) async {
    final next = (_seqCache ?? prefs.getInt(_seqKey) ?? 0) + 1;
    _seqCache = next;
    return next;
  }

  static bool _isPermanentReplayError(Object err) {
    if (err is PostgrestException) {
      final code = (err.code ?? '').toUpperCase();
      if (code.startsWith('22')) return true;
      if (const {
        '23502',
        '23505',
        '23514',
        'PGRST100',
        'PGRST102',
      }.contains(code)) {
        return true;
      }
      return false;
    }
    if (err is FunctionException) {
      final st = err.status;
      return st == 400 || st == 404 || st == 422;
    }
    return false;
  }

  static int _computeBackoffMs(int retries) {
    final exp = retries < 1 ? 1 : (retries > 8 ? 8 : retries);
    final ms = (1 << exp) * 1000;
    return ms > 300000 ? 300000 : ms;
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
      final key = 'cache_${namespace}_$restaurantId';
      final copy = _cloneList(rows);
      _snapshotCache[key] = copy;
      final prefs = await _prefs;
      await prefs.setString(key, jsonEncode(copy));
    } catch (e) {
      debugPrint('[OfflineSync] saveSnapshot($namespace) error: $e');
    }
  }

  Future<List<Map<String, dynamic>>> loadSnapshot(
    String namespace,
    String restaurantId,
  ) async {
    try {
      final key = 'cache_${namespace}_$restaurantId';
      final cached = _snapshotCache[key];
      if (cached != null) return _cloneList(cached);
      final prefs = await _prefs;
      // Recheck after awaiting preferences so a concurrent saveSnapshot is never overwritten.
      final postAwaitCached = _snapshotCache[key];
      if (postAwaitCached != null) return _cloneList(postAwaitCached);
      final list = _decodeList(prefs.getString(key));
      _snapshotCache[key] = list;
      return _cloneList(list);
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
      final list =
          _snapshotCache[key] ??= _decodeList(prefs.getString(key));
      final id = row['id']?.toString();
      final idx =
          id != null ? list.indexWhere((r) => r['id']?.toString() == id) : -1;
      if (idx >= 0) {
        list[idx] = {...list[idx], ...row};
      } else {
        list.insert(0, Map<String, dynamic>.from(row));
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
      final list =
          _snapshotCache[key] ??= _decodeList(prefs.getString(key));
      final remaining =
          list.where((r) => r['id']?.toString() != recordId).toList();
      if (remaining.length == list.length) return;
      _snapshotCache[key] = remaining;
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
      for (final items in [_getQueue(prefs), _getDeadLetters(prefs)]) {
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
      final list = _mirrorCache[key] ??= _decodeList(prefs.getString(key));
      final id = row['id']?.toString();
      final idx = id != null ? list.indexWhere((r) => r['id']?.toString() == id) : -1;
      if (idx >= 0) {
        list[idx] = {...list[idx], ...row};
      } else {
        list.insert(0, Map<String, dynamic>.from(row));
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
      final key = 'mirror_${namespace}_$restaurantId';
      final cached = _mirrorCache[key];
      if (cached != null) return _cloneList(cached);
      final prefs = await _prefs;
      final list = _decodeList(prefs.getString(key));
      _mirrorCache[key] = list;
      return _cloneList(list);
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
      final list = _mirrorCache[key] ??= _decodeList(prefs.getString(key));
      final remaining =
          list.where((r) => r['id']?.toString() != recordId).toList();
      if (remaining.length == list.length) return;
      _mirrorCache[key] = remaining;
      await prefs.setString(key, jsonEncode(remaining));
    } catch (e) {
      debugPrint('[OfflineSync] removeLocalMirror error: $e');
    }
  }

  Future<void> _pruneMirrorsSyncedToServer(Set<String> syncedIds) async {
    if (syncedIds.isEmpty) return;
    try {
      final prefs = await _prefs;
      final writes = <Future<bool>>[];
      for (final key in prefs.getKeys()) {
        if (!key.startsWith('mirror_')) continue;
        final items = _mirrorCache[key] ??= _decodeList(prefs.getString(key));
        final remaining =
            items.where((m) => !syncedIds.contains(m['id']?.toString())).toList();
        if (remaining.length == items.length) continue;
        _mirrorCache[key] = remaining;
        writes.add(prefs.setString(key, jsonEncode(remaining)));
      }
      if (writes.isNotEmpty) {
        await Future.wait(writes);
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
    final seq = await _nextSeq(prefs);
    final id = _uuid.v4();
    final queue = _getQueue(prefs);
    queue.add({
      'id': id,
      'type': type,
      'operation': operation,
      'payload': payload,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'seq': seq,
      'retries': 0,
    });
    await Future.wait([
      prefs.setInt(_seqKey, seq),
      prefs.setString(_queueKey, jsonEncode(queue)),
    ]);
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
      final queue = _cloneList(_getQueue(prefs));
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
      final deadLetters = _cloneList(_getDeadLetters(prefs));
      final seenDeductIds = <String>{};
      final knownBatchIds = <String>{};
      for (final q in queue) {
        if (q['id'] != null) knownBatchIds.add(q['id'].toString());
        if (q['type'] == 'deduct_inventory' && q['id'] != null) {
          seenDeductIds.add(q['id'].toString());
        }
      }
      bool seqDirty = false;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final blockedRecordKeys = <String>{};

      Set<String> extractRecordKeys(Map<String, dynamic> entry) {
        final keys = <String>{};
        final p = entry['payload'];
        if (p is Map) {
          for (final k in const ['id', 'order_id', 'customer_id', 'from_table_id', 'to_table_id']) {
            final v = p[k]?.toString();
            if (v != null && v.isNotEmpty) keys.add(v);
          }
          final updateByOrder = p['_updateByOrderId']?.toString();
          if (updateByOrder != null && updateByOrder.isNotEmpty) {
            keys.add(updateByOrder);
          }
          final completeByTable = p['_completeByTable']?.toString();
          if (completeByTable != null && completeByTable.isNotEmpty) {
            keys.add('table:$completeByTable');
          }
        }
        return keys;
      }

      Future<void> checkpoint(int nextIndex) async {
        // Preserve items enqueued concurrently while awaiting network replay.
        final concurrentAdditions = (_queueCache ?? const <Map<String, dynamic>>[])
            .where((item) {
              final id = item['id']?.toString();
              return id != null && id.isNotEmpty && !knownBatchIds.contains(id);
            })
            .toList();
        final persistedQueue = <Map<String, dynamic>>[
          ...remaining,
          if (nextIndex < queue.length) ...queue.sublist(nextIndex),
          ...concurrentAdditions,
        ];
        _queueCache = persistedQueue;
        _deadLetterCache = deadLetters;
        final writes = <Future<bool>>[
          prefs.setString(_queueKey, jsonEncode(persistedQueue)),
          prefs.setString(_deadLetterKey, jsonEncode(deadLetters)),
        ];
        if (seqDirty && _seqCache != null) {
          writes.add(prefs.setInt(_seqKey, _seqCache!));
          seqDirty = false;
        }
        await Future.wait(writes);
        pendingCount.value = persistedQueue.length;
        deadLetterCount.value = deadLetters.length;
      }

      for (var i = 0; i < queue.length; i++) {
        final item = Map<String, dynamic>.from(queue[i]);
        final recordKeys = extractRecordKeys(item);
        final isBlocked = recordKeys.any(blockedRecordKeys.contains) ||
            recordKeys.any(_inFlightTimedOutKeys.contains);
        final nextRetryAt = (item['next_retry_at'] as num?)?.toInt() ?? 0;
        if (isBlocked || (!force && nextRetryAt > nowMs)) {
          blockedRecordKeys.addAll(recordKeys);
          remaining.add(item);
          continue;
        }
        Future<void>? activeReplay;
        try {
          // Never time out non-idempotent inserts or table_shift fallback to prevent duplicate rows/swaps.
          final pMap = item['payload'];
          final isIdLessCancelLog = item['type'] == 'bill_cancellation_log' &&
              (pMap is! Map || pMap['id'] == null);
          final skipTimeout = item['type'] == 'table_shift' ||
              item['type'] == 'inventory_transaction' ||
              item['type'] == 'audit_log' ||
              isIdLessCancelLog;
          if (skipTimeout) {
            await _replayItem(item);
          } else {
            activeReplay = _replayItem(item);
            await activeReplay.timeout(itemReplayTimeout);
          }
          ConnectivityService().reportNetworkSuccess();

          final payload = Map<String, dynamic>.from(item['payload'] as Map? ?? {});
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
            // Prune mirror before checkpoint removes recovery record, unless a later write shares this ID.
            final hasLaterWriteForTarget = queue
                    .skip(i + 1)
                    .any((q) => extractRecordKeys(q).contains(targetId)) ||
                remaining.any((q) => extractRecordKeys(q).contains(targetId));
            if (!hasLaterWriteForTarget) {
              await _pruneMirrorsSyncedToServer({targetId});
            }
          }

          // Enqueue inventory deduction automatically when kitchen order enters prep/done
          final needsDeduct = item['type'] == 'kitchen_order' &&
              payload['_deductInventory'] == true &&
              targetId != null;
          if (needsDeduct) {
            final deductId = 'deduct_$targetId';
            if (seenDeductIds.add(deductId)) {
              knownBatchIds.add(deductId);
              final nextSeq = await _nextSeq(prefs);
              seqDirty = true;
              queue.add({
                'id': deductId,
                'type': 'deduct_inventory',
                'operation': 'invoke',
                'payload': {'order_id': targetId},
                'timestamp': DateTime.now().millisecondsSinceEpoch,
                'seq': nextSeq,
                'retries': 0,
              });
            }
          }
          // Only checkpoint immediately after non-idempotent inserts (keeps bulk recovery linear).
          final isNonIdempotentInsert =
              item['type'] == 'inventory_transaction' ||
                  item['type'] == 'audit_log' ||
                  item['type'] == 'table_shift';
          if (isNonIdempotentInsert || i == queue.length - 1) {
            await checkpoint(i + 1);
          }
        } catch (err) {
          final retries = ((item['retries'] as num?)?.toInt() ?? 0) + 1;
          final timedOut = err is TimeoutException;
          if (timedOut && activeReplay != null) {
            _inFlightTimedOutKeys.addAll(recordKeys);
            // Consume late errors explicitly so they never leak as uncaught async exceptions.
            activeReplay.then<void>(
              (_) => _inFlightTimedOutKeys.removeAll(recordKeys),
              onError: (Object _) =>
                  _inFlightTimedOutKeys.removeAll(recordKeys),
            );
          }
          final permanent = !timedOut && _isPermanentReplayError(err);
          lastSyncError.value = err.toString();
          if (permanent || (!timedOut && retries >= maxRetries)) {
            deadLetters.add({
              ...item,
              'retries': retries,
              'dead_letter_reason': err.toString(),
              'permanent': permanent,
              'failed_at': DateTime.now().toIso8601String(),
            });
            await checkpoint(i + 1);
          } else {
            item['retries'] = retries;
            if (timedOut) item['indeterminate'] = true;
            // Longer cooldown after timeout so in-flight server work settles before retry.
            final delayMs =
                timedOut ? 30000 : _computeBackoffMs(retries);
            item['next_retry_at'] =
                DateTime.now().millisecondsSinceEpoch + delayMs;
            blockedRecordKeys.addAll(recordKeys);
            remaining.add(item);
          }
        }
      }

      await checkpoint(queue.length);

      // Schedule automatic retry when the earliest backoff window expires.
      _retryTimer?.cancel();
      _retryTimer = null;
      final pendingAfter = _queueCache ?? remaining;
      int? earliestDue;
      final checkNow = DateTime.now().millisecondsSinceEpoch;
      for (final q in pendingAfter) {
        final due = (q['next_retry_at'] as num?)?.toInt();
        if (due != null && (earliestDue == null || due < earliestDue)) {
          earliestDue = due;
        }
      }
      if (earliestDue != null) {
        final waitMs = (earliestDue - checkNow).clamp(1000, 300000);
        _retryTimer = Timer(Duration(milliseconds: waitMs), () {
          if (ConnectivityService().isOnline.value) {
            unawaited(flushQueue(force: false));
          }
        });
      }

      // Final mirror cleanup for any syncedIds without pending writes left in remaining queue.
      if (syncedIds.isNotEmpty) {
        final stillPendingIds = <String>{
          for (final q in (_queueCache ?? remaining)) ...extractRecordKeys(q),
        };
        final safeToPrune =
            syncedIds.where((id) => !stillPendingIds.contains(id)).toSet();
        if (safeToPrune.isNotEmpty) {
          await _pruneMirrorsSyncedToServer(safeToPrune);
        }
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
    _deadLetterCache = [];
    await prefs.remove(_deadLetterKey);
    deadLetterCount.value = 0;
  }

  /// Retries dead-letter items by moving them back into the active queue.
  Future<void> retryDeadLetters() async {
    final prefs = await _prefs;
    final dead = _cloneList(_getDeadLetters(prefs));
    if (dead.isEmpty) return;
    final queue = _cloneList(_getQueue(prefs));
    for (final d in dead) {
      d['retries'] = 0;
      d.remove('next_retry_at');
      d.remove('permanent');
      d.remove('dead_letter_reason');
      d.remove('failed_at');
      queue.add(d);
    }
    _queueCache = queue;
    _deadLetterCache = [];
    await Future.wait([
      prefs.setString(_queueKey, jsonEncode(queue)),
      prefs.remove(_deadLetterKey),
    ]);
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
