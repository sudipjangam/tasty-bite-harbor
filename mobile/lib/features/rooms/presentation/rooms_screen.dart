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

class RoomsScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialRooms;
  final List<Map<String, dynamic>>? initialFoodOrders;

  const RoomsScreen({
    super.key,
    this.initialRooms,
    this.initialFoodOrders,
  });

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  late final TabController _tabController;

  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _foodOrders = [];
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialRooms != null || widget.initialFoodOrders != null) {
      _rooms = widget.initialRooms ?? [];
      _foodOrders = widget.initialFoodOrders ?? [];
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
          .channel('rooms_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'rooms',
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
            table: 'room_food_orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _loadAll(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[RoomsScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    List<Map<String, dynamic>> roomRows = [];
    List<Map<String, dynamic>> orderRows = [];

    if (ConnectivityService().isOnline.value) {
      var rOk = false;
      var fOk = false;
      await Future.wait<void>([
        () async {
          try {
            final rRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('rooms')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('name'),
            );
            roomRows = List<Map<String, dynamic>>.from(rRes);
            rOk = true;
            unawaited(OfflineSyncManager().saveSnapshot('rooms', rid, roomRows));
          } catch (_) {}
        }(),
        () async {
          try {
            final fRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_food_orders')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false)
                  .limit(50),
            );
            orderRows = List<Map<String, dynamic>>.from(fRes);
            fOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('room_food_orders', rid, orderRows),
            );
          } catch (_) {}
        }(),
      ]);
      if (rOk || fOk) {
        ConnectivityService().reportNetworkSuccess();
      } else {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (roomRows.isEmpty) {
      roomRows = await OfflineSyncManager().loadSnapshot('rooms', rid);
    }
    if (orderRows.isEmpty) {
      orderRows = await OfflineSyncManager().loadSnapshot('room_food_orders', rid);
    }
    roomRows = await OfflineSyncManager().mergeWithMirrors('rooms', rid, roomRows);
    orderRows = await OfflineSyncManager()
        .mergeWithMirrors('room_food_orders', rid, orderRows);

    if (!mounted) return;
    setState(() {
      _rooms = roomRows;
      _foodOrders = orderRows;
      _loading = false;
    });
  }

  Future<void> _updateRoomStatus(Map<String, dynamic> room, String status) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = room['id'].toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'status': status,
      'updated_at': nowIso,
    };
    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('rooms')
            .update({'status': status, 'updated_at': nowIso})
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager().upsertLocalMirror('rooms', rid, {...room, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'room',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) {
      setState(() => room['status'] = status);
    }
  }

  Future<void> _advanceFoodOrder(
    Map<String, dynamic> order,
    String nextStatus,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = order['id'].toString();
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
            .from('room_food_orders')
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

    await OfflineSyncManager()
        .upsertLocalMirror('room_food_orders', rid, {...order, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'room_food_order',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) {
      setState(() => order['status'] = nextStatus);
    }
  }

  Future<void> _openAddRoomDialog() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController(text: '2500');
    var capacity = 2;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: const Text('Add Room'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Room Name / # *',
                  hintText: 'e.g. Deluxe 101',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Tariff / Night (₹)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: capacity,
                decoration: const InputDecoration(labelText: 'Capacity'),
                items: [1, 2, 3, 4, 6]
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n Guests')))
                    .toList(),
                onChanged: (v) => setModalState(() => capacity = v ?? 2),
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
              child: const Text('Create'),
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
        'name': nameCtrl.text.trim(),
        'capacity': capacity,
        'price': double.tryParse(priceCtrl.text.trim()) ?? 2500.0,
        'status': 'available',
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('rooms').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('rooms', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'room',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _rooms.add(payload));
    }

    nameCtrl.dispose();
    priceCtrl.dispose();
  }

  Color _roomStatusColor(String st) {
    switch (st.toLowerCase()) {
      case 'available':
        return AppColors.available;
      case 'occupied':
        return AppColors.occupied;
      case 'cleaning':
        return AppColors.info;
      default:
        return AppColors.destructive;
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
                'Rooms & Room Service',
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
            tooltip: 'Add Room',
            onPressed: _openAddRoomDialog,
            icon: const Icon(LucideIcons.plus, size: 20),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Rooms (${_rooms.length})'),
            Tab(text: 'Room Orders (${_foodOrders.length})'),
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
                      _buildRoomsGrid(context),
                      _buildRoomOrders(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomsGrid(BuildContext context) {
    if (_rooms.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openAddRoomDialog,
          icon: const Icon(LucideIcons.bed, size: 16),
          label: const Text('Add First Room'),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 260,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.25,
      ),
      itemCount: _rooms.length,
      itemBuilder: (_, idx) {
        final room = _rooms[idx];
        final status = (room['status'] ?? 'available').toString();
        final color = _roomStatusColor(status);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      room['name']?.toString() ?? 'Room',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
              Text(
                '${room['capacity'] ?? 2} Guests • ${_currency.format(room['price'] ?? 0)}/night',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: context.mutedTextColor,
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  if (status != 'occupied')
                    OutlinedButton(
                      onPressed: () => _updateRoomStatus(room, 'occupied'),
                      child: const Text('Check In'),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => _updateRoomStatus(room, 'cleaning'),
                      child: const Text('Check Out'),
                    ),
                  if (status != 'available')
                    TextButton(
                      onPressed: () => _updateRoomStatus(room, 'available'),
                      child: const Text('Ready'),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRoomOrders(BuildContext context) {
    if (_foodOrders.isEmpty) {
      return Center(
        child: Text(
          'No room service food orders.',
          style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _foodOrders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final order = _foodOrders[idx];
        final status = (order['status'] ?? 'pending').toString();
        final rawItems = order['items'] is List ? order['items'] as List : const [];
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
                      order['customer_name']?.toString() ?? 'Room Guest',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${rawItems.length} item(s) • ${_currency.format(order['total'] ?? 0)} • ${status.toUpperCase()}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (status == 'pending' || status == 'preparing')
                ElevatedButton(
                  onPressed: () => _advanceFoodOrder(
                    order,
                    status == 'pending' ? 'preparing' : 'delivered',
                  ),
                  child: Text(status == 'pending' ? 'Prepare' : 'Deliver'),
                ),
            ],
          ),
        );
      },
    );
  }
}
