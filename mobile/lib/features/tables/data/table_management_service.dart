import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/services/table_shift_service.dart';
import '../../financial/data/financial_models.dart' show calculateBillTax;
import '../models/table_model.dart';

class TableStandUrls {
  final String qrUrl;
  final String nfcUrl;

  const TableStandUrls({required this.qrUrl, required this.nfcUrl});
}

class TableManagementService {
  static const String defaultWebOrigin = 'https://swadeshisolutions.co.in';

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

  static const _paidStatuses = {'paid', 'completed', 'refunded'};

  static const _occupiedStatuses = {
    'occupied',
    'seated',
    'served',
    'billed',
  };

  /// Mirrors `useTableFloorPlan.ts` summary metrics.
  static FloorStats computeFloorStats(List<RestaurantTable> tables) {
    final total = tables.length;
    var available = 0;
    var seated = 0;
    var billed = 0;
    var totalGuests = 0;
    var totalCap = 0;

    for (final t in tables) {
      totalCap += t.capacity;
      final st = t.parsedStatus;
      if (st == TableStatus.available) {
        available += 1;
      } else if (st == TableStatus.seated ||
          st == TableStatus.served ||
          st == TableStatus.occupied) {
        seated += 1;
        totalGuests += t.activeOrder?.guestCount ?? t.guestCount ?? t.capacity;
      } else if (st == TableStatus.billed) {
        billed += 1;
      }
    }

    final occupancyRate =
        total > 0 ? (((total - available) / total) * 100).round() : 0;

    return FloorStats(
      totalTables: total,
      availableTables: available,
      occupiedTables: seated + billed,
      billedTables: billed,
      totalCapacity: totalCap,
      currentGuests: totalGuests,
      occupancyRate: occupancyRate,
    );
  }

  /// Mirrors `ReservationsList.tsx` filtering.
  static List<TableReservationModel> filterReservations(
    List<TableReservationModel> reservations, {
    required String statusFilter,
    required String dateFilter,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(ref);
    final todayStart = DateTime(ref.year, ref.month, ref.day);

    return reservations.where((r) {
      final matchesStatus =
          statusFilter == 'all' || r.status.toLowerCase() == statusFilter;

      var matchesDate = true;
      if (dateFilter == 'today') {
        matchesDate = r.reservationDate == todayStr;
      } else if (dateFilter == 'upcoming') {
        final parsed = DateTime.tryParse(r.reservationDate);
        matchesDate = parsed != null && !parsed.isBefore(todayStart);
      }

      return matchesStatus && matchesDate;
    }).toList();
  }

  /// Mirrors `QRCodeManagement.tsx` `getStandUrls`.
  static TableStandUrls computeStandUrls({
    required TableQrCodeModel qr,
    required String entityName,
    String? restaurantSlug,
    required String restaurantId,
    String origin = defaultWebOrigin,
  }) {
    var resolvedName = entityName;
    if (qr.qrCodeData.isNotEmpty) {
      try {
        final parsed = jsonDecode(qr.qrCodeData);
        if (parsed is Map &&
            parsed['entityName']?.toString().trim().isNotEmpty == true) {
          resolvedName = parsed['entityName'].toString().trim();
        }
      } catch (_) {}
    }

    String baseUrl;
    final storedUrl = (qr.qrCodeUrl ?? '').trim();
    if (storedUrl.startsWith('http')) {
      baseUrl = storedUrl.split('?').first;
    } else {
      final slugOrId =
          (restaurantSlug != null && restaurantSlug.trim().isNotEmpty)
              ? restaurantSlug.trim()
              : restaurantId;
      baseUrl =
          '$origin/qr/${Uri.encodeComponent(slugOrId)}/${Uri.encodeComponent(resolvedName)}';
    }

    return TableStandUrls(
      qrUrl: '$baseUrl?src=qr',
      nfcUrl: '$baseUrl?src=nfc',
    );
  }

  static List<TableActiveOrderItem> parseActiveOrderItems(
      Map<String, dynamic> order) {
    final raw = order['items'];
    if (raw is! List) return const [];
    final out = <TableActiveOrderItem>[];
    final orderStatus = order['status']?.toString().toLowerCase() ?? '';
    final re = RegExp(r'^(\d+)x\s+(.+?)(?:\s+@(\d+(?:\.\d+)?))?$');

    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is String) {
        final m = re.firstMatch(entry.trim());
        out.add(
          TableActiveOrderItem(
            id: 'item-$i',
            name: m != null ? m.group(2)!.trim() : entry.trim(),
            quantity: m != null ? (int.tryParse(m.group(1)!) ?? 1) : 1,
            price: (m != null && m.group(3) != null)
                ? (double.tryParse(m.group(3)!) ?? 0)
                : 0,
            status: orderStatus == 'ready' ? 'ready' : 'preparing',
          ),
        );
      } else if (entry is Map) {
        out.add(
          TableActiveOrderItem(
            id: entry['id']?.toString() ?? 'item-$i',
            name: entry['name']?.toString() ?? 'Item',
            quantity: (entry['quantity'] is num)
                ? (entry['quantity'] as num).toInt()
                : int.tryParse(entry['quantity']?.toString() ?? '1') ?? 1,
            price: (entry['price'] is num)
                ? (entry['price'] as num).toDouble()
                : double.tryParse(entry['price']?.toString() ?? '0') ?? 0,
            status: entry['status']?.toString() ?? 'preparing',
          ),
        );
      }
    }
    return out;
  }

  static bool _matchesOrderToTable(
    Map<String, dynamic> order,
    Map<String, dynamic>? ko,
    String tableId,
    String tableName,
  ) {
    final oTableId = order['table_id']?.toString() ?? '';
    if (oTableId.isNotEmpty) return oTableId == tableId;
    if (TableShiftService.isAutoTableLabel(
        order['entity_name']?.toString(), tableName)) {
      return true;
    }
    if (ko != null) {
      if (TableShiftService.isAutoTableLabel(
          ko['table_number']?.toString(), tableName)) {
        return true;
      }
      final src = (ko['source'] ?? '')
          .toString()
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ')
          .toLowerCase();
      final tLow =
          tableName.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
      final bare = tLow.replaceFirst(RegExp(r'^table\s+'), '');
      if (src == 'qsr-$tLow' ||
          src == 'qsr-table $bare' ||
          src == 'pos-$tLow' ||
          src == 'pos-table $bare') {
        return true;
      }
    }
    return TableShiftService.isAutoTableLabel(
        order['customer_name']?.toString(), tableName);
  }

  /// Fetch tables + active dine-in orders (2-way sync safe: ignores paid pending orders).
  static Future<({List<RestaurantTable> tables, bool fromServer})>
      fetchTablesAndActiveOrders(String restaurantId) async {
    List<Map<String, dynamic>> rawTables = [];
    List<Map<String, dynamic>> orders = [];
    List<Map<String, dynamic>> kitchenOrders = [];
    var fromServer = false;

    if (ConnectivityService().isOnline.value) {
      try {
        Future<List<dynamic>> fetchActiveOrdersWithTaxFallback() async {
          const baseSelect =
              'id, order_number, customer_name, customer_phone, total, status, payment_status, payment_method, items, kitchen_items, delivery_notes, created_at, updated_at, table_id, entity_name, split_payments';
          try {
            return await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('orders')
                  .select('$baseSelect, tax_amount')
                  .eq('restaurant_id', restaurantId)
                  .inFilter('status', _activeOrderStatuses)
                  .order('created_at', ascending: false),
            );
          } catch (e) {
            final msg = e.toString().toLowerCase();
            final isMissingCol = msg.contains('42703') ||
                msg.contains('pgrst204') ||
                msg.contains('does not exist') ||
                (msg.contains('could not find') && msg.contains('column'));
            if (!isMissingCol) rethrow;
            return await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('orders')
                  .select(baseSelect)
                  .eq('restaurant_id', restaurantId)
                  .inFilter('status', _activeOrderStatuses)
                  .order('created_at', ascending: false),
            );
          }
        }

        final results = await Future.wait([
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurant_tables')
                .select()
                .eq('restaurant_id', restaurantId)
                .order('name'),
          ),
          fetchActiveOrdersWithTaxFallback(),
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('kitchen_orders')
                .select(
                    'id, order_id, source, table_number, customer_name, status, items, created_at')
                .eq('restaurant_id', restaurantId)
                .inFilter('status', _activeKitchenStatuses)
                .order('created_at', ascending: false),
          ),
        ]);

        rawTables = List<Map<String, dynamic>>.from(results[0]);
        orders = List<Map<String, dynamic>>.from(results[1]);
        kitchenOrders = List<Map<String, dynamic>>.from(results[2]);
        fromServer = true;

        await OfflineSyncManager().saveSnapshot(
          'restaurant_tables',
          restaurantId,
          rawTables,
        );
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[TableManagementService] fetch fallback: $e');
        if (SupabaseConfig.isTransientNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    if (!fromServer) {
      rawTables = await OfflineSyncManager().loadSnapshot(
        'restaurant_tables',
        restaurantId,
      );
    }

    // Filter out already-paid orders whose status was stuck in 'pending'.
    final filteredOrders = orders.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      final ps = (o['payment_status'] ?? '').toString().toLowerCase();
      final pm = (o['payment_method'] ?? '').toString().trim();
      return !(st == 'pending' && _paidStatuses.contains(ps) && pm.isNotEmpty);
    }).toList();

    final koByOrderId = <String, Map<String, dynamic>>{};
    for (final ko in kitchenOrders) {
      final oid = ko['order_id']?.toString() ?? '';
      if (oid.isNotEmpty) koByOrderId[oid] = ko;
    }

    final enriched = rawTables.map((row) {
      final t = RestaurantTable.fromJson(row);
      Map<String, dynamic>? match;
      for (final o in filteredOrders) {
        final ko = koByOrderId[o['id']?.toString() ?? ''];
        if (_matchesOrderToTable(o, ko, t.id, t.name)) {
          match = o;
          break;
        }
      }

      // Mirror useTableFloorPlan.ts: clear stale occupied DB statuses when no active order exists.
      var computedStatus = _occupiedStatuses.contains(t.status.toLowerCase())
          ? 'available'
          : t.status;
      TableActiveOrder? activeOrder;

      if (match != null) {
        final ko = koByOrderId[match['id']?.toString() ?? ''];
        final createdAt =
            DateTime.tryParse(match['created_at']?.toString() ?? '') ??
                DateTime.now();
        final items = parseActiveOrderItems(match);
        final subtotal = (match['total'] is num)
            ? (match['total'] as num).toDouble()
            : double.tryParse(match['total']?.toString() ?? '0') ?? 0;
        final oStatus = (match['status'] ?? '').toString().toLowerCase();
        final isBillPrinted = oStatus == 'held' || oStatus == 'ready';

        final access = AccessController();
        final rawTax = match['tax_amount'];
        final savedTax = rawTax is num
            ? rawTax.toDouble()
            : double.tryParse(rawTax?.toString() ?? '');
        final billTax = access.gstRegistrationType != 'regular'
            ? 0.0
            : (savedTax != null && savedTax >= 0
                ? savedTax
                : calculateBillTax(
                    amount: subtotal,
                    rate: access.effectiveGstPercent,
                    // match['total'] stores final bill total; extract tax inclusively.
                    inclusive: true,
                    registrationType: access.gstRegistrationType,
                  ).tax);

        activeOrder = TableActiveOrder(
          orderId: match['id']?.toString() ?? '',
          kitchenOrderId: ko?['id']?.toString(),
          orderNumber: match['order_number']?.toString(),
          customerName: match['customer_name']?.toString().trim().isNotEmpty ==
                  true
              ? match['customer_name'].toString().trim()
              : 'Dine-in Guest',
          customerPhone: match['customer_phone']?.toString(),
          guestCount: t.capacity,
          seatedAt: createdAt,
          items: items,
          subtotal: subtotal,
          taxAmount: billTax,
          discountAmount: 0,
          total: subtotal,
          status: oStatus,
          isBillPrinted: isBillPrinted,
        );

        if (isBillPrinted) {
          computedStatus = 'billed';
        } else if (oStatus == 'ready') {
          computedStatus = 'served';
        } else {
          computedStatus = 'seated';
        }
      }

      return t.copyWith(
        status: computedStatus,
        activeOrder: activeOrder,
        clearActiveOrder: activeOrder == null,
        currentOrderId: activeOrder?.orderId,
        activeTotal: activeOrder?.total,
        occupiedSince: activeOrder?.seatedAt,
      );
    }).toList();

    return (tables: enriched, fromServer: fromServer);
  }

  static Future<bool> upsertTable({
    required String restaurantId,
    required String name,
    required int capacity,
    String status = 'available',
    String? id,
  }) async {
    final isNew = id == null || id.isEmpty;
    final payload = <String, dynamic>{
      if (!isNew) 'id': id,
      'restaurant_id': restaurantId,
      'name': name.trim().replaceAll(RegExp(r'\s+'), ' '),
      'capacity': capacity,
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    if (ConnectivityService().isOnline.value) {
      try {
        if (isNew) {
          await SupabaseConfig.client.from('restaurant_tables').insert(payload);
        } else {
          await SupabaseConfig.client
              .from('restaurant_tables')
              .update(payload)
              .eq('id', id);
        }
        ConnectivityService().reportNetworkSuccess();
        return true;
      } catch (e) {
        debugPrint('[TableManagementService] upsertTable fallback: $e');
        if (SupabaseConfig.isTransientNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        } else {
          rethrow;
        }
      }
    }

    await OfflineSyncManager().enqueueWrite(
      type: 'restaurant_table',
      operation: isNew ? 'insert' : 'update',
      payload: payload,
    );
    return false;
  }

  static Future<void> deleteTable(String tableId) async {
    await SupabaseConfig.client
        .from('restaurant_tables')
        .delete()
        .eq('id', tableId);
  }

  static Future<void> setTableStatus(String tableId, String status) async {
    await SupabaseConfig.client.from('restaurant_tables').update({
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', tableId);
  }

  static Future<void> fireCourse({
    required String restaurantId,
    required String orderId,
    required String courseName,
    required String tableName,
  }) async {
    await SupabaseConfig.client.from('kitchen_orders').insert({
      'restaurant_id': restaurantId,
      'order_id': orderId,
      'source': 'FIRE ${courseName.toUpperCase()}',
      'status': 'preparing',
      'priority': 'rush',
      'items': [
        {
          'name': 'FIRE ${courseName.toUpperCase()} for Table $tableName',
          'quantity': 1,
        },
      ],
    });
  }

  static Future<void> settleSplitBill({
    required String orderId,
    required String tableId,
    required List<SplitCheckModel> checks,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final splitPayload = checks
        .map((c) => {
              'method': c.paymentMethod,
              'amount': c.totalAmount,
              'guest_name': c.guestName,
              'paid_at': nowIso,
            })
        .toList();

    // Update parent order first, then release kitchen ticket & table in parallel
    await SupabaseConfig.client.from('orders').update({
      'status': 'completed',
      'payment_status': 'paid',
      'payment_method': 'split',
      'split_payments': splitPayload,
      'updated_at': nowIso,
    }).eq('id', orderId);

    await Future.wait<void>([
      () async {
        try {
          await SupabaseConfig.client.from('kitchen_orders').update({
            'status': 'completed',
            'updated_at': nowIso,
          }).eq('order_id', orderId).neq('status', 'cancelled');
        } catch (e) {
          debugPrint('[TableManagementService] close KOT note: $e');
        }
      }(),
      SupabaseConfig.client.from('restaurant_tables').update({
        'status': 'available',
        'updated_at': nowIso,
      }).eq('id', tableId),
    ]);
  }

  // ===== Reservations =====

  static Future<({List<TableReservationModel> reservations, bool fromServer})>
      fetchReservations(String restaurantId) async {
    List<Map<String, dynamic>> rows = [];
    var fromServer = false;
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('table_reservations')
              .select('*, restaurant_tables(name, capacity)')
              .eq('restaurant_id', restaurantId)
              .order('reservation_date', ascending: false)
              .order('reservation_time', ascending: false),
        );
        rows = List<Map<String, dynamic>>.from(res);
        fromServer = true;
        await OfflineSyncManager().saveSnapshot(
          'table_reservations',
          restaurantId,
          rows,
        );
      } catch (e) {
        debugPrint('[TableManagementService] fetchReservations fallback: $e');
        if (SupabaseConfig.isTransientNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }
    if (!fromServer) {
      rows = await OfflineSyncManager().loadSnapshot(
        'table_reservations',
        restaurantId,
      );
    }
    return (
      reservations: rows.map(TableReservationModel.fromJson).toList(),
      fromServer: fromServer,
    );
  }

  static Future<void> createReservation({
    required String restaurantId,
    required String tableId,
    required String customerName,
    String? customerPhone,
    String? customerEmail,
    required int partySize,
    required String reservationDate,
    required String reservationTime,
    int durationMinutes = 120,
    String? specialRequests,
  }) async {
    final payload = <String, dynamic>{
      'restaurant_id': restaurantId,
      'table_id': tableId,
      'customer_name': customerName.trim(),
      'party_size': partySize,
      'reservation_date': reservationDate,
      'reservation_time': reservationTime,
      'duration_minutes': durationMinutes,
      if (customerPhone != null && customerPhone.trim().isNotEmpty)
        'customer_phone': customerPhone.trim(),
      if (customerEmail != null && customerEmail.trim().isNotEmpty)
        'customer_email': customerEmail.trim(),
      if (specialRequests != null && specialRequests.trim().isNotEmpty)
        'special_requests': specialRequests.trim(),
    };
    await SupabaseConfig.client.from('table_reservations').insert(payload);
  }

  static Future<void> updateReservationStatus({
    required String id,
    required String status,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{'status': status};
    if (status == 'seated') {
      payload['arrival_time'] = nowIso;
    } else if (status == 'completed') {
      payload['departure_time'] = nowIso;
    }
    await SupabaseConfig.client
        .from('table_reservations')
        .update(payload)
        .eq('id', id);
  }

  static Future<void> deleteReservation(String id) async {
    await SupabaseConfig.client.from('table_reservations').delete().eq('id', id);
  }

  // ===== QR & NFC Stands =====

  static Future<String?> fetchRestaurantSlug(String restaurantId) async {
    try {
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('restaurants')
            .select('slug')
            .eq('id', restaurantId)
            .maybeSingle(),
      );
      return res?['slug']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<List<TableQrCodeModel>> fetchQrCodes(
      String restaurantId) async {
    try {
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('qr_codes')
            .select()
            .eq('restaurant_id', restaurantId)
            .eq('entity_type', 'table'),
      );
      return List<Map<String, dynamic>>.from(res)
          .map(TableQrCodeModel.fromJson)
          .toList();
    } catch (e) {
      debugPrint('[TableManagementService] fetchQrCodes error: $e');
      return const [];
    }
  }

  static Future<TableQrCodeModel> generateTableQrCode({
    required String restaurantId,
    required String entityId,
  }) async {
    final res = await SupabaseConfig.client.functions.invoke(
      'generate-qr-code',
      headers: const {'origin': defaultWebOrigin},
      body: {
        'entityType': 'table',
        'entityId': entityId,
      },
    );
    if (res.status < 200 || res.status >= 300) {
      final err = res.data is Map ? res.data['error'] : res.data;
      throw Exception(err?.toString() ?? 'Failed to generate QR code');
    }
    final data = res.data is Map ? Map<String, dynamic>.from(res.data) : {};
    final qr = data['qrCode'] is Map
        ? Map<String, dynamic>.from(data['qrCode'])
        : <String, dynamic>{};
    return TableQrCodeModel(
      id: qr['id']?.toString() ?? '',
      restaurantId: restaurantId,
      entityType: 'table',
      entityId: entityId,
      qrCodeData: '',
      qrCodeUrl: qr['qrCodeUrl']?.toString() ?? qr['scanUrl']?.toString(),
      isActive: true,
      qrScanCount: (qr['qrScanCount'] is num)
          ? (qr['qrScanCount'] as num).toInt()
          : 0,
      nfcTapCount: (qr['nfcTapCount'] is num)
          ? (qr['nfcTapCount'] as num).toInt()
          : 0,
    );
  }
}
