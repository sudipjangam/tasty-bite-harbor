import 'dart:async';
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

class HousekeepingScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialSchedules;
  final List<Map<String, dynamic>>? initialMaintenance;

  const HousekeepingScreen({
    super.key,
    this.initialSchedules,
    this.initialMaintenance,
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
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialSchedules != null || widget.initialMaintenance != null) {
      _schedules = widget.initialSchedules ?? [];
      _maintenance = widget.initialMaintenance ?? [];
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    _tabController.dispose();
    super.dispose();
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
            callback: (_) => _loadAll(),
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
            callback: (_) => _loadAll(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[HousekeepingScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    List<Map<String, dynamic>> schRows = [];
    List<Map<String, dynamic>> mntRows = [];
    List<Map<String, dynamic>> roomRows = [];

    var sOk = false;
    var mOk = false;
    var rOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final sRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_cleaning_schedules')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('scheduled_date', ascending: false),
            );
            schRows = List<Map<String, dynamic>>.from(sRes);
            sOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('room_cleaning_schedules', rid, schRows)
                  .catchError((Object e) {
                debugPrint('[HousekeepingScreen] schedules snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[HousekeepingScreen] schedules load error: $e');
          }
        }(),
        () async {
          try {
            final mRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_maintenance_requests')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            mntRows = List<Map<String, dynamic>>.from(mRes);
            mOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('room_maintenance_requests', rid, mntRows)
                  .catchError((Object e) {
                debugPrint('[HousekeepingScreen] maintenance snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[HousekeepingScreen] maintenance load error: $e');
          }
        }(),
        () async {
          try {
            final rRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('rooms')
                  .select('id, name, status')
                  .eq('restaurant_id', rid)
                  .order('name'),
            );
            roomRows = List<Map<String, dynamic>>.from(rRes);
            rOk = true;
            // Dedicated key so trimmed rooms rows never clobber full rooms cache
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('housekeeping_rooms', rid, roomRows)
                  .catchError((Object e) {
                debugPrint('[HousekeepingScreen] rooms snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[HousekeepingScreen] rooms load error: $e');
          }
        }(),
      ]);
      if (sOk || mOk || rOk) {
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
      roomRows = await OfflineSyncManager()
          .loadSnapshot('housekeeping_rooms', rid);
      if (roomRows.isEmpty) {
        roomRows = await OfflineSyncManager().loadSnapshot('rooms', rid);
      }
    }

    schRows = await OfflineSyncManager()
        .mergeWithMirrors('room_cleaning_schedules', rid, schRows);
    mntRows = await OfflineSyncManager()
        .mergeWithMirrors('room_maintenance_requests', rid, mntRows);

    if (!mounted) return;
    setState(() {
      _schedules = schRows;
      _maintenance = mntRows;
      _rooms = roomRows;
      _loading = false;
    });
  }

  Future<void> _updateScheduleStatus(
    Map<String, dynamic> task,
    String nextStatus,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = task['id'].toString();
    final roomId = task['room_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'status': nextStatus,
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('room_cleaning_schedules')
            .update({'status': nextStatus, 'updated_at': nowIso})
            .eq('id', id);
        if (nextStatus == 'completed' && roomId != null && roomId.isNotEmpty) {
          await SupabaseConfig.client
              .from('rooms')
              .update({'status': 'available', 'updated_at': nowIso})
              .eq('id', roomId);
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager().upsertLocalMirror(
      'room_cleaning_schedules',
      rid,
      {...task, ...payload},
    );
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'housekeeping_schedule',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) setState(() => task['status'] = nextStatus);
  }

  Future<void> _updateMaintenanceStatus(
    Map<String, dynamic> req,
    String nextStatus,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = req['id'].toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'status': nextStatus,
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('room_maintenance_requests')
            .update({'status': nextStatus, 'updated_at': nowIso})
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager().upsertLocalMirror(
      'room_maintenance_requests',
      rid,
      {...req, ...payload},
    );
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'room_maintenance',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) setState(() => req['status'] = nextStatus);
  }

  Future<void> _openCreateScheduleDialog() async {
    final rid = AccessController().restaurantId ?? '';
    String? roomId = _rooms.isNotEmpty ? _rooms.first['id']?.toString() : null;
    var cleaningType = 'turnover';
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: const Text('Schedule Room Cleaning'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                  onChanged: (v) => setModalState(() => roomId = v),
                ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: cleaningType,
                decoration: const InputDecoration(labelText: 'Cleaning Type'),
                items: const ['turnover', 'deep_clean', 'touch_up']
                    .map((t) => DropdownMenuItem(
                        value: t, child: Text(t.replaceAll('_', ' ').toUpperCase())))
                    .toList(),
                onChanged: (v) => setModalState(() => cleaningType = v ?? 'turnover'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (roomId == null) return;
                Navigator.pop(dCtx, true);
              },
              child: const Text('Schedule'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty && roomId != null) {
      final now = DateTime.now();
      final nowIso = now.toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'room_id': roomId,
        'cleaning_type': cleaningType,
        'scheduled_date': DateFormat('yyyy-MM-dd').format(now),
        'scheduled_time': DateFormat('HH:mm').format(now),
        'estimated_duration': 30,
        'status': 'pending',
        'priority': 'normal',
        if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
        'created_at': nowIso,
        'updated_at': nowIso,
      };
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
      await OfflineSyncManager()
          .upsertLocalMirror('room_cleaning_schedules', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'housekeeping_schedule',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _schedules.insert(0, payload));
    }
    notesCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roomById = {
      for (final r in _rooms) r['id'].toString(): r['name'].toString()
    };

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Housekeeping',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadAll,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          IconButton(
            tooltip: 'Schedule Cleaning',
            onPressed: _openCreateScheduleDialog,
            icon: const Icon(LucideIcons.plus, size: 20),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Cleaning (${_schedules.length})'),
            Tab(text: 'Maintenance (${_maintenance.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCleaningList(context, roomById),
                      _buildMaintenanceList(context, roomById),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCleaningList(
    BuildContext context,
    Map<String, String> roomById,
  ) {
    if (_schedules.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreateScheduleDialog,
          icon: const Icon(LucideIcons.sparkles, size: 16),
          label: const Text('Schedule Room Clean'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _schedules.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final task = _schedules[idx];
        final st = (task['status'] ?? 'pending').toString();
        final roomName = roomById[task['room_id']?.toString() ?? ''] ?? 'Room';
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$roomName • ${(task['cleaning_type'] ?? 'turnover').toString().toUpperCase()}',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${task['scheduled_date'] ?? ''} ${task['scheduled_time'] ?? ''} • ${st.toUpperCase()}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (st == 'pending')
                ElevatedButton(
                  onPressed: () => _updateScheduleStatus(task, 'in_progress'),
                  child: const Text('Start'),
                )
              else if (st == 'in_progress')
                ElevatedButton(
                  onPressed: () => _updateScheduleStatus(task, 'completed'),
                  child: const Text('Complete'),
                )
              else
                const Icon(LucideIcons.checkCircle2, color: AppColors.success),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMaintenanceList(
    BuildContext context,
    Map<String, String> roomById,
  ) {
    if (_maintenance.isEmpty) {
      return Center(
        child: Text(
          'No maintenance requests.',
          style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _maintenance.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final req = _maintenance[idx];
        final st = (req['status'] ?? 'open').toString();
        final roomName = roomById[req['room_id']?.toString() ?? ''] ?? 'Room';
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$roomName • ${req['request_type'] ?? 'Issue'}',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      req['description']?.toString() ?? '',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (st != 'resolved' && st != 'completed')
                OutlinedButton(
                  onPressed: () => _updateMaintenanceStatus(req, 'resolved'),
                  child: const Text('Resolve'),
                )
              else
                const Icon(LucideIcons.checkCircle2, color: AppColors.success),
            ],
          ),
        );
      },
    );
  }
}
