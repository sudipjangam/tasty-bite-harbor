import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../network/supabase_config.dart';
import '../offline/connectivity_service.dart';
import '../offline/offline_sync_manager.dart';
import '../theme/app_theme.dart';

class ShiftableTableInfo {
  final String id;
  final String name;
  final int capacity;
  final String status;
  final double? activeTotal;
  final String? kitchenOrderId;
  final String? orderId;

  const ShiftableTableInfo({
    required this.id,
    required this.name,
    required this.capacity,
    required this.status,
    this.activeTotal,
    this.kitchenOrderId,
    this.orderId,
  });
}

class TableShiftResult {
  final bool success;
  final bool offlineQueued;
  final String mode;
  final String fromTableName;
  final String toTableName;

  const TableShiftResult({
    required this.success,
    required this.offlineQueued,
    required this.mode,
    required this.fromTableName,
    required this.toTableName,
  });
}

class TableShiftService {
  static const _activeOrderStatuses = [
    'pending',
    'confirmed',
    'preparing',
    'ready',
    'held',
    'pending_approval',
  ];

  static const _activeKitchenStatuses = [
    'new',
    'pending',
    'preparing',
    'cooking',
    'ready',
    'held',
  ];

  static const _occupiedStatuses = {
    'occupied',
    'seated',
    'served',
    'billed',
  };

  static String formatTableLabel(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Table';
    return RegExp(r'^table', caseSensitive: false).hasMatch(trimmed)
        ? trimmed
        : 'Table $trimmed';
  }

  static bool isAutoTableLabel(String? value, String tableName) {
    if (value == null || value.trim().isEmpty) return false;
    final norm = value.trim().toLowerCase();
    final raw = tableName.trim().toLowerCase();
    final labeled = formatTableLabel(tableName).toLowerCase();
    final bare = raw.replaceFirst(RegExp(r'^table\s+'), '');
    return norm == raw ||
        norm == labeled ||
        norm == 'table $bare' ||
        (RegExp(r'^\d+$').hasMatch(bare) && norm == bare);
  }

  static String buildShiftedSource(String toTableName, String? existingSource) {
    if (existingSource != null &&
        existingSource.trim().toLowerCase() == 'qr') {
      return 'qr';
    }
    return 'QSR-${formatTableLabel(toTableName)}';
  }

  static String appendShiftNote(
    String? existingNotes,
    String fromTableName,
    String mode,
    String? reason,
  ) {
    final verb = mode == 'merge'
        ? 'Merged from'
        : mode == 'swap'
            ? 'Swapped with'
            : 'Shifted from';
    final reasonSuffix =
        reason != null && reason.trim().isNotEmpty ? ' (${reason.trim()})' : '';
    final entry = '[$verb ${formatTableLabel(fromTableName)}$reasonSuffix]';
    final base = (existingNotes ?? '').trim();
    return base.isEmpty ? entry : '$base\n$entry';
  }

  static bool _isMissingRpcError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('pgrst202') ||
        msg.contains('42883') ||
        (msg.contains('shift_table') &&
            (msg.contains('could not find') || msg.contains('does not exist')));
  }

  static Future<TableShiftResult> executeOnlineShift({
    required String restaurantId,
    required String fromTableId,
    required String fromTableName,
    required String toTableId,
    required String toTableName,
    String mode = 'shift',
    String vacatedStatus = 'available',
    String? kitchenOrderId,
    String? reason,
  }) async {
    final client = SupabaseConfig.client;

    try {
      await client.rpc(
        'shift_table',
        params: {
          'p_restaurant_id': restaurantId,
          'p_from_table_id': fromTableId,
          'p_to_table_id': toTableId,
          'p_mode': mode,
          'p_vacated_status': vacatedStatus,
          'p_kitchen_order_id': kitchenOrderId,
          'p_reason': reason,
        },
      );
      return TableShiftResult(
        success: true,
        offlineQueued: false,
        mode: mode,
        fromTableName: fromTableName,
        toTableName: toTableName,
      );
    } catch (e) {
      if (!_isMissingRpcError(e)) {
        final msg = e.toString();
        if (msg.contains('DESTINATION_TABLE_OCCUPIED')) {
          throw Exception('${formatTableLabel(toTableName)} is already occupied.');
        }
        rethrow;
      }
    }

    // Fallback when shift_table RPC migration has not been applied on remote yet
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final tableRows = List<Map<String, dynamic>>.from(
      await SupabaseConfig.runRead(
        () => client
            .from('restaurant_tables')
            .select('id, name, status')
            .eq('restaurant_id', restaurantId)
            .inFilter('id', [fromTableId, toTableId]),
      ),
    );

    final fromRow = tableRows.firstWhere(
      (t) => t['id']?.toString() == fromTableId,
      orElse: () => {'id': fromTableId, 'name': fromTableName, 'status': 'occupied'},
    );
    final toRow = tableRows.firstWhere(
      (t) => t['id']?.toString() == toTableId,
      orElse: () => {'id': toTableId, 'name': toTableName, 'status': 'available'},
    );

    final rawOrders = List<Map<String, dynamic>>.from(
      await SupabaseConfig.runRead(
        () => client
            .from('orders')
            .select(
              'id, table_id, entity_name, customer_name, delivery_notes, items, kitchen_items, total, status, payment_status, reservation_id, created_at',
            )
            .eq('restaurant_id', restaurantId)
            .inFilter('status', _activeOrderStatuses)
            .order('created_at', ascending: false),
      ),
    );
    final allOrders = rawOrders.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      final pst = (o['payment_status'] ?? '').toString().toLowerCase();
      return !(st == 'pending' && (pst == 'paid' || pst == 'completed' || pst == 'refunded'));
    }).toList();

    final rawKitchen = List<Map<String, dynamic>>.from(
      await SupabaseConfig.runRead(
        () => client
            .from('kitchen_orders')
            .select(
              'id, order_id, table_number, source, customer_name, items, item_completion_status, status, created_at',
            )
            .eq('restaurant_id', restaurantId)
            .inFilter('status', _activeKitchenStatuses)
            .order('created_at', ascending: false),
      ),
    );
    final activeOrderIds = allOrders.map((o) => o['id']?.toString() ?? '').toSet();
    final missingOrderIds = rawKitchen
        .map((ko) => ko['order_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty && !activeOrderIds.contains(id))
        .toSet()
        .toList();
    final closedLinkedOrderIds = <String>{};
    if (missingOrderIds.isNotEmpty) {
      final linkedRows = List<Map<String, dynamic>>.from(
        await client
            .from('orders')
            .select('id, status, payment_status')
            .inFilter('id', missingOrderIds),
      );
      for (final lr in linkedRows) {
        final st = (lr['status'] ?? '').toString().toLowerCase();
        final pst = (lr['payment_status'] ?? '').toString().toLowerCase();
        if (st == 'completed' ||
            st == 'cancelled' ||
            st == 'nc' ||
            (st == 'pending' && (pst == 'paid' || pst == 'completed' || pst == 'refunded'))) {
          closedLinkedOrderIds.add(lr['id'].toString());
        }
      }
    }
    final allKitchen = rawKitchen.where((ko) {
      final oid = ko['order_id']?.toString() ?? '';
      return oid.isEmpty || !closedLinkedOrderIds.contains(oid);
    }).toList();

    final fromName = fromRow['name']?.toString() ?? fromTableName;
    final toName = toRow['name']?.toString() ?? toTableName;

    bool matchKo(Map<String, dynamic> ko, String tName, Set<String> orderIds, String? explicitId) {
      if (explicitId != null && ko['id']?.toString() == explicitId) return true;
      final oid = ko['order_id']?.toString();
      if (oid != null && orderIds.contains(oid)) return true;
      final raw = tName.trim().toLowerCase();
      final labeled = formatTableLabel(tName).toLowerCase();
      final bare = raw.replaceFirst(RegExp(r'^table\s+'), '');
      final tn = (ko['table_number'] ?? '').toString().trim().toLowerCase();
      if (tn.isNotEmpty && (tn == raw || tn == labeled || tn == bare)) return true;
      final src = (ko['source'] ?? '').toString().trim().toLowerCase();
      return src == 'qsr-$raw' ||
          src == 'qsr-$labeled' ||
          src == 'pos-$raw' ||
          src == 'pos-$labeled';
    }

    bool matchOrder(Map<String, dynamic> o, String tId, String tName, Set<String> linkedIds) {
      if (o['table_id']?.toString() == tId) return true;
      if (linkedIds.contains(o['id']?.toString())) return true;
      if (o['table_id'] == null) {
        if (isAutoTableLabel(o['entity_name']?.toString(), tName)) return true;
        if (isAutoTableLabel(o['customer_name']?.toString(), tName)) return true;
      }
      return false;
    }

    final fromOrderIds = allOrders
        .where((o) => matchOrder(o, fromTableId, fromName, {}))
        .map((o) => o['id'].toString())
        .toSet();
    final fromKitchen =
        allKitchen.where((ko) => matchKo(ko, fromName, fromOrderIds, kitchenOrderId)).toList();
    for (final ko in fromKitchen) {
      final oid = ko['order_id']?.toString();
      if (oid != null && oid.isNotEmpty) fromOrderIds.add(oid);
    }
    final fromOrders = allOrders.where((o) => matchOrder(o, fromTableId, fromName, fromOrderIds)).toList();

    final toOrderIds = allOrders
        .where((o) => matchOrder(o, toTableId, toName, {}))
        .map((o) => o['id'].toString())
        .toSet();
    final toKitchen =
        allKitchen.where((ko) => matchKo(ko, toName, toOrderIds, null)).toList();
    for (final ko in toKitchen) {
      final oid = ko['order_id']?.toString();
      if (oid != null && oid.isNotEmpty) toOrderIds.add(oid);
    }
    final toOrders = allOrders.where((o) => matchOrder(o, toTableId, toName, toOrderIds)).toList();

    final toStatus = (toRow['status'] ?? 'available').toString().toLowerCase();
    final destBusy = toKitchen.isNotEmpty || toOrders.isNotEmpty;

    if (mode == 'shift' && destBusy) {
      throw Exception('${formatTableLabel(toName)} is already occupied.');
    }

    Future<void> moveSet(
      List<Map<String, dynamic>> ordersList,
      List<Map<String, dynamic>> koList,
      String srcName,
      String dstId,
      String dstName,
      List<String> sessionIds,
      List<String> resIds,
    ) async {
      final dstLabel = formatTableLabel(dstName);
      for (final o in ordersList) {
        await client.from('orders').update({
          'table_id': dstId,
          'entity_name': dstName,
          if (isAutoTableLabel(o['customer_name']?.toString(), srcName))
            'customer_name': dstLabel,
          'delivery_notes': appendShiftNote(
            o['delivery_notes']?.toString(),
            srcName,
            mode,
            reason,
          ),
          'updated_at': nowIso,
        }).eq('id', o['id'].toString());
      }
      for (final ko in koList) {
        await client.from('kitchen_orders').update({
          'table_number': dstName,
          'source': buildShiftedSource(dstName, ko['source']?.toString()),
          if (isAutoTableLabel(ko['customer_name']?.toString(), srcName))
            'customer_name': dstLabel,
          'updated_at': nowIso,
        }).eq('id', ko['id'].toString());
      }
      if (sessionIds.isNotEmpty) {
        await client
            .from('customer_order_sessions')
            .update({'entity_id': dstId, 'updated_at': nowIso})
            .inFilter('id', sessionIds);
      }
      final orderResIds = ordersList
          .map((o) => o['reservation_id']?.toString())
          .whereType<String>()
          .where((id) => id.isNotEmpty);
      final allRes = {...resIds, ...orderResIds}.toList();
      if (allRes.isNotEmpty) {
        await client
            .from('table_reservations')
            .update({'table_id': dstId, 'updated_at': nowIso})
            .inFilter('id', allRes);
      }
    }

    final fromSessions = List<Map<String, dynamic>>.from(
      await client
          .from('customer_order_sessions')
          .select('id')
          .eq('restaurant_id', restaurantId)
          .eq('entity_type', 'table')
          .eq('entity_id', fromTableId)
          .neq('payment_status', 'completed'),
    );
    final fromSessionIds = fromSessions.map((e) => e['id'].toString()).toList();
    final fromRes = List<Map<String, dynamic>>.from(
      await client
          .from('table_reservations')
          .select('id')
          .eq('restaurant_id', restaurantId)
          .eq('table_id', fromTableId)
          .eq('status', 'seated'),
    );
    final fromResIds = fromRes.map((e) => e['id'].toString()).toList();

    if (mode == 'swap') {
      final toSessions = List<Map<String, dynamic>>.from(
        await client
            .from('customer_order_sessions')
            .select('id')
            .eq('restaurant_id', restaurantId)
            .eq('entity_type', 'table')
            .eq('entity_id', toTableId)
            .neq('payment_status', 'completed'),
      );
      final toSessionIds = toSessions.map((e) => e['id'].toString()).toList();
      final toRes = List<Map<String, dynamic>>.from(
        await client
            .from('table_reservations')
            .select('id')
            .eq('restaurant_id', restaurantId)
            .eq('table_id', toTableId)
            .eq('status', 'seated'),
      );
      final toResIds = toRes.map((e) => e['id'].toString()).toList();

      await moveSet(fromOrders, fromKitchen, fromName, toTableId, toName, fromSessionIds, fromResIds);
      await moveSet(toOrders, toKitchen, toName, fromTableId, fromName, toSessionIds, toResIds);
      await client
          .from('restaurant_tables')
          .update({'status': toRow['status'] ?? 'occupied', 'updated_at': nowIso})
          .eq('id', fromTableId);
      await client
          .from('restaurant_tables')
          .update({'status': fromRow['status'] ?? 'occupied', 'updated_at': nowIso})
          .eq('id', toTableId);
    } else if (mode == 'merge' && (toOrders.isNotEmpty || toKitchen.isNotEmpty)) {
      if (toOrders.isNotEmpty && fromOrders.isNotEmpty) {
        toOrders.sort((a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()));
        final primary = toOrders.first;
        final mergedItems = <dynamic>[
          if (primary['items'] is List) ...(primary['items'] as List),
          ...fromOrders.expand((o) => o['items'] is List ? (o['items'] as List) : const []),
        ];
        final mergedKitchenItems = <dynamic>[
          if (primary['kitchen_items'] is List) ...(primary['kitchen_items'] as List),
          ...fromOrders.expand((o) => o['kitchen_items'] is List ? (o['kitchen_items'] as List) : const []),
        ];
        final mergedTotal = ((primary['total'] as num?)?.toDouble() ?? 0.0) +
            fromOrders.fold<double>(0.0, (s, o) => s + ((o['total'] as num?)?.toDouble() ?? 0.0));
        await client.from('orders').update({
          'items': mergedItems,
          'kitchen_items': mergedKitchenItems,
          'total': mergedTotal,
          'delivery_notes': appendShiftNote(primary['delivery_notes']?.toString(), fromName, 'merge', reason),
          'updated_at': nowIso,
        }).eq('id', primary['id'].toString());

        for (final src in fromOrders) {
          await client
              .from('pos_transactions')
              .update({'order_id': primary['id'].toString()})
              .eq('order_id', src['id'].toString())
              .eq('status', 'pending');
          await client.from('orders').update({
            'status': 'cancelled',
            'cancellation_reason': 'Merged into ${formatTableLabel(toName)}',
            'cancelled_at': nowIso,
            'updated_at': nowIso,
          }).eq('id', src['id'].toString());
        }
      } else if (fromOrders.isNotEmpty) {
        await moveSet(fromOrders, const [], fromName, toTableId, toName, const [], const []);
      }

      if (toKitchen.isNotEmpty && fromKitchen.isNotEmpty) {
        toKitchen.sort((a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()));
        final primaryKo = toKitchen.first;
        final baseItems = <dynamic>[
          if (primaryKo['items'] is List) ...(primaryKo['items'] as List),
        ];
        final baseComp = <dynamic>[
          if (primaryKo['item_completion_status'] is List) ...(primaryKo['item_completion_status'] as List),
        ];
        while (baseComp.length < baseItems.length) {
          baseComp.add(false);
        }
        for (final srcKo in fromKitchen) {
          final sItems = srcKo['items'] is List ? (srcKo['items'] as List) : const [];
          final sComp = <dynamic>[
            if (srcKo['item_completion_status'] is List) ...(srcKo['item_completion_status'] as List),
          ];
          while (sComp.length < sItems.length) {
            sComp.add(false);
          }
          baseItems.addAll(sItems);
          baseComp.addAll(sComp);
        }
        await client.from('kitchen_orders').update({
          'items': baseItems,
          'item_completion_status': baseComp,
          'updated_at': nowIso,
        }).eq('id', primaryKo['id'].toString());
        for (final srcKo in fromKitchen) {
          await client.from('kitchen_orders').update({
            'status': 'cancelled',
            'bumped_at': nowIso,
            'updated_at': nowIso,
          }).eq('id', srcKo['id'].toString());
        }
      } else if (fromKitchen.isNotEmpty) {
        await moveSet(const [], fromKitchen, fromName, toTableId, toName, const [], const []);
      }

      if (fromSessionIds.isNotEmpty) {
        await client
            .from('customer_order_sessions')
            .update({'entity_id': toTableId, 'updated_at': nowIso})
            .inFilter('id', fromSessionIds);
      }
      if (fromResIds.isNotEmpty) {
        await client
            .from('table_reservations')
            .update({'table_id': toTableId, 'updated_at': nowIso})
            .inFilter('id', fromResIds);
      }
      await client
          .from('restaurant_tables')
          .update({'status': vacatedStatus, 'updated_at': nowIso})
          .eq('id', fromTableId);
      final destStatus = _occupiedStatuses.contains(toStatus) ? toRow['status'] : 'occupied';
      await client
          .from('restaurant_tables')
          .update({'status': destStatus, 'updated_at': nowIso})
          .eq('id', toTableId);
    } else {
      await moveSet(fromOrders, fromKitchen, fromName, toTableId, toName, fromSessionIds, fromResIds);
      final fromStatus = (fromRow['status'] ?? '').toString().toLowerCase();
      final destStatus = _occupiedStatuses.contains(fromStatus) ? fromRow['status'] : 'occupied';
      await client
          .from('restaurant_tables')
          .update({'status': vacatedStatus, 'updated_at': nowIso})
          .eq('id', fromTableId);
      await client
          .from('restaurant_tables')
          .update({'status': destStatus, 'updated_at': nowIso})
          .eq('id', toTableId);
    }

    return TableShiftResult(
      success: true,
      offlineQueued: false,
      mode: mode,
      fromTableName: fromName,
      toTableName: toName,
    );
  }

  /// Execute shift/merge/swap online or queue cleanly when offline.
  static Future<TableShiftResult> shiftTable({
    required String restaurantId,
    required ShiftableTableInfo fromTable,
    required ShiftableTableInfo toTable,
    String mode = 'shift',
    String vacatedStatus = 'available',
    String? reason,
  }) async {
    Future<TableShiftResult> queueOffline() async {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await OfflineSyncManager().enqueueWrite(
        type: 'table_shift',
        operation: 'update',
        payload: {
          'restaurant_id': restaurantId,
          'from_table_id': fromTable.id,
          'from_table_name': fromTable.name,
          'to_table_id': toTable.id,
          'to_table_name': toTable.name,
          'mode': mode,
          'vacated_status': vacatedStatus,
          if (fromTable.kitchenOrderId != null)
            'kitchen_order_id': fromTable.kitchenOrderId,
          if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
          'updated_at': nowIso,
        },
      );

      await _updateOfflineSnapshots(
        restaurantId: restaurantId,
        fromTable: fromTable,
        toTable: toTable,
        mode: mode,
        vacatedStatus: vacatedStatus,
        nowIso: nowIso,
      );

      return TableShiftResult(
        success: true,
        offlineQueued: true,
        mode: mode,
        fromTableName: fromTable.name,
        toTableName: toTable.name,
      );
    }

    if (!ConnectivityService().isOnline.value) {
      return queueOffline();
    }

    try {
      final res = await executeOnlineShift(
        restaurantId: restaurantId,
        fromTableId: fromTable.id,
        fromTableName: fromTable.name,
        toTableId: toTable.id,
        toTableName: toTable.name,
        mode: mode,
        vacatedStatus: vacatedStatus,
        kitchenOrderId: fromTable.kitchenOrderId,
        reason: reason,
      );
      ConnectivityService().reportNetworkSuccess();
      return res;
    } catch (e) {
      if (e.toString().contains('already occupied')) {
        rethrow;
      }
      ConnectivityService().reportNetworkFailure();
      if (!ConnectivityService().isOnline.value) {
        return queueOffline();
      }
      rethrow;
    }
  }

  static Future<void> _updateOfflineSnapshots({
    required String restaurantId,
    required ShiftableTableInfo fromTable,
    required ShiftableTableInfo toTable,
    required String mode,
    required String vacatedStatus,
    required String nowIso,
  }) async {
    final sync = OfflineSyncManager();
    final tables = await sync.loadSnapshot('restaurant_tables', restaurantId);
    if (tables.isNotEmpty) {
      final nextTables = tables.map((t) {
        final tid = t['id']?.toString();
        if (tid == fromTable.id) {
          return {
            ...t,
            'status': mode == 'swap' ? toTable.status : vacatedStatus,
            'updated_at': nowIso,
          };
        }
        if (tid == toTable.id) {
          return {
            ...t,
            'status': mode == 'swap' ? fromTable.status : 'occupied',
            'updated_at': nowIso,
          };
        }
        return t;
      }).toList();
      await sync.saveSnapshot('restaurant_tables', restaurantId, nextTables);
    }

    final mirrors = await sync.loadLocalMirrors('kitchen_orders', restaurantId);
    for (final m in mirrors) {
      final tn = (m['table_number'] ?? '').toString().trim().toLowerCase();
      final koId = m['id']?.toString();
      final isFrom = (fromTable.kitchenOrderId != null && koId == fromTable.kitchenOrderId) ||
          (tn.isNotEmpty && tn == fromTable.name.trim().toLowerCase());
      final isTo = mode == 'swap' &&
          (tn.isNotEmpty && tn == toTable.name.trim().toLowerCase());
      if (isFrom) {
        await sync.upsertLocalMirror('kitchen_orders', restaurantId, {
          ...m,
          'table_number': toTable.name,
          'source': buildShiftedSource(toTable.name, m['source']?.toString()),
          'updated_at': nowIso,
        });
      } else if (isTo) {
        await sync.upsertLocalMirror('kitchen_orders', restaurantId, {
          ...m,
          'table_number': fromTable.name,
          'source': buildShiftedSource(fromTable.name, m['source']?.toString()),
          'updated_at': nowIso,
        });
      }
    }
  }

  /// Unified Shift / Merge / Swap dialog used by both Mobile POS and Tables screen.
  static Future<TableShiftResult?> showShiftDialog(
    BuildContext context, {
    required String restaurantId,
    required ShiftableTableInfo sourceTable,
    required List<ShiftableTableInfo> allTables,
  }) async {
    return showDialog<TableShiftResult>(
      context: context,
      builder: (ctx) => _TableShiftDialog(
        restaurantId: restaurantId,
        sourceTable: sourceTable,
        allTables: allTables,
      ),
    );
  }
}

class _TableShiftDialog extends StatefulWidget {
  final String restaurantId;
  final ShiftableTableInfo sourceTable;
  final List<ShiftableTableInfo> allTables;

  const _TableShiftDialog({
    required this.restaurantId,
    required this.sourceTable,
    required this.allTables,
  });

  @override
  State<_TableShiftDialog> createState() => _TableShiftDialogState();
}

class _TableShiftDialogState extends State<_TableShiftDialog> {
  String _mode = 'shift'; // shift | merge | swap
  String? _destId;
  bool _markDirty = false;
  bool _isSubmitting = false;
  final TextEditingController _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  List<ShiftableTableInfo> get _candidates {
    final others = widget.allTables.where((t) => t.id != widget.sourceTable.id);
    if (_mode == 'shift') {
      return others
          .where((t) => t.status == 'available' || t.status == 'reserved')
          .toList();
    }
    final occupied = others
        .where((t) => TableShiftService._occupiedStatuses.contains(t.status.toLowerCase()))
        .toList();
    if (_mode == 'swap') return occupied;
    return occupied.isNotEmpty ? occupied : others.toList();
  }

  Future<void> _submit() async {
    if (_destId == null || _isSubmitting) return;
    final dest = _candidates.firstWhere((t) => t.id == _destId);
    setState(() => _isSubmitting = true);
    try {
      final result = await TableShiftService.shiftTable(
        restaurantId: widget.restaurantId,
        fromTable: widget.sourceTable,
        toTable: dest,
        mode: _mode,
        vacatedStatus: _markDirty ? 'dirty' : 'available',
        reason: _reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Shift failed: $e'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: [
          const Icon(LucideIcons.arrowRightLeft, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Shift ${widget.sourceTable.name}',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 17),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'shift', label: Text('Shift')),
                  ButtonSegment(value: 'merge', label: Text('Merge')),
                  ButtonSegment(value: 'swap', label: Text('Swap')),
                ],
                selected: {_mode},
                onSelectionChanged: _isSubmitting
                    ? null
                    : (sel) => setState(() {
                          _mode = sel.first;
                          _destId = null;
                        }),
              ),
              const SizedBox(height: 12),
              if (candidates.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No eligible tables available for this action.'),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: candidates.length,
                    itemBuilder: (_, idx) {
                      final t = candidates[idx];
                      final selected = _destId == t.id;
                      return ListTile(
                        dense: true,
                        selected: selected,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        leading: Icon(
                          LucideIcons.grid,
                          color: t.status == 'reserved'
                              ? AppColors.reserved
                              : TableShiftService._occupiedStatuses.contains(t.status)
                                  ? AppColors.occupied
                                  : AppColors.available,
                        ),
                        title: Text(
                          t.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${t.capacity} Pax • ${t.status.toUpperCase()}${t.activeTotal != null && t.activeTotal! > 0 ? ' • ₹${t.activeTotal!.toStringAsFixed(0)}' : ''}',
                        ),
                        trailing: selected
                            ? const Icon(LucideIcons.checkCircle2, color: AppColors.primary)
                            : null,
                        onTap: _isSubmitting
                            ? null
                            : () => setState(() => _destId = t.id),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _reasonCtrl,
                enabled: !_isSubmitting,
                decoration: InputDecoration(
                  hintText: 'Reason (optional, e.g. Guest request)',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              if (_mode != 'swap')
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _markDirty,
                  onChanged: _isSubmitting
                      ? null
                      : (v) => setState(() => _markDirty = v ?? false),
                  title: Text(
                    'Mark ${widget.sourceTable.name} as Needs Clean',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _destId == null || _isSubmitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(
                  _mode == 'merge'
                      ? 'Confirm Merge'
                      : _mode == 'swap'
                          ? 'Confirm Swap'
                          : 'Confirm Shift',
                ),
        ),
      ],
    );
  }
}
