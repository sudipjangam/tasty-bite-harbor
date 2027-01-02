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
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';

class ReservationsScreen extends StatefulWidget {
  final int initialTab;
  final List<Map<String, dynamic>>? initialTableReservations;
  final List<Map<String, dynamic>>? initialWaitlist;
  final List<Map<String, dynamic>>? initialRoomReservations;

  const ReservationsScreen({
    super.key,
    this.initialTab = 0,
    this.initialTableReservations,
    this.initialWaitlist,
    this.initialRoomReservations,
  });

  @override
  State<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends State<ReservationsScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _tableReservations = [];
  List<Map<String, dynamic>> _waitlist = [];
  List<Map<String, dynamic>> _roomReservations = [];
  List<Map<String, dynamic>> _tables = [];
  String _searchQuery = '';
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    if (widget.initialTableReservations != null ||
        widget.initialWaitlist != null ||
        widget.initialRoomReservations != null) {
      _tableReservations = widget.initialTableReservations ?? [];
      _waitlist = widget.initialWaitlist ?? [];
      _roomReservations = widget.initialRoomReservations ?? [];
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
    _searchController.dispose();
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
          .channel('reservations_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'table_reservations',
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
            table: 'waitlist',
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
            table: 'reservations',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[ReservationsScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> trRows = [];
    List<Map<String, dynamic>> wlRows = [];
    List<Map<String, dynamic>> rrRows = [];
    List<Map<String, dynamic>> tblRows = [];

    var trOk = false;
    var wlOk = false;
    var rrOk = false;
    var tbOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final trRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('table_reservations')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('reservation_date', ascending: false),
            );
            trRows = List<Map<String, dynamic>>.from(trRes);
            trOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('table_reservations', rid, trRows)
                  .catchError((Object e) {
                debugPrint('[ReservationsScreen] table_reservations cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[ReservationsScreen] table_reservations error: $e');
          }
        }(),
        () async {
          try {
            final wlRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('waitlist')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            wlRows = List<Map<String, dynamic>>.from(wlRes);
            wlOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('waitlist', rid, wlRows)
                  .catchError((Object e) {
                debugPrint('[ReservationsScreen] waitlist cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[ReservationsScreen] waitlist error: $e');
          }
        }(),
        () async {
          try {
            final rrRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('reservations')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('start_time', ascending: false),
            );
            rrRows = List<Map<String, dynamic>>.from(rrRes);
            rrOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('reservations', rid, rrRows)
                  .catchError((Object e) {
                debugPrint('[ReservationsScreen] reservations cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[ReservationsScreen] reservations error: $e');
          }
        }(),
        () async {
          try {
            final tbRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('restaurant_tables')
                  .select('id, name, capacity, status')
                  .eq('restaurant_id', rid)
                  .order('name'),
            );
            tblRows = List<Map<String, dynamic>>.from(tbRes);
            tbOk = true;
            // Dedicated snapshot key so trimmed rows never overwrite full POS/Tables cache
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('reservations_tables', rid, tblRows)
                  .catchError((Object e) {
                debugPrint('[ReservationsScreen] tables cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[ReservationsScreen] tables error: $e');
          }
        }(),
      ]);
      if (trOk || wlOk || rrOk || tbOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!trOk) {
      trRows = await OfflineSyncManager().loadSnapshot('table_reservations', rid);
    }
    if (!wlOk) {
      wlRows = await OfflineSyncManager().loadSnapshot('waitlist', rid);
    }
    if (!rrOk) {
      rrRows = await OfflineSyncManager().loadSnapshot('reservations', rid);
    }
    if (!tbOk) {
      tblRows = await OfflineSyncManager()
          .loadSnapshot('reservations_tables', rid);
      if (tblRows.isEmpty) {
        tblRows = await OfflineSyncManager().loadSnapshot('restaurant_tables', rid);
      }
    }

    trRows = await OfflineSyncManager()
        .mergeWithMirrors('table_reservations', rid, trRows);
    wlRows = await OfflineSyncManager().mergeWithMirrors('waitlist', rid, wlRows);
    rrRows =
        await OfflineSyncManager().mergeWithMirrors('reservations', rid, rrRows);

    if (!mounted) return;
    setState(() {
      _tableReservations = trRows;
      _waitlist = wlRows;
      _roomReservations = rrRows;
      _tables = tblRows;
      _loading = false;
    });
  }

  Future<void> _updateTableReservationStatus(
    Map<String, dynamic> item,
    String nextStatus,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = item['id'].toString();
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
            .from('table_reservations')
            .update({'status': nextStatus, 'updated_at': nowIso})
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager()
        .upsertLocalMirror('table_reservations', rid, {...item, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'table_reservation',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) {
      setState(() => item['status'] = nextStatus);
    }
  }

  Future<void> _updateWaitlistStatus(
    Map<String, dynamic> item,
    String nextStatus,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = item['id'].toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'status': nextStatus,
      if (nextStatus == 'seated') 'seated_time': nowIso,
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('waitlist')
            .update({
              'status': nextStatus,
              if (nextStatus == 'seated') 'seated_time': nowIso,
              'updated_at': nowIso,
            })
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager()
        .upsertLocalMirror('waitlist', rid, {...item, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'waitlist_entry',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) {
      setState(() => item['status'] = nextStatus);
    }
  }

  Future<void> _openCreateReservationSheet() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var partySize = 4;
    var timeStr = '19:30';
    var selectedDate = DateTime.now();
    String? tableId = _tables.isNotEmpty ? _tables.first['id']?.toString() : null;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (mCtx) => StatefulBuilder(
        builder: (mCtx, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(mCtx).bottom),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: mCtx.cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'New Table Reservation',
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: mCtx.textColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Guest Name *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone Number'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: partySize,
                          decoration: const InputDecoration(labelText: 'Guests'),
                          items: [1, 2, 3, 4, 5, 6, 8, 10, 12]
                              .map((n) => DropdownMenuItem(value: n, child: Text('$n Guests')))
                              .toList(),
                          onChanged: (v) => setModalState(() => partySize = v ?? 4),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: timeStr,
                          decoration: const InputDecoration(labelText: 'Time Slot'),
                          items: const [
                            '12:30',
                            '13:30',
                            '18:30',
                            '19:30',
                            '20:30',
                            '21:30',
                          ]
                              .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                              .toList(),
                          onChanged: (v) => setModalState(() => timeStr = v ?? '19:30'),
                        ),
                      ),
                    ],
                  ),
                  if (_tables.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: tableId,
                      decoration: const InputDecoration(labelText: 'Assign Table'),
                      items: _tables
                          .map((t) => DropdownMenuItem(
                                value: t['id'].toString(),
                                child: Text('${t['name']} (${t['capacity']} seats)'),
                              ))
                          .toList(),
                      onChanged: (v) => setModalState(() => tableId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(labelText: 'Special Requests'),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () {
                      if (nameCtrl.text.trim().isEmpty || tableId == null) return;
                      Navigator.pop(mCtx, true);
                    },
                    child: const Text('Save Reservation'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (saved == true && rid.isNotEmpty && tableId != null) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'table_id': tableId,
        'customer_name': nameCtrl.text.trim(),
        if (phoneCtrl.text.trim().isNotEmpty) 'customer_phone': phoneCtrl.text.trim(),
        'party_size': partySize,
        'reservation_date': DateFormat('yyyy-MM-dd').format(selectedDate),
        'reservation_time': timeStr,
        'duration_minutes': 90,
        'status': 'confirmed',
        if (notesCtrl.text.trim().isNotEmpty) 'special_requests': notesCtrl.text.trim(),
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('table_reservations').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('table_reservations', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'table_reservation',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) {
        setState(() => _tableReservations.insert(0, payload));
      }
    }

    nameCtrl.dispose();
    phoneCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _openAddWaitlistDialog() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    var partySize = 2;
    var waitMins = 20;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: const Text('Add Walk-In to Waitlist'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Guest Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: partySize,
                      decoration: const InputDecoration(labelText: 'Party'),
                      items: [1, 2, 3, 4, 6, 8]
                          .map((n) => DropdownMenuItem(value: n, child: Text('$n pax')))
                          .toList(),
                      onChanged: (v) => setModalState(() => partySize = v ?? 2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: waitMins,
                      decoration: const InputDecoration(labelText: 'Est Wait'),
                      items: [10, 15, 20, 30, 45, 60]
                          .map((m) => DropdownMenuItem(value: m, child: Text('${m}m')))
                          .toList(),
                      onChanged: (v) => setModalState(() => waitMins = v ?? 20),
                    ),
                  ),
                ],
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
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.pop(dCtx, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'customer_name': nameCtrl.text.trim(),
        if (phoneCtrl.text.trim().isNotEmpty) 'customer_phone': phoneCtrl.text.trim(),
        'party_size': partySize,
        'estimated_wait_time': waitMins,
        'status': 'waiting',
        'check_in_time': nowIso,
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('waitlist').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('waitlist', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'waitlist_entry',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) {
        setState(() => _waitlist.insert(0, payload));
      }
    }

    nameCtrl.dispose();
    phoneCtrl.dispose();
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'confirmed':
      case 'seated':
      case 'checked_in':
        return AppColors.success;
      case 'waiting':
      case 'pending':
        return AppColors.warning;
      case 'cancelled':
      case 'no_show':
        return AppColors.destructive;
      default:
        return AppColors.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Reservations & Waitlist',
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
          PopupMenuButton<String>(
            icon: const Icon(LucideIcons.plus, size: 20),
            onSelected: (v) {
              if (v == 'table') _openCreateReservationSheet();
              if (v == 'waitlist') _openAddWaitlistDialog();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'table', child: Text('New Table Booking')),
              PopupMenuItem(value: 'waitlist', child: Text('Add to Waitlist')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Tables (${_tableReservations.length})'),
            Tab(text: 'Waitlist (${_waitlist.length})'),
            Tab(text: 'Rooms (${_roomReservations.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: const InputDecoration(
                hintText: 'Search guest name or phone...',
                prefixIcon: Icon(LucideIcons.search, size: 17),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildTableReservationsTab(context),
                      _buildWaitlistTab(context),
                      _buildRoomReservationsTab(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _filter(List<Map<String, dynamic>> list) {
    if (_searchQuery.trim().isEmpty) return list;
    final q = _searchQuery.trim().toLowerCase();
    return list.where((e) {
      final name = (e['customer_name'] ?? '').toString().toLowerCase();
      final phone = (e['customer_phone'] ?? '').toString().toLowerCase();
      return name.contains(q) || phone.contains(q);
    }).toList();
  }

  Widget _buildTableReservationsTab(BuildContext context) {
    final items = _filter(_tableReservations);
    if (items.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreateReservationSheet,
          icon: const Icon(LucideIcons.calendarPlus, size: 16),
          label: const Text('New Table Reservation'),
        ),
      );
    }

    return ResponsiveMasonryList<Map<String, dynamic>>(
      items: items,
      minTileWidth: 320,
      maxColumns: 3,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemBuilder: (ctx, item) {
        final status = (item['status'] ?? 'confirmed').toString();
        final color = _statusColor(status);
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: ctx.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ctx.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item['customer_name']?.toString() ?? 'Guest',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ctx.textColor,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      status.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${item['party_size'] ?? 2} Guests • ${item['reservation_date'] ?? ''} at ${item['reservation_time'] ?? ''}',
                style: GoogleFonts.inter(fontSize: 12, color: ctx.mutedTextColor),
              ),
              if (item['customer_phone'] != null)
                Text(
                  item['customer_phone'].toString(),
                  style: GoogleFonts.inter(fontSize: 12, color: ctx.mutedTextColor),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  if (status == 'pending' || status == 'confirmed')
                    OutlinedButton(
                      onPressed: () => _updateTableReservationStatus(item, 'seated'),
                      child: const Text('Seat'),
                    ),
                  if (status == 'seated')
                    OutlinedButton(
                      onPressed: () => _updateTableReservationStatus(item, 'completed'),
                      child: const Text('Complete'),
                    ),
                  if (status != 'cancelled' && status != 'completed')
                    TextButton(
                      onPressed: () => _updateTableReservationStatus(item, 'cancelled'),
                      child: const Text('Cancel'),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWaitlistTab(BuildContext context) {
    final items = _filter(_waitlist);
    if (items.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openAddWaitlistDialog,
          icon: const Icon(LucideIcons.userPlus, size: 16),
          label: const Text('Add Guest to Waitlist'),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final item = items[idx];
        final status = (item['status'] ?? 'waiting').toString();
        final color = _statusColor(status);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                child: Text(
                  '${item['party_size'] ?? 2}',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['customer_name']?.toString() ?? 'Walk-in',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      'Est. ${item['estimated_wait_time'] ?? 15}m wait • ${item['customer_phone'] ?? 'No phone'}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (status == 'waiting')
                ElevatedButton(
                  onPressed: () => _updateWaitlistStatus(item, 'seated'),
                  child: const Text('Seat'),
                )
              else
                Chip(label: Text(status.toUpperCase())),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRoomReservationsTab(BuildContext context) {
    final items = _filter(_roomReservations);
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No room bookings found.',
          style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final item = items[idx];
        final status = (item['status'] ?? 'confirmed').toString();
        final start = DateTime.tryParse(item['start_time']?.toString() ?? '')?.toLocal();
        final end = DateTime.tryParse(item['end_time']?.toString() ?? '')?.toLocal();
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.bed, size: 20, color: AppColors.info),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['customer_name']?.toString() ?? 'Room Guest',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      start != null && end != null
                          ? '${DateFormat('dd MMM').format(start)} – ${DateFormat('dd MMM').format(end)}'
                          : 'Dates pending',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              Chip(
                label: Text(
                  status.toUpperCase(),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
