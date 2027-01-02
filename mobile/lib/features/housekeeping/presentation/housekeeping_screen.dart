import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/theme/app_theme.dart';

const _swNavyDark = Color(0xFF0F2547);
const _swNavy = Color(0xFF1E3A8A);
const _swBlue = Color(0xFF1D4ED8);
const _swOrange = Color(0xFFEA580C);
const _swEmerald = Color(0xFF059669);
const _swAmber = Color(0xFFD97706);
const _swRose = Color(0xFFE11D48);

const List<({String name, List<String> items})> _hkChecklistPhases = [
  (
    name: 'Strip & Clear',
    items: [
      'Empty bins & collect dirty linens',
      'Check under bed, drawers & closet for lost items',
    ],
  ),
  (
    name: 'Bedroom Clean',
    items: [
      'Make bed with fresh linens',
      'Dust & sanitize remote, switches & handles',
      'Restock amenities & check safe',
    ],
  ),
  (
    name: 'Bathroom Clean',
    items: [
      'Deep clean toilet, shower & sink',
      'Polish mirrors & chrome',
      'Stock fresh towels & toiletries',
    ],
  ),
  (
    name: 'Final Touches',
    items: [
      'Mop floor & set AC to 22°C',
      'Final visual check from doorway',
    ],
  ),
];

String formatHkCleaningType(String? raw) {
  final t = (raw ?? 'standard').toLowerCase();
  if (t == 'post_checkout' || t == 'checkout' || t == 'turnover') {
    return 'Post-Checkout';
  }
  if (t == 'deep' || t == 'deep_clean') return 'Deep Clean';
  if (t == 'maintenance') return 'Maintenance';
  if (t == 'touch_up') return 'Touch-Up';
  return 'Standard';
}

String normalizeHkMaintStatus(String? raw) {
  final s = (raw ?? 'open').toLowerCase();
  if (s == 'pending' || s == 'open') return 'open';
  if (s == 'in_progress') return 'in_progress';
  if (s == 'resolved' || s == 'completed') return 'completed';
  return 'closed';
}

int countHkChecklistDone(dynamic raw) {
  if (raw is! List) return 0;
  return raw
      .whereType<Map>()
      .where((e) => e['checked'] == true || e['skipped'] == true)
      .length;
}

class HousekeepingScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialSchedules;
  final List<Map<String, dynamic>>? initialMaintenance;
  final List<Map<String, dynamic>>? initialRooms;
  final List<Map<String, dynamic>>? initialLostFound;

  const HousekeepingScreen({
    super.key,
    this.initialSchedules,
    this.initialMaintenance,
    this.initialRooms,
    this.initialLostFound,
  });

  @override
  State<HousekeepingScreen> createState() => _HousekeepingScreenState();
}

class _HousekeepingScreenState extends State<HousekeepingScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  late final TabController _tabController;
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _maintenance = [];
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _lostFound = [];
  bool _loading = false;
  RealtimeChannel? _channel;

  bool get _hasInjectedData =>
      widget.initialSchedules != null ||
      widget.initialMaintenance != null ||
      widget.initialRooms != null ||
      widget.initialLostFound != null;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    if (_hasInjectedData) {
      _schedules =
          (widget.initialSchedules ?? []).map((e) => Map<String, dynamic>.from(e)).toList();
      _maintenance =
          (widget.initialMaintenance ?? []).map((e) => Map<String, dynamic>.from(e)).toList();
      _rooms =
          (widget.initialRooms ?? []).map((e) => Map<String, dynamic>.from(e)).toList();
      _lostFound =
          (widget.initialLostFound ?? []).map((e) => Map<String, dynamic>.from(e)).toList();
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    _tabController.dispose();
    super.dispose();
  }

  void _scheduleRealtimeReload() {
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_loadAll(silent: true));
    });
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('housekeeping_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'room_cleaning_schedules',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'room_maintenance_requests',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'lost_found_items',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[HousekeepingScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> schRows = [];
    List<Map<String, dynamic>> mntRows = [];
    List<Map<String, dynamic>> roomRows = [];
    List<Map<String, dynamic>> staffRows = [];
    List<Map<String, dynamic>> lfRows = [];

    var sOk = false, mOk = false, rOk = false, lfOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_cleaning_schedules')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('scheduled_date', ascending: false),
            );
            schRows = List<Map<String, dynamic>>.from(res);
            sOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('room_cleaning_schedules', rid, schRows)
                  .catchError((_) {}),
            );
          } catch (e) {
            firstErr ??= e;
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_maintenance_requests')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            mntRows = List<Map<String, dynamic>>.from(res);
            mOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('room_maintenance_requests', rid, mntRows)
                  .catchError((_) {}),
            );
          } catch (e) {
            firstErr ??= e;
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('rooms')
                  .select('id, name, status, price')
                  .eq('restaurant_id', rid)
                  .order('name'),
            );
            roomRows = List<Map<String, dynamic>>.from(res);
            rOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('housekeeping_rooms', rid, roomRows)
                  .catchError((_) {}),
            );
          } catch (e) {
            firstErr ??= e;
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff')
                  .select('id, first_name, last_name')
                  .eq('restaurant_id', rid)
                  .eq('status', 'active')
                  .order('first_name'),
            );
            staffRows = List<Map<String, dynamic>>.from(res);
          } catch (_) {}
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('lost_found_items')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            lfRows = List<Map<String, dynamic>>.from(res);
            lfOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('lost_found_items', rid, lfRows)
                  .catchError((_) {}),
            );
          } catch (e) {
            firstErr ??= e;
          }
        }(),
      ]);

      if (sOk || mOk || rOk || lfOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!sOk) {
      schRows = await OfflineSyncManager()
          .loadSnapshot('room_cleaning_schedules', rid);
    }
    if (!mOk) {
      mntRows = await OfflineSyncManager()
          .loadSnapshot('room_maintenance_requests', rid);
    }
    if (!rOk) {
      roomRows = await OfflineSyncManager().loadSnapshot('housekeeping_rooms', rid);
      if (roomRows.isEmpty) {
        roomRows = await OfflineSyncManager().loadSnapshot('rooms', rid);
      }
    }
    if (!lfOk) {
      lfRows = await OfflineSyncManager().loadSnapshot('lost_found_items', rid);
    }

    schRows = await OfflineSyncManager()
        .mergeWithMirrors('room_cleaning_schedules', rid, schRows);
    mntRows = await OfflineSyncManager()
        .mergeWithMirrors('room_maintenance_requests', rid, mntRows);
    lfRows = await OfflineSyncManager()
        .mergeWithMirrors('lost_found_items', rid, lfRows);

    if (!mounted) return;
    setState(() {
      _schedules = schRows;
      _maintenance = mntRows;
      _rooms = roomRows;
      _staff = staffRows;
      _lostFound = lfRows;
      _loading = false;
    });
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: isError ? _swRose : _swNavyDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _updateSchedule(
    Map<String, dynamic> task,
    Map<String, dynamic> patch, {
    String? setRoomStatus,
    String? toastMsg,
  }) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty && !_hasInjectedData) return;
    final id = task['id'].toString();
    final roomId = task['room_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      ...patch,
      'updated_at': nowIso,
    };

    if (!_hasInjectedData) {
      var taskQueued = false;
      var roomQueued = false;
      var roomUpdatedOnline = true;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('room_cleaning_schedules')
              .update({...patch, 'updated_at': nowIso})
              .eq('id', id);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          taskQueued = true;
        }
        final currentRoomStatus = roomId != null && roomId.isNotEmpty
            ? (_rooms
                    .where((r) => r['id']?.toString() == roomId)
                    .map((r) => r['status']?.toString().toLowerCase() ?? '')
                    .firstOrNull ??
                '')
            : '';
        final canUpdateRoomLocal = currentRoomStatus != 'occupied' &&
            !(setRoomStatus == 'available' && currentRoomStatus == 'maintenance');

        if (setRoomStatus != null && roomId != null && roomId.isNotEmpty && canUpdateRoomLocal) {
          try {
            var roomQuery = SupabaseConfig.client
                .from('rooms')
                .update({'status': setRoomStatus, 'updated_at': nowIso})
                .eq('id', roomId)
                .neq('status', 'occupied');
            if (setRoomStatus == 'available') {
              roomQuery = roomQuery.neq('status', 'maintenance');
            }
            final res = await roomQuery.select('id');
            roomUpdatedOnline = res.isNotEmpty;
          } catch (_) {
            roomQueued = true;
          }
        }
      } else {
        taskQueued = true;
        final currentRoomStatus = roomId != null && roomId.isNotEmpty
            ? (_rooms
                    .where((r) => r['id']?.toString() == roomId)
                    .map((r) => r['status']?.toString().toLowerCase() ?? '')
                    .firstOrNull ??
                '')
            : '';
        final canQueueRoom = currentRoomStatus != 'occupied' &&
            !(setRoomStatus == 'available' && currentRoomStatus == 'maintenance');
        if (setRoomStatus != null && roomId != null && roomId.isNotEmpty && canQueueRoom) {
          roomQueued = true;
        }
      }

      if (taskQueued) {
        await OfflineSyncManager().upsertLocalMirror(
          'room_cleaning_schedules',
          rid,
          {...task, ...payload},
        );
        await OfflineSyncManager().enqueueWrite(
          type: 'housekeeping_schedule',
          operation: 'update',
          payload: payload,
        );
      } else {
        final nextSch = _schedules
            .map((s) => s['id']?.toString() == id ? {...s, ...patch} : s)
            .toList();
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('room_cleaning_schedules', rid, nextSch)
              .catchError((_) {}),
        );
      }
      if (roomQueued && roomId != null && roomId.isNotEmpty && setRoomStatus != null) {
        await OfflineSyncManager().enqueueWrite(
          type: 'room',
          operation: 'update',
          payload: {
            'id': roomId,
            'restaurant_id': rid,
            'status': setRoomStatus,
            if (setRoomStatus == 'available')
              'disallow_statuses': ['occupied', 'maintenance']
            else
              'disallow_status': 'occupied',
            'updated_at': nowIso,
          },
        );
      }
      final roomStatusNow = roomId != null && roomId.isNotEmpty
          ? (_rooms
                  .where((r) => r['id']?.toString() == roomId)
                  .map((r) => r['status']?.toString().toLowerCase() ?? '')
                  .firstOrNull ??
              '')
          : '';
      final shouldApplyRoom = setRoomStatus != null &&
          roomId != null &&
          roomStatusNow != 'occupied' &&
          !(setRoomStatus == 'available' && roomStatusNow == 'maintenance') &&
          (roomQueued || roomUpdatedOnline);
      if (shouldApplyRoom) {
        final nextRooms = _rooms
            .map((r) => r['id']?.toString() == roomId ? {...r, 'status': setRoomStatus} : r)
            .toList();
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('housekeeping_rooms', rid, nextRooms)
              .catchError((_) {}),
        );
      }
      if (!mounted) return;
      setState(() {
        task.addAll(patch);
        if (shouldApplyRoom) {
          for (final r in _rooms) {
            if (r['id']?.toString() == roomId) r['status'] = setRoomStatus;
          }
        }
      });
      if (toastMsg != null) {
        _toast(setRoomStatus != null && !roomQueued && !roomUpdatedOnline
            ? (roomStatusNow == 'maintenance' && setRoomStatus == 'available'
                ? 'Task saved, room stayed in maintenance'
                : 'Task saved, room stayed occupied')
            : toastMsg);
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      task.addAll(patch);
      if (setRoomStatus != null && roomId != null) {
        for (final r in _rooms) {
          if (r['id']?.toString() == roomId) r['status'] = setRoomStatus;
        }
      }
    });
    if (toastMsg != null) _toast(toastMsg);
  }

  Future<void> _updateRoomStatusDirect(Map<String, dynamic> room, String status) async {
    final rid = AccessController().restaurantId ?? '';
    final roomId = room['id'].toString();
    final prevStatus = (room['status'] ?? 'cleaning').toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': roomId,
      'restaurant_id': rid,
      'status': status,
      'expected_status': prevStatus,
      'updated_at': nowIso,
    };
    var queued = false;
    var matchedOnline = true;
    if (!_hasInjectedData) {
      if (rid.isEmpty) return;
      if (ConnectivityService().isOnline.value) {
        try {
          final res = await SupabaseConfig.client
              .from('rooms')
              .update({'status': status, 'updated_at': nowIso})
              .eq('id', roomId)
              .eq('status', prevStatus)
              .select('id');
          matchedOnline = res.isNotEmpty;
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      if (!queued && !matchedOnline) {
        _toast('${room['name']} status changed elsewhere — refreshing', isError: true);
        unawaited(_loadAll());
        return;
      }
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'room',
          operation: 'update',
          payload: payload,
        );
      }
      final updatedRooms = _rooms
          .map((r) => r['id']?.toString() == roomId ? {...r, 'status': status} : r)
          .toList();
      unawaited(
        OfflineSyncManager()
            .saveSnapshot('housekeeping_rooms', rid, updatedRooms)
            .catchError((_) {}),
      );
    }
    if (!mounted) return;
    setState(() => room['status'] = status);
    _toast(
      queued
          ? '${room['name']} queued (${status == 'available' ? 'Ready' : status})'
          : '${room['name']} marked ${status == 'available' ? 'Ready' : status}',
    );
  }

  Future<void> _updateMaintenanceStatus(
    Map<String, dynamic> req,
    String nextStatus, {
    bool unlockRoom = false,
  }) async {
    final rid = AccessController().restaurantId ?? '';
    final id = req['id'].toString();
    final roomId = req['room_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'id': id,
      'restaurant_id': rid,
      'status': nextStatus,
      if (nextStatus == 'completed') 'completed_date': nowIso,
      'updated_at': nowIso,
    };

    var roomUnlocked = unlockRoom;
    if (!_hasInjectedData) {
      if (rid.isEmpty) return;
      var ticketQueued = false;
      var roomQueued = false;
      var roomMatchedOnline = true;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('room_maintenance_requests')
              .update({
                'status': nextStatus,
                if (nextStatus == 'completed') 'completed_date': nowIso,
                'updated_at': nowIso,
              })
              .eq('id', id);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          ticketQueued = true;
        }
        if (unlockRoom && roomId != null && roomId.isNotEmpty) {
          try {
            final res = await SupabaseConfig.client
                .from('rooms')
                .update({'status': 'available', 'updated_at': nowIso})
                .eq('id', roomId)
                .eq('status', 'maintenance')
                .select('id');
            roomMatchedOnline = res.isNotEmpty;
          } catch (_) {
            roomQueued = true;
          }
        }
      } else {
        ticketQueued = true;
        if (unlockRoom && roomId != null && roomId.isNotEmpty) {
          roomQueued = true;
        }
      }

      if (ticketQueued) {
        await OfflineSyncManager().upsertLocalMirror(
          'room_maintenance_requests',
          rid,
          {...req, ...payload},
        );
        await OfflineSyncManager().enqueueWrite(
          type: 'room_maintenance',
          operation: 'update',
          payload: payload,
        );
      } else {
        final nextMaint = _maintenance
            .map((m) => m['id']?.toString() == id ? {...m, ...payload} : m)
            .toList();
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('room_maintenance_requests', rid, nextMaint)
              .catchError((_) {}),
        );
      }
      if (roomQueued && roomId != null && roomId.isNotEmpty) {
        await OfflineSyncManager().enqueueWrite(
          type: 'room',
          operation: 'update',
          payload: {
            'id': roomId,
            'restaurant_id': rid,
            'status': 'available',
            'expected_status': 'maintenance',
            'updated_at': nowIso,
          },
        );
      }
      roomUnlocked = unlockRoom && (roomQueued || roomMatchedOnline);
      if (roomUnlocked && roomId != null) {
        final nextRooms = _rooms
            .map((r) => r['id']?.toString() == roomId ? {...r, 'status': 'available'} : r)
            .toList();
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('housekeeping_rooms', rid, nextRooms)
              .catchError((_) {}),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      req['status'] = nextStatus;
      if (roomUnlocked && roomId != null) {
        for (final r in _rooms) {
          if (r['id']?.toString() == roomId) r['status'] = 'available';
        }
      }
    });
    _toast(nextStatus == 'completed'
        ? (roomUnlocked ? 'Ticket resolved & room unlocked' : 'Ticket completed')
        : 'Ticket started');
  }

  Future<void> _createMaintenanceTicket({
    required String roomId,
    required String title,
    String requestType = 'other',
    String priority = 'high',
    double? estCost,
    bool lockRoom = false,
  }) async {
    final rid = AccessController().restaurantId ?? '';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'id': _uuid.v4(),
      'restaurant_id': rid,
      'room_id': roomId,
      'title': title.trim(),
      'description': title.trim(),
      'request_type': requestType,
      'priority': priority,
      'status': 'open',
      if (estCost != null && estCost > 0) 'estimated_cost': estCost,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    var roomLocked = lockRoom;
    if (!_hasInjectedData) {
      if (rid.isEmpty) return;
      var ticketQueued = false;
      var roomQueued = false;
      var roomMatchedOnline = true;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('room_maintenance_requests')
              .insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          ticketQueued = true;
        }
        if (lockRoom) {
          try {
            final res = await SupabaseConfig.client
                .from('rooms')
                .update({'status': 'maintenance', 'updated_at': nowIso})
                .eq('id', roomId)
                .neq('status', 'occupied')
                .select('id');
            roomMatchedOnline = res.isNotEmpty;
          } catch (_) {
            roomQueued = true;
          }
        }
      } else {
        ticketQueued = true;
        final isOccupiedLocal = _rooms.any(
          (r) =>
              r['id']?.toString() == roomId &&
              r['status']?.toString().toLowerCase() == 'occupied',
        );
        if (lockRoom && !isOccupiedLocal) roomQueued = true;
      }
      if (ticketQueued) {
        await OfflineSyncManager()
            .upsertLocalMirror('room_maintenance_requests', rid, payload);
        await OfflineSyncManager().enqueueWrite(
          type: 'room_maintenance',
          operation: 'upsert',
          payload: payload,
        );
      } else {
        final nextMaint = [
          payload,
          ..._maintenance.where((m) => m['id']?.toString() != payload['id']),
        ];
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('room_maintenance_requests', rid, nextMaint)
              .catchError((_) {}),
        );
      }
      if (roomQueued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'room',
          operation: 'update',
          payload: {
            'id': roomId,
            'restaurant_id': rid,
            'status': 'maintenance',
            'disallow_status': 'occupied',
            'updated_at': nowIso,
          },
        );
      }
      final isOccupiedLocal = _rooms.any(
        (r) =>
            r['id']?.toString() == roomId &&
            r['status']?.toString().toLowerCase() == 'occupied',
      );
      roomLocked = lockRoom && !isOccupiedLocal && (roomQueued || roomMatchedOnline);
      if (roomLocked) {
        final nextRooms = _rooms
            .map((r) => r['id']?.toString() == roomId ? {...r, 'status': 'maintenance'} : r)
            .toList();
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('housekeeping_rooms', rid, nextRooms)
              .catchError((_) {}),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _maintenance.removeWhere((m) => m['id']?.toString() == payload['id']);
      _maintenance.insert(0, payload);
      if (roomLocked) {
        for (final r in _rooms) {
          if (r['id']?.toString() == roomId) r['status'] = 'maintenance';
        }
      }
    });
    _toast(roomLocked
        ? 'Ticket logged & room locked'
        : lockRoom
            ? 'Ticket logged (room stayed occupied)'
            : 'Maintenance ticket created');
  }

  Future<void> _createLostFoundItem({
    required String itemName,
    String? roomId,
    String? roomName,
  }) async {
    final rid = AccessController().restaurantId ?? '';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final payload = <String, dynamic>{
      'id': _uuid.v4(),
      'restaurant_id': rid,
      'room_id': roomId,
      'item_name': itemName.trim(),
      'found_location': roomName ?? 'Guest Room',
      'found_date': today,
      'status': 'stored',
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    if (!_hasInjectedData) {
      if (rid.isEmpty) return;
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('lost_found_items').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      // Only keep pending mirror when write failed / queued offline; refresh snapshot on online success
      if (queued) {
        await OfflineSyncManager()
            .upsertLocalMirror('lost_found_items', rid, payload);
        await OfflineSyncManager().enqueueWrite(
          type: 'lost_found_item',
          operation: 'upsert',
          payload: payload,
        );
      } else {
        final nextLf = [
          payload,
          ..._lostFound.where((i) => i['id']?.toString() != payload['id']),
        ];
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('lost_found_items', rid, nextLf)
              .catchError((_) {}),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _lostFound.removeWhere((i) => i['id']?.toString() == payload['id']);
      _lostFound.insert(0, payload);
    });
    _toast('Lost item logged to L&F');
  }

  Future<void> _claimLostItem(Map<String, dynamic> item) async {
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark Item Claimed'),
        content: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(labelText: 'Guest Name *'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            style: ElevatedButton.styleFrom(backgroundColor: _swEmerald),
            child: const Text('Confirm Claim', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    final guestName = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true || guestName.isEmpty) return;

    final rid = AccessController().restaurantId ?? '';
    final itemId = item['id'].toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final patch = {
      'status': 'claimed',
      'claimed_by': guestName,
      'claimed_date': nowIso,
      'updated_at': nowIso,
    };
    var queued = false;
    if (!_hasInjectedData) {
      if (rid.isEmpty) return;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('lost_found_items')
              .update(patch)
              .eq('id', itemId);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      if (queued) {
        await OfflineSyncManager().upsertLocalMirror(
          'lost_found_items',
          rid,
          {...item, ...patch},
        );
        await OfflineSyncManager().enqueueWrite(
          type: 'lost_found_item',
          operation: 'update',
          payload: {
            'id': itemId,
            'restaurant_id': rid,
            ...patch,
          },
        );
      } else {
        final nextLf = _lostFound
            .map((l) => l['id']?.toString() == itemId ? {...l, ...patch} : l)
            .toList();
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('lost_found_items', rid, nextLf)
              .catchError((_) {}),
        );
      }
    }
    if (!mounted) return;
    setState(() => item.addAll(patch));
    _toast(queued ? 'Claim queued for $guestName' : 'Returned to $guestName');
  }

  Future<void> _openCreateScheduleSheet({String? prefillRoomId}) async {
    String? roomId =
        prefillRoomId ?? (_rooms.isNotEmpty ? _rooms.first['id']?.toString() : null);
    var type = 'standard';
    var priority = 'normal';
    final notesCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Schedule Cleaning Task',
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 12),
              if (_rooms.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: roomId,
                  decoration: const InputDecoration(labelText: 'Room *'),
                  items: _rooms
                      .map((r) => DropdownMenuItem(
                            value: r['id'].toString(),
                            child: Text(r['name'].toString()),
                          ))
                      .toList(),
                  onChanged: (v) => setSheet(() => roomId = v),
                ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Cleaning Type'),
                items: const [
                  DropdownMenuItem(value: 'standard', child: Text('Standard')),
                  DropdownMenuItem(value: 'post_checkout', child: Text('Post-Checkout')),
                  DropdownMenuItem(value: 'deep', child: Text('Deep Clean')),
                ],
                onChanged: (v) => setSheet(() => type = v ?? 'standard'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: const [
                  DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                  DropdownMenuItem(value: 'high', child: Text('High')),
                  DropdownMenuItem(value: 'normal', child: Text('Normal')),
                ],
                onChanged: (v) => setSheet(() => priority = v ?? 'normal'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: roomId == null ? null : () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _swOrange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Add Task', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );

    final notes = notesCtrl.text.trim();
    notesCtrl.dispose();
    if (ok != true || roomId == null) return;

    final rid = AccessController().restaurantId ?? '';
    final now = DateTime.now();
    final nowIso = now.toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'id': _uuid.v4(),
      'restaurant_id': rid,
      'room_id': roomId,
      'cleaning_type': type,
      'scheduled_date': DateFormat('yyyy-MM-dd').format(now),
      'scheduled_time': DateFormat('HH:mm').format(now),
      'estimated_duration': 30,
      'status': 'pending',
      'priority': priority,
      if (notes.isNotEmpty) 'notes': notes,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    if (!_hasInjectedData) {
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('room_cleaning_schedules')
              .insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      if (queued) {
        await OfflineSyncManager()
            .upsertLocalMirror('room_cleaning_schedules', rid, payload);
        await OfflineSyncManager().enqueueWrite(
          type: 'housekeeping_schedule',
          operation: 'upsert',
          payload: payload,
        );
      } else {
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('room_cleaning_schedules', rid, [payload, ..._schedules])
              .catchError((_) {}),
        );
      }
    }
    if (!mounted) return;
    setState(() => _schedules.insert(0, payload));
    _toast('Cleaning task scheduled');
  }

  Future<void> _openCreateMaintSheet({String? prefillRoomId}) async {
    String? roomId =
        prefillRoomId ?? (_rooms.isNotEmpty ? _rooms.first['id']?.toString() : null);
    var reqType = 'plumbing';
    var priority = 'high';
    var lockRoom = false;
    final titleCtrl = TextEditingController();
    final costCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Log Maintenance Ticket',
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 12),
                if (_rooms.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: roomId,
                    decoration: const InputDecoration(labelText: 'Room *'),
                    items: _rooms
                        .map((r) => DropdownMenuItem(
                              value: r['id'].toString(),
                              child: Text(r['name'].toString()),
                            ))
                        .toList(),
                    onChanged: (v) => setSheet(() => roomId = v),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Issue Title *'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: reqType,
                        decoration: const InputDecoration(labelText: 'Category'),
                        items: const [
                          DropdownMenuItem(value: 'plumbing', child: Text('Plumbing')),
                          DropdownMenuItem(value: 'electrical', child: Text('Electrical')),
                          DropdownMenuItem(value: 'hvac', child: Text('AC / HVAC')),
                          DropdownMenuItem(value: 'furniture', child: Text('Furniture')),
                          DropdownMenuItem(value: 'other', child: Text('Other')),
                        ],
                        onChanged: (v) => setSheet(() => reqType = v ?? 'plumbing'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: priority,
                        decoration: const InputDecoration(labelText: 'Priority'),
                        items: const [
                          DropdownMenuItem(value: 'high', child: Text('High')),
                          DropdownMenuItem(value: 'medium', child: Text('Medium')),
                          DropdownMenuItem(value: 'low', child: Text('Low')),
                        ],
                        onChanged: (v) => setSheet(() => priority = v ?? 'high'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: costCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Est. Cost (₹)'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: lockRoom,
                  onChanged: (v) => setSheet(() => lockRoom = v),
                  title: const Text('Mark room Out of Service',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 8),
                ElevatedButton(
                  onPressed: () {
                    if (roomId == null || titleCtrl.text.trim().isEmpty) return;
                    Navigator.pop(ctx, true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _swOrange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Create Ticket', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final title = titleCtrl.text.trim();
    final cost = double.tryParse(costCtrl.text.trim());
    titleCtrl.dispose();
    costCtrl.dispose();
    if (ok == true && roomId != null && title.isNotEmpty) {
      await _createMaintenanceTicket(
        roomId: roomId!,
        title: title,
        requestType: reqType,
        priority: priority,
        estCost: cost,
        lockRoom: lockRoom,
      );
    }
  }

  Future<void> _openChecklistSheet(Map<String, dynamic> task, String roomName) async {
    final map = <String, String>{};
    if (task['checklist_completed'] is List) {
      for (final item in (task['checklist_completed'] as List).whereType<Map>()) {
        final k = item['key']?.toString();
        if (k != null) {
          map[k] = item['skipped'] == true
              ? 'na'
              : (item['checked'] == true ? 'checked' : '');
        }
      }
    }
    final issueCtrl = TextEditingController();
    final lostCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final done = map.values.where((v) => v == 'checked' || v == 'na').length;
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: [_swNavyDark, _swNavy, _swBlue]),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$roomName • Checklist',
                              style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(LucideIcons.x, color: Colors.white),
                          ),
                        ],
                      ),
                      Text(
                        'Optional ($done/10 done) — Mark Ready anytime',
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: done / 10,
                          minHeight: 6,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation<Color>(_swOrange),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      for (var pi = 0; pi < _hkChecklistPhases.length; pi++) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6, top: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _hkChecklistPhases[pi].name.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              TextButton(
                                onPressed: () => setSheet(() {
                                  for (var ii = 0;
                                      ii < _hkChecklistPhases[pi].items.length;
                                      ii++) {
                                    final k = '$pi-$ii';
                                    if (map[k] != 'na') map[k] = 'checked';
                                  }
                                }),
                                child: const Text('All Done', style: TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ),
                        for (var ii = 0; ii < _hkChecklistPhases[pi].items.length; ii++)
                          Builder(builder: (_) {
                            final k = '$pi-$ii';
                            final v = map[k] ?? '';
                            return CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: v == 'checked',
                              onChanged: (checked) => setSheet(
                                () => map[k] = checked == true ? 'checked' : '',
                              ),
                              title: Text(
                                _hkChecklistPhases[pi].items[ii],
                                style: TextStyle(
                                  fontSize: 13,
                                  decoration: v.isNotEmpty
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              secondary: TextButton(
                                onPressed: () => setSheet(
                                  () => map[k] = v == 'na' ? '' : 'na',
                                ),
                                child: Text(v == 'na' ? 'Undo' : 'N/A',
                                    style: const TextStyle(fontSize: 11)),
                              ),
                            );
                          }),
                      ],
                      const Divider(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: issueCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Report Broken Item',
                                hintText: 'e.g., Shower leak',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () async {
                              final txt = issueCtrl.text.trim();
                              if (txt.isEmpty) return;
                              issueCtrl.clear();
                              await _createMaintenanceTicket(
                                roomId: task['room_id'].toString(),
                                title: txt,
                              );
                            },
                            style: ElevatedButton.styleFrom(backgroundColor: _swOrange),
                            child: const Text('Log', style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: lostCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Log Lost & Found',
                                hintText: 'e.g., Phone charger',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () async {
                              final txt = lostCtrl.text.trim();
                              if (txt.isEmpty) return;
                              lostCtrl.clear();
                              await _createLostFoundItem(
                                itemName: txt,
                                roomId: task['room_id']?.toString(),
                                roomName: roomName,
                              );
                            },
                            style: ElevatedButton.styleFrom(backgroundColor: _swNavy),
                            child: const Text('Log', style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    14,
                    10,
                    14,
                    MediaQuery.of(ctx).padding.bottom + 14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final checklist = _serializeChecklist(map);
                            Navigator.pop(ctx);
                            await _updateSchedule(
                              task,
                              {
                                'status': 'inspected',
                                'checklist_completed': checklist,
                              },
                              toastMsg: '$roomName sent to Inspect',
                            );
                          },
                          child: const Text('Send Inspect'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final checklist = _serializeChecklist(map);
                            Navigator.pop(ctx);
                            await _updateSchedule(
                              task,
                              {
                                'status': 'completed',
                                'checklist_completed': checklist,
                                'actual_end_time': DateTime.now().toUtc().toIso8601String(),
                              },
                              setRoomStatus: 'available',
                              toastMsg: '$roomName marked Ready',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _swEmerald,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(LucideIcons.checkCircle2, size: 16),
                          label: const Text('Mark Ready'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    issueCtrl.dispose();
    lostCtrl.dispose();
  }

  List<Map<String, dynamic>> _serializeChecklist(Map<String, String> map) {
    final out = <Map<String, dynamic>>[];
    for (var pi = 0; pi < _hkChecklistPhases.length; pi++) {
      for (var ii = 0; ii < _hkChecklistPhases[pi].items.length; ii++) {
        final k = '$pi-$ii';
        final st = map[k] ?? '';
        out.add({
          'key': k,
          'phase': _hkChecklistPhases[pi].name,
          'item': _hkChecklistPhases[pi].items[ii],
          'checked': st == 'checked',
          'skipped': st == 'na',
        });
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final roomById = {
      for (final r in _rooms) r['id'].toString(): r['name'].toString(),
    };
    final staffById = {
      for (final s in _staff)
        s['id'].toString(): '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim(),
    };
    final activeTasks = _schedules
        .where((s) => !['completed', 'cancelled'].contains((s['status'] ?? '').toString()))
        .toList();
    final openMaintCount = _maintenance
        .where((m) => ['open', 'in_progress'].contains(normalizeHkMaintStatus(m['status']?.toString())))
        .length;
    final readyCount = _rooms
        .where((r) => (r['status'] ?? 'available').toString().toLowerCase() == 'available')
        .length;
    final readyPct = _rooms.isEmpty ? 0 : ((readyCount / _rooms.length) * 100).round();

    return Scaffold(
      backgroundColor: context.bgColor,
      body: Column(
        children: [
          // Curved Swadeshi Navy Hero
          Container(
            padding: EdgeInsets.fromLTRB(
              14,
              MediaQuery.of(context).padding.top + 8,
              14,
              14,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_swNavyDark, _swNavy, _swBlue],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    if (Navigator.of(context).canPop())
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(LucideIcons.arrowLeft, color: Colors.white, size: 20),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Housekeeping',
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const Text(
                            'Room Ops & Turnover',
                            style: TextStyle(fontSize: 11, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: CustomPaint(
                        painter: _ReadinessRingPainter(readyPct / 100),
                        child: Center(
                          child: Text(
                            '$readyPct%',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _loadAll,
                      icon: const Icon(LucideIcons.refreshCw, color: Colors.white, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _heroStat('Tasks', '${activeTasks.length}'),
                    const SizedBox(width: 8),
                    _heroStat('Maint.', '$openMaintCount'),
                    const SizedBox(width: 8),
                    _heroStat('Ready', '$readyCount/${_rooms.length}'),
                  ],
                ),
              ],
            ),
          ),

          const OfflineStatusBanner(),

          // 4 Lucide Pill Tabs
          Container(
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: _swOrange,
                borderRadius: BorderRadius.circular(10),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              labelColor: Colors.white,
              unselectedLabelColor: context.mutedTextColor,
              labelStyle: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
              tabs: const [
                Tab(height: 36, text: 'Tasks'),
                Tab(height: 36, text: 'Board'),
                Tab(height: 36, text: 'Maint.'),
                Tab(height: 36, text: 'L&F'),
              ],
            ),
          ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildTasksTab(context, roomById, staffById),
                      _buildBoardTab(context),
                      _buildMaintTab(context, roomById),
                      _buildLostFoundTab(context, roomById),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          if (_tabController.index == 2) {
            _openCreateMaintSheet();
          } else if (_tabController.index == 3) {
            _openQuickLostItemSheet();
          } else {
            _openCreateScheduleSheet();
          }
        },
        backgroundColor: _swOrange,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus, size: 18),
        label: const Text('Add', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _heroStat(String label, String val) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              val,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickLostItemSheet() async {
    final nameCtrl = TextEditingController();
    String? roomId = _rooms.isNotEmpty ? _rooms.first['id']?.toString() : null;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Log Lost & Found Item',
                style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Item Name *'),
              ),
              const SizedBox(height: 10),
              if (_rooms.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: roomId,
                  decoration: const InputDecoration(labelText: 'Room'),
                  items: _rooms
                      .map((r) => DropdownMenuItem(
                            value: r['id'].toString(),
                            child: Text(r['name'].toString()),
                          ))
                      .toList(),
                  onChanged: (v) => setSheet(() => roomId = v),
                ),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () {
                  if (nameCtrl.text.trim().isEmpty) return;
                  Navigator.pop(ctx, true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _swNavy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Save Item'),
              ),
            ],
          ),
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok == true && name.isNotEmpty) {
      final rName = _rooms
          .firstWhere((r) => r['id']?.toString() == roomId, orElse: () => {})['name']
          ?.toString();
      await _createLostFoundItem(itemName: name, roomId: roomId, roomName: rName);
    }
  }

  Widget _buildTasksTab(
    BuildContext context,
    Map<String, String> roomById,
    Map<String, String> staffById,
  ) {
    if (_schedules.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreateScheduleSheet,
          style: ElevatedButton.styleFrom(
            backgroundColor: _swOrange,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(LucideIcons.sparkles, size: 16),
          label: const Text('Schedule Room Clean'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
      itemCount: _schedules.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final task = _schedules[idx];
        final st = (task['status'] ?? 'pending').toString();
        final prio = (task['priority'] ?? 'normal').toString().toLowerCase();
        final roomName = roomById[task['room_id']?.toString() ?? ''] ?? 'Room';
        final staffName = staffById[task['assigned_staff_id']?.toString() ?? ''] ?? 'Unassigned';
        final done = countHkChecklistDone(task['checklist_completed']);
        final barColor = st == 'completed'
            ? _swEmerald
            : prio == 'urgent'
                ? _swRose
                : st == 'inspected'
                    ? _swAmber
                    : _swNavy;

        return Container(
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Container(height: 4, color: barColor),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                roomName,
                                style: GoogleFonts.poppins(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                '${formatHkCleaningType(task['cleaning_type']?.toString())} • ${task['scheduled_date'] ?? ''} ${task['scheduled_time'] ?? ''}',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: barColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            st == 'completed'
                                ? 'READY'
                                : st == 'inspected'
                                    ? 'INSPECT'
                                    : prio == 'urgent'
                                        ? 'URGENT'
                                        : st.toUpperCase().replaceAll('_', ' '),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: barColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(LucideIcons.user, size: 13, color: context.mutedTextColor),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            staffName,
                            style: TextStyle(fontSize: 12, color: context.mutedTextColor),
                          ),
                        ),
                        Text(
                          '$done/10 checks',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (done / 10).clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: context.borderColor,
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                    if (st != 'completed' && st != 'cancelled') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (st == 'pending')
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => _updateSchedule(
                                  task,
                                  {
                                    'status': 'in_progress',
                                    'actual_start_time': DateTime.now().toUtc().toIso8601String(),
                                  },
                                  toastMsg: 'Started $roomName',
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _swNavy,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Start',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                              ),
                            ),
                          if (st == 'pending') const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => _updateSchedule(
                                task,
                                {
                                  'status': 'completed',
                                  'actual_end_time': DateTime.now().toUtc().toIso8601String(),
                                },
                                setRoomStatus: 'available',
                                toastMsg: '$roomName marked Ready',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _swEmerald,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                st == 'inspected' ? 'Approve' : 'Mark Ready',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openChecklistSheet(task, roomName),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Icon(LucideIcons.clipboardCheck, size: 16),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBoardTab(BuildContext context) {
    if (_rooms.isEmpty) {
      return Center(
        child: Text(
          'No rooms loaded.',
          style: TextStyle(color: context.mutedTextColor),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.25,
      ),
      itemCount: _rooms.length,
      itemBuilder: (_, idx) {
        final room = _rooms[idx];
        final st = (room['status'] ?? 'available').toString().toLowerCase();
        final color = st == 'occupied'
            ? _swNavy
            : st == 'cleaning'
                ? _swAmber
                : st == 'maintenance'
                    ? _swRose
                    : _swEmerald;
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (st == 'cleaning' || st == 'maintenance') {
              _updateRoomStatusDirect(room, 'available');
            } else if (st == 'available') {
              _openCreateScheduleSheet(prefillRoomId: room['id'].toString());
            }
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  room['name']?.toString() ?? 'Room',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                Text(
                  st == 'available' ? 'READY' : st.toUpperCase(),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color),
                ),
                Text(
                  st == 'cleaning' || st == 'maintenance'
                      ? 'Tap to mark Ready'
                      : st == 'available'
                          ? 'Tap to schedule'
                          : 'Guest in-house',
                  style: TextStyle(fontSize: 10, color: context.mutedTextColor),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMaintTab(BuildContext context, Map<String, String> roomById) {
    if (_maintenance.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreateMaintSheet,
          style: ElevatedButton.styleFrom(
            backgroundColor: _swOrange,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(LucideIcons.wrench, size: 16),
          label: const Text('Log Maintenance Ticket'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
      itemCount: _maintenance.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final req = _maintenance[idx];
        final st = normalizeHkMaintStatus(req['status']?.toString());
        final roomId = req['room_id']?.toString() ?? '';
        final roomName = roomById[roomId] ?? 'Room';
        final roomLocked = _rooms.any((r) =>
            r['id']?.toString() == roomId &&
            (r['status'] ?? '').toString().toLowerCase() == 'maintenance');
        final est = req['estimated_cost'];

        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      req['title']?.toString() ?? req['request_type']?.toString() ?? 'Issue',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  Text(
                    st.toUpperCase().replaceAll('_', ' '),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: st == 'completed'
                          ? _swEmerald
                          : st == 'in_progress'
                              ? _swNavy
                              : _swOrange,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '$roomName • ${req['request_type'] ?? 'other'}${est != null ? ' • Est ₹$est' : ''}',
                style: TextStyle(fontSize: 11, color: context.mutedTextColor),
              ),
              if ((req['description']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  req['description'].toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: context.textColor),
                ),
              ],
              if (st != 'completed') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (st == 'open')
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _updateMaintenanceStatus(req, 'in_progress'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _swNavy,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Start Work', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    if (st == 'in_progress')
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _updateMaintenanceStatus(
                            req,
                            'completed',
                            unlockRoom: roomLocked,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _swEmerald,
                            foregroundColor: Colors.white,
                          ),
                          child: Text(
                            roomLocked ? 'Done & Unlock Room' : 'Complete',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildLostFoundTab(BuildContext context, Map<String, String> roomById) {
    if (_lostFound.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openQuickLostItemSheet,
          style: ElevatedButton.styleFrom(
            backgroundColor: _swNavy,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(LucideIcons.packageSearch, size: 16),
          label: const Text('Log Lost Item'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
      itemCount: _lostFound.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final item = _lostFound[idx];
        final st = (item['status'] ?? 'stored').toString().toLowerCase();
        final loc = roomById[item['room_id']?.toString() ?? ''] ??
            item['found_location']?.toString() ??
            'Hotel';

        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['item_name']?.toString() ?? 'Item',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '$loc • ${item['found_date'] ?? ''}',
                      style: TextStyle(fontSize: 11, color: context.mutedTextColor),
                    ),
                  ],
                ),
              ),
              if (st == 'stored')
                ElevatedButton(
                  onPressed: () => _claimLostItem(item),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _swEmerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Claim', style: TextStyle(fontSize: 12)),
                )
              else
                Text(
                  st.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _swEmerald,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ReadinessRingPainter extends CustomPainter {
  final double progress;
  _ReadinessRingPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 3;
    final bg = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    final fg = Paint()
      ..color = _swOrange
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, bg);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(covariant _ReadinessRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
