import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import 'analytics_models.dart';

class AnalyticsBundle {
  final List<Map<String, dynamic>> orders;
  final List<Map<String, dynamic>> roomOrders;
  final List<Map<String, dynamic>> prevOrders;
  final List<Map<String, dynamic>> prevRoomOrders;
  final List<Map<String, dynamic>> roomBillings;
  final List<Map<String, dynamic>> prevRoomBillings;
  final List<Map<String, dynamic>> menuItems;
  final List<Map<String, dynamic>> qrStands;
  final List<Map<String, dynamic>> venueEvents;
  final int totalCustomersInDb;
  final bool isOfflineSnapshot;
  final String? cachedAtIso;
  final String? reportingDateIso;
  final String? warning;

  const AnalyticsBundle({
    required this.orders,
    required this.roomOrders,
    required this.prevOrders,
    this.prevRoomOrders = const [],
    required this.roomBillings,
    required this.prevRoomBillings,
    required this.menuItems,
    required this.qrStands,
    required this.venueEvents,
    required this.totalCustomersInDb,
    this.isOfflineSnapshot = false,
    this.cachedAtIso,
    this.reportingDateIso,
    this.warning,
  });
}

class AnalyticsService {
  Future<List<Map<String, dynamic>>> _fetchCursorOrders({
    required String table,
    required String columns,
    required String restaurantId,
    required String startIso,
    required String endExclusiveIso,
  }) async {
    const pageSize = 1000;
    const maxPages = 200;
    final all = <Map<String, dynamic>>[];
    final seen = <String>{};
    String? lastCreatedAt;
    String? lastId;

    for (int page = 0; page < maxPages; page++) {
      final res = await SupabaseConfig.runRead(() {
        var q = SupabaseConfig.client
            .from(table)
            .select(columns)
            .eq('restaurant_id', restaurantId)
            .eq('status', 'completed')
            .gte('created_at', startIso)
            .lt('created_at', endExclusiveIso);
        if (lastCreatedAt != null && lastId != null) {
          q = q.or(
            'created_at.lt.$lastCreatedAt,and(created_at.eq.$lastCreatedAt,id.gt.$lastId)',
          );
        }
        return q
            .order('created_at', ascending: false)
            .order('id', ascending: true)
            .limit(pageSize);
      });
      final batch = List<Map<String, dynamic>>.from(res);
      for (final row in batch) {
        final id = (row['id'] ?? '').toString();
        if (id.isNotEmpty && !seen.add(id)) continue;
        all.add(row);
      }
      if (batch.length < pageSize) break;
      final last = batch.last;
      lastCreatedAt = last['created_at']?.toString();
      lastId = last['id']?.toString();
      if (lastCreatedAt == null || lastId == null) break;
      if (page == maxPages - 1) {
        throw StateError('Too many rows in $table (>$maxPages pages). Narrow the range.');
      }
    }
    return all;
  }

  Future<List<Map<String, dynamic>>> _fetchPagedRoomBillings({
    required String restaurantId,
    required String columns,
    required String startDate,
    required String endDate,
  }) async {
    const pageSize = 1000;
    const maxPages = 100;
    final all = <Map<String, dynamic>>[];
    for (int page = 0; page < maxPages; page++) {
      final from = page * pageSize;
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('room_billings')
            .select(columns)
            .eq('restaurant_id', restaurantId)
            .eq('payment_status', 'paid')
            .gte('checkout_date', startDate)
            .lte('checkout_date', endDate)
            .order('checkout_date', ascending: false)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1),
      );
      final batch = List<Map<String, dynamic>>.from(res);
      all.addAll(batch);
      if (batch.length < pageSize) break;
      if (page == maxPages - 1) {
        throw StateError('Too many room_billings rows (>$maxPages pages).');
      }
    }
    return all;
  }

  Future<List<Map<String, dynamic>>> _fetchPagedVenueEvents({
    required String restaurantId,
    required String startIso,
    required String endExclusiveIso,
  }) async {
    const pageSize = 1000;
    const maxPages = 50;
    final all = <Map<String, dynamic>>[];
    for (int page = 0; page < maxPages; page++) {
      final from = page * pageSize;
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('venue_analytics_events')
            .select('id, source, event_type, target, created_at')
            .eq('restaurant_id', restaurantId)
            .gte('created_at', startIso)
            .lt('created_at', endExclusiveIso)
            .order('created_at', ascending: false)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1),
      );
      final batch = List<Map<String, dynamic>>.from(res);
      all.addAll(batch);
      if (batch.length < pageSize) break;
      if (page == maxPages - 1) {
        throw StateError('Too many venue_analytics_events rows.');
      }
    }
    return all;
  }

  Future<int> _fetchCustomerCount(String restaurantId) async {
    final resp = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('customers')
          .select('id')
          .eq('restaurant_id', restaurantId)
          .count(),
    );
    return resp.count;
  }

  Future<AnalyticsBundle> loadBundle({
    required String restaurantId,
    required AnalyticsRange range,
    DateTime? clockNow,
  }) async {
    final now = clockNow ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDay = DateTime(today.year, today.month, today.day - (range.days - 1));
    final nextMidnight = DateTime(today.year, today.month, today.day + 1);
    final prevStart = DateTime(startDay.year, startDay.month, startDay.day - range.days);
    final df = DateFormat('yyyy-MM-dd');
    final prevEndDate = DateTime(startDay.year, startDay.month, startDay.day - 1);
    final reportingDateIso = df.format(today);
    final snapshotKey = 'analytics_bundle_${range.name}';

    if (ConnectivityService().isOnline.value) {
      final warnings = <String>[];
      Future<T> guard<T>(String label, Future<T> future, T fallback) async {
        try {
          return await future;
        } catch (e) {
          debugPrint('[AnalyticsService] $label failed: $e');
          warnings.add(label);
          return fallback;
        }
      }

      try {
        // Core order datasets propagate errors so partial reads never masquerade as full revenue.
        final results = await Future.wait<dynamic>([
          _fetchCursorOrders(
            table: 'orders',
            columns:
                'id, total, status, order_type, payment_method, payment_status, split_payments, items, kitchen_items, customer_name, customer_phone, created_at',
            restaurantId: restaurantId,
            startIso: startDay.toUtc().toIso8601String(),
            endExclusiveIso: nextMidnight.toUtc().toIso8601String(),
          ),
          guard<List<Map<String, dynamic>>>(
            'room-service orders',
            _fetchCursorOrders(
              table: 'room_food_orders',
              columns: 'id, order_id, total, status, items, customer_name, created_at',
              restaurantId: restaurantId,
              startIso: startDay.toUtc().toIso8601String(),
              endExclusiveIso: nextMidnight.toUtc().toIso8601String(),
            ),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'prior-period orders',
            _fetchCursorOrders(
              table: 'orders',
              columns:
                  'id, total, status, order_type, payment_method, payment_status, customer_name, customer_phone, created_at',
              restaurantId: restaurantId,
              startIso: prevStart.toUtc().toIso8601String(),
              endExclusiveIso: startDay.toUtc().toIso8601String(),
            ),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'prior-period room-service orders',
            _fetchCursorOrders(
              table: 'room_food_orders',
              columns: 'id, order_id, total, status, customer_name, created_at',
              restaurantId: restaurantId,
              startIso: prevStart.toUtc().toIso8601String(),
              endExclusiveIso: startDay.toUtc().toIso8601String(),
            ),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'hotel billings',
            _fetchPagedRoomBillings(
              restaurantId: restaurantId,
              columns: 'id, total_amount, food_orders_total, payment_status, checkout_date',
              startDate: df.format(startDay),
              endDate: df.format(today),
            ),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'prior-period hotel billings',
            _fetchPagedRoomBillings(
              restaurantId: restaurantId,
              columns: 'id, total_amount, food_orders_total, payment_status, checkout_date',
              startDate: df.format(prevStart),
              endDate: df.format(prevEndDate),
            ),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'menu catalog',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('menu_items')
                  .select('id, name, category, price, is_available')
                  .eq('restaurant_id', restaurantId),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'QR/NFC stands',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('qr_codes')
                  .select('id, name, entity_type, is_active, qr_scan_count, nfc_tap_count')
                  .eq('restaurant_id', restaurantId),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard<List<Map<String, dynamic>>>(
            'microsite events',
            _fetchPagedVenueEvents(
              restaurantId: restaurantId,
              startIso: startDay.toUtc().toIso8601String(),
              endExclusiveIso: nextMidnight.toUtc().toIso8601String(),
            ),
            <Map<String, dynamic>>[],
          ),
          guard<int>(
            'CRM count',
            _fetchCustomerCount(restaurantId),
            0,
          ),
        ]);

        final cachedAtIso = DateTime.now().toIso8601String();
        final bundle = AnalyticsBundle(
          orders: List<Map<String, dynamic>>.from(results[0] as List),
          roomOrders: List<Map<String, dynamic>>.from(results[1] as List),
          prevOrders: List<Map<String, dynamic>>.from(results[2] as List),
          prevRoomOrders: List<Map<String, dynamic>>.from(results[3] as List),
          roomBillings: List<Map<String, dynamic>>.from(results[4] as List),
          prevRoomBillings: List<Map<String, dynamic>>.from(results[5] as List),
          menuItems: List<Map<String, dynamic>>.from(results[6] as List),
          qrStands: List<Map<String, dynamic>>.from(results[7] as List),
          venueEvents: List<Map<String, dynamic>>.from(results[8] as List),
          totalCustomersInDb: results[9] is int ? results[9] as int : 0,
          cachedAtIso: cachedAtIso,
          reportingDateIso: reportingDateIso,
          warning: warnings.isNotEmpty
              ? 'Partial data — failed to load: ${warnings.join(", ")}'
              : null,
        );

        // Cache persistence is best-effort, capped, and only stores complete snapshots.
        if (warnings.isEmpty && bundle.orders.length <= 1500) {
          unawaited(
            OfflineSyncManager().saveSnapshot(
              snapshotKey,
              restaurantId,
              [
                {
                  'range': range.name,
                  'cachedAtIso': cachedAtIso,
                  'reportingDateIso': reportingDateIso,
                  'orders': bundle.orders,
                  'roomOrders': bundle.roomOrders,
                  'prevOrders': bundle.prevOrders,
                  'prevRoomOrders': bundle.prevRoomOrders,
                  'roomBillings': bundle.roomBillings,
                'prevRoomBillings': bundle.prevRoomBillings,
                'menuItems': bundle.menuItems,
                'qrStands': bundle.qrStands,
                'venueEvents': bundle.venueEvents,
                'totalCustomersInDb': bundle.totalCustomersInDb,
              },
            ],
            ),
          );
        }
        return bundle;
      } catch (e) {
        debugPrint('[AnalyticsService] online load failed: $e');
      }
    }

    final cached = await OfflineSyncManager().loadSnapshot(snapshotKey, restaurantId);
    if (cached.isNotEmpty) {
      final snap = cached.first;
      return AnalyticsBundle(
        orders: List<Map<String, dynamic>>.from((snap['orders'] as List?) ?? const []),
        roomOrders: List<Map<String, dynamic>>.from((snap['roomOrders'] as List?) ?? const []),
        prevOrders: List<Map<String, dynamic>>.from((snap['prevOrders'] as List?) ?? const []),
        prevRoomOrders:
            List<Map<String, dynamic>>.from((snap['prevRoomOrders'] as List?) ?? const []),
        roomBillings: List<Map<String, dynamic>>.from((snap['roomBillings'] as List?) ?? const []),
        prevRoomBillings:
            List<Map<String, dynamic>>.from((snap['prevRoomBillings'] as List?) ?? const []),
        menuItems: List<Map<String, dynamic>>.from((snap['menuItems'] as List?) ?? const []),
        qrStands: List<Map<String, dynamic>>.from((snap['qrStands'] as List?) ?? const []),
        venueEvents: List<Map<String, dynamic>>.from((snap['venueEvents'] as List?) ?? const []),
        totalCustomersInDb: asAnalyticsInt(snap['totalCustomersInDb']),
        isOfflineSnapshot: true,
        cachedAtIso: snap['cachedAtIso']?.toString(),
        reportingDateIso: snap['reportingDateIso']?.toString(),
        warning: 'Showing last synced offline snapshot (${range.label}).',
      );
    }

    return const AnalyticsBundle(
      orders: [],
      roomOrders: [],
      prevOrders: [],
      roomBillings: [],
      prevRoomBillings: [],
      menuItems: [],
      qrStands: [],
      venueEvents: [],
      totalCustomersInDb: 0,
      isOfflineSnapshot: true,
      warning: 'No offline snapshot cached for this range yet.',
    );
  }
}
