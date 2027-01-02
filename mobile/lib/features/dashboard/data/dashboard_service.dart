import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../models/dashboard_models.dart';

class DashboardService {
  static final DashboardService _instance = DashboardService._internal();
  factory DashboardService() => _instance;
  DashboardService._internal();

  /// Loads outlets this user is authorized to access plus a lookup-success flag.
  Future<({List<DashboardOutletOption> outlets, bool ok})>
      fetchAccessibleOutletsWithStatus() async {
    final access = AccessController();
    final currentId = access.restaurantId ?? '';
    final currentName = access.restaurantName ?? 'My Restaurant';
    final uid = access.userId ?? '';
    if (!access.isOwnerOrAdmin ||
        uid.isEmpty ||
        !ConnectivityService().isOnline.value) {
      return (
        outlets: currentId.isNotEmpty
            ? [DashboardOutletOption(id: currentId, name: currentName)]
            : const <DashboardOutletOption>[],
        ok: false,
      );
    }
    try {
      final idsRes = await SupabaseConfig.runRead(
        () => SupabaseConfig.client.rpc(
          'get_user_accessible_restaurants',
          params: {'p_user_id': uid},
        ),
      );
      final ids = idsRes is List
          ? idsRes
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList()
          : <String>[];
      if (ids.isEmpty) {
        return (
          outlets: currentId.isNotEmpty
              ? [DashboardOutletOption(id: currentId, name: currentName)]
              : const <DashboardOutletOption>[],
          ok: true,
        );
      }
      final res = await _fetchPaged(
        (from, to) => SupabaseConfig.client
            .from('restaurants')
            .select('id, name')
            .inFilter('id', ids)
            .order('name')
            .order('id')
            .range(from, to),
      );
      final list = res.rows
          .where((r) => (r['id']?.toString() ?? '').isNotEmpty)
          .map(
            (r) => DashboardOutletOption(
              id: r['id'].toString(),
              name: (r['name'] ?? 'Outlet').toString().trim(),
            ),
          )
          .toList();
      if (list.isEmpty && currentId.isNotEmpty) {
        return (
          outlets: [DashboardOutletOption(id: currentId, name: currentName)],
          ok: false,
        );
      }
      return (outlets: list, ok: !res.truncated);
    } catch (e) {
      debugPrint('[DashboardService] outlets note: $e');
      return (
        outlets: currentId.isNotEmpty
            ? [DashboardOutletOption(id: currentId, name: currentName)]
            : const <DashboardOutletOption>[],
        ok: false,
      );
    }
  }

  /// Loads outlets this user is authorized to access via `get_user_accessible_restaurants`.
  Future<List<DashboardOutletOption>> fetchAccessibleOutlets() async =>
      (await fetchAccessibleOutletsWithStatus()).outlets;

  static const int _pageSize = 500;
  static const int _maxPages = 10;
  static const Duration _mutationTimeout = Duration(seconds: 12);

  final Map<String, _DashboardStaticCache> _staticCache = {};
  final Map<String, int> _staticCacheGen = {};

  Future<({List<Map<String, dynamic>> rows, bool truncated})> _fetchPaged(
    Future<List<dynamic>> Function(int from, int to) fetchPage,
  ) async {
    final collected = <Map<String, dynamic>>[];
    final seenIds = <String>{};
    for (var page = 0; page < _maxPages; page++) {
      final from = page * _pageSize;
      final to = from + _pageSize - 1;
      final raw = await SupabaseConfig.runRead(() => fetchPage(from, to));
      final batch = List<Map<String, dynamic>>.from(raw);
      for (final row in batch) {
        final id = row['id']?.toString();
        if (id != null && id.isNotEmpty) {
          if (seenIds.add(id)) collected.add(row);
        } else {
          collected.add(row);
        }
      }
      if (batch.length < _pageSize) {
        return (rows: collected, truncated: false);
      }
    }
    return (rows: collected, truncated: true);
  }

  static String _escapeLike(String input) =>
      input.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  /// Fetches all role-gated dashboard data concurrently with isolated error handling
  /// and period-scoped `dashboard_orders_<period>` snapshots (never overwrites POS/Orders/Tables caches).
  Future<DashboardSnapshot> fetchDashboard({
    required String restaurantId,
    required DashboardPeriod period,
    required DashboardRole role,
    bool includeStatic = true,
  }) async {
    final now = DateTime.now();
    final startTodayLocal = DateTime(now.year, now.month, now.day);
    final DateTime rangeStartLocal;
    final DateTime rangeEndLocal;
    final DateTime prevStartLocal;
    final DateTime prevEndLocal;

    switch (period) {
      case DashboardPeriod.today:
        rangeStartLocal = startTodayLocal;
        rangeEndLocal = now.add(const Duration(minutes: 5));
        prevStartLocal = DateTime(now.year, now.month, now.day - 1);
        prevEndLocal = DateTime(
          now.year,
          now.month,
          now.day - 1,
          now.hour,
          now.minute + 5,
          now.second,
        );
      case DashboardPeriod.yday:
        rangeStartLocal = DateTime(now.year, now.month, now.day - 1);
        rangeEndLocal = startTodayLocal;
        prevStartLocal = DateTime(now.year, now.month, now.day - 2);
        prevEndLocal = rangeStartLocal;
      case DashboardPeriod.week:
        rangeStartLocal = DateTime(now.year, now.month, now.day - 6);
        rangeEndLocal = now.add(const Duration(minutes: 5));
        prevStartLocal = DateTime(now.year, now.month, now.day - 13);
        prevEndLocal = DateTime(
          now.year,
          now.month,
          now.day - 7,
          now.hour,
          now.minute + 5,
          now.second,
        );
    }

    final access = AccessController();
    final canSeeSales = role != DashboardRole.staff;
    final canSeeInventory =
        canSeeSales && access.hasSubscriptionAccess('inventory');
    final canSeeCancelLogs = canSeeSales &&
        (access.isOwnerOrAdmin ||
            access.hasPermission('audit.view') ||
            access.hasPermission('security.view'));
    final canSeeTables = access.hasSubscriptionAccess('tables') ||
        access.hasSubscriptionAccess('qsr-pos');
    final dateFmt = DateFormat('yyyy-MM-dd');
    final startDayStr = dateFmt.format(rangeStartLocal);
    final endDayStr = dateFmt.format(
      period == DashboardPeriod.yday ? rangeStartLocal : now,
    );

    List<Map<String, dynamic>> periodOrders = [];
    List<Map<String, dynamic>> prevOrders = [];
    List<Map<String, dynamic>> tables = [];
    List<Map<String, dynamic>> tickets = [];
    List<Map<String, dynamic>> expenses = [];
    List<Map<String, dynamic>> cancelLogs = [];
    List<Map<String, dynamic>> inventory = [];
    List<Map<String, dynamic>> staff = [];
    List<Map<String, dynamic>> timeClocks = [];
    List<Map<String, dynamic>> pendingLeaves = [];

    var staffOk = false;
    var staffTruncated = false;
    var staticDataTruncated = false;
    double? prevSalesOverride;
    var ordersOk = false;
    var tablesOk = false;
    var ticketsOk = false;
    var netTablesOk = false;
    var netTicketsOk = false;
    var expensesOk = !canSeeSales;
    var ordersUnavailable = false;
    var dataTruncated = false;
    var offlineCacheUsed = false;
    var clockStateKnown = false;
    Object? firstErr;
    final userEmail = (access.userEmail ?? '').toLowerCase().trim();
    Map<String, dynamic>? verifiedMyStaff;
    String? myOpenClockId;
    DateTime? myClockInAt;
    final ordersCacheKey = 'dashboard_orders_${period.name}';
    final reportingDay = dateFmt.format(now);

    final cachedStatic = _staticCache[restaurantId];
    final currentStaticGen = _staticCacheGen[restaurantId] ?? 0;
    final reuseStatic = !includeStatic &&
        cachedStatic != null &&
        cachedStatic.generation == currentStaticGen &&
        cachedStatic.reportingDay == reportingDay &&
        cachedStatic.role == role &&
        cachedStatic.userEmail == userEmail &&
        cachedStatic.canSeeTables == canSeeTables &&
        cachedStatic.canSeeInventory == canSeeInventory;

    if (reuseStatic) {
      tables = cachedStatic.tables;
      tickets = cachedStatic.tickets;
      inventory = cachedStatic.inventory;
      staff = cachedStatic.staff;
      timeClocks = cachedStatic.timeClocks;
      pendingLeaves = cachedStatic.pendingLeaves;
      verifiedMyStaff = cachedStatic.verifiedMyStaff;
      myOpenClockId = cachedStatic.myOpenClockId;
      myClockInAt = cachedStatic.myClockInAt;
      clockStateKnown = cachedStatic.clockStateKnown;
      tablesOk = cachedStatic.tablesOk;
      ticketsOk = cachedStatic.ticketsOk;
      staticDataTruncated = cachedStatic.staticDataTruncated;
      if (staticDataTruncated) dataTruncated = true;
    }

    final staticGen = !reuseStatic
        ? (_staticCacheGen[restaurantId] = (_staticCacheGen[restaurantId] ?? 0) + 1)
        : (_staticCacheGen[restaurantId] ?? 0);
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        if (canSeeSales)
          () async {
            try {
              final res = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('orders')
                    .select(
                      'id, order_number, entity_name, customer_name, status, payment_status, payment_method, split_payments, order_type, source, nc_reason, total, kitchen_items, items, created_at',
                    )
                    .eq('restaurant_id', restaurantId)
                    .gte('created_at', rangeStartLocal.toUtc().toIso8601String())
                    .lt('created_at', rangeEndLocal.toUtc().toIso8601String())
                    .order('created_at', ascending: false)
                    .order('id', ascending: false)
                    .range(from, to),
              );
              periodOrders = res.rows;
              if (res.truncated) dataTruncated = true;
              ordersOk = true;
              // Preserve complete period snapshot for offline calculations; drop redundant `items` when `kitchen_items` exists.
              final slimForCache = periodOrders.map((o) {
                final copy = Map<String, dynamic>.from(o);
                if (copy['kitchen_items'] != null) {
                  copy.remove('items');
                }
                return copy;
              }).toList();
              unawaited(
                OfflineSyncManager()
                    .saveSnapshot(ordersCacheKey, restaurantId, slimForCache)
                    .catchError((Object e) {
                  debugPrint('[DashboardService] orders cache note: $e');
                }),
              );
            } catch (e) {
              firstErr ??= e;
              debugPrint('[DashboardService] orders error: $e');
            }
          }(),
        if (canSeeSales)
          () async {
            try {
              final rpcRes = await SupabaseConfig.runRead(
                () => SupabaseConfig.client.rpc(
                  'get_dashboard_prev_sales',
                  params: {
                    'p_restaurant_id': restaurantId,
                    'p_start_utc': prevStartLocal.toUtc().toIso8601String(),
                    'p_end_utc': prevEndLocal.toUtc().toIso8601String(),
                  },
                ),
              );
              prevSalesOverride = DashboardAggregators.toDouble(rpcRes);
            } catch (rpcErr) {
              // Fall back to paged orders scan on any RPC error so prevSales never silently turns into 0.
              debugPrint('[DashboardService] prev sales rpc fallback: $rpcErr');
              try {
                final res = await _fetchPaged(
                  (from, to) => SupabaseConfig.client
                      .from('orders')
                      .select('id, status, payment_status, payment_method, order_type, source, nc_reason, total')
                      .eq('restaurant_id', restaurantId)
                      .gte('created_at', prevStartLocal.toUtc().toIso8601String())
                      .lt('created_at', prevEndLocal.toUtc().toIso8601String())
                      .order('id')
                      .range(from, to),
                );
                prevOrders = res.rows;
                if (res.truncated) dataTruncated = true;
              } catch (e) {
                debugPrint('[DashboardService] prev orders note: $e');
              }
            }
          }(),
        if (!reuseStatic && canSeeTables)
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('restaurant_tables')
                    .select('id, name, status')
                    .eq('restaurant_id', restaurantId)
                    .order('name'),
              );
              tables = List<Map<String, dynamic>>.from(res);
              tablesOk = true;
              netTablesOk = true;
              unawaited(
                OfflineSyncManager()
                    .saveSnapshot('dashboard_tables', restaurantId, tables)
                    .catchError((Object e) {
                  debugPrint('[DashboardService] tables cache note: $e');
                }),
              );
            } catch (e) {
              firstErr ??= e;
              debugPrint('[DashboardService] tables error: $e');
            }
          }(),
        if (!reuseStatic)
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('kitchen_orders')
                    .select('id, status, table_number, order_id')
                    .eq('restaurant_id', restaurantId)
                    .inFilter('status', ['new', 'pending', 'cooking', 'preparing', 'ready']),
              );
              tickets = List<Map<String, dynamic>>.from(res);
              ticketsOk = true;
              netTicketsOk = true;
              unawaited(
                OfflineSyncManager()
                    .saveSnapshot('dashboard_kitchen_orders', restaurantId, tickets)
                    .catchError((Object e) {
                  debugPrint('[DashboardService] tickets cache note: $e');
                }),
              );
            } catch (e) {
              firstErr ??= e;
              debugPrint('[DashboardService] tickets error: $e');
            }
          }(),
        if (canSeeSales)
          () async {
            try {
              final res = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('expenses')
                    .select('id, amount, payment_method, expense_date')
                    .eq('restaurant_id', restaurantId)
                    .gte('expense_date', startDayStr)
                    .lte('expense_date', endDayStr)
                    .order('id')
                    .range(from, to),
              );
              expenses = res.rows;
              if (res.truncated) dataTruncated = true;
              expensesOk = true;
            } catch (e) {
              debugPrint('[DashboardService] expenses note: $e');
            }
          }(),
        if (canSeeCancelLogs)
          () async {
            try {
              final res = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('bill_cancellation_logs')
                    .select('id, bill_amount, attempt_status, created_at')
                    .eq('restaurant_id', restaurantId)
                    .gte('created_at', rangeStartLocal.toUtc().toIso8601String())
                    .lt('created_at', rangeEndLocal.toUtc().toIso8601String())
                    .order('id')
                    .range(from, to),
              );
              cancelLogs = res.rows;
              if (res.truncated) dataTruncated = true;
            } catch (e) {
              debugPrint('[DashboardService] cancel logs note: $e');
            }
          }(),
        if (!reuseStatic && canSeeInventory)
          () async {
            try {
              final res = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('inventory_items')
                    .select('id, name, quantity, reorder_level, unit')
                    .eq('restaurant_id', restaurantId)
                    .order('id')
                    .range(from, to),
              );
              inventory = res.rows;
              if (res.truncated) {
                dataTruncated = true;
                staticDataTruncated = true;
              }
            } catch (e) {
              debugPrint('[DashboardService] inventory note: $e');
            }
          }(),
        if (!reuseStatic)
          () async {
            try {
              final res = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('staff')
                    .select('id, first_name, last_name, email, position, status, Shift')
                    .eq('restaurant_id', restaurantId)
                    .order('id')
                    .range(from, to),
              );
              staff = res.rows;
              staffOk = true;
              staffTruncated = res.truncated;
              if (res.truncated) {
                dataTruncated = true;
                staticDataTruncated = true;
              }
            } catch (e) {
              debugPrint('[DashboardService] staff note: $e');
            }
          }(),
        if (!reuseStatic)
          () async {
            try {
              final res = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('staff_time_clock')
                    .select('id, staff_id, clock_in, clock_out, clock_in_status')
                    .eq('restaurant_id', restaurantId)
                    .gte('clock_in', startTodayLocal.toUtc().toIso8601String())
                    .order('clock_in', ascending: false)
                    .order('id', ascending: false)
                    .range(from, to),
              );
              timeClocks = res.rows;
              if (res.truncated) {
                dataTruncated = true;
                staticDataTruncated = true;
              }
            } catch (e) {
              debugPrint('[DashboardService] time_clock note: $e');
            }
          }(),
        if (!reuseStatic && role != DashboardRole.staff)
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('staff_leave_requests')
                    .select('id, staff_id, leave_type, start_date, end_date, reason, status')
                    .eq('restaurant_id', restaurantId)
                    .eq('status', 'pending')
                    .order('created_at', ascending: false)
                    .limit(10),
              );
              pendingLeaves = List<Map<String, dynamic>>.from(res);
            } catch (e) {
              debugPrint('[DashboardService] leaves note: $e');
            }
          }(),
      ]);

      // Derive verifiedMyStaff from already-fetched staff list (avoids duplicate query).
      if (!reuseStatic && userEmail.isNotEmpty) {
        try {
          var matches = staff
              .where(
                (r) =>
                    (r['email'] ?? '').toString().toLowerCase().trim() ==
                    userEmail,
              )
              .toList();
          // Run targeted email lookup when bulk staff failed or was truncated (prevents false uniqueness across pages).
          if (!staffOk || staffTruncated) {
            final rows = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff')
                  .select('id, first_name, last_name, email, position, status, Shift')
                  .eq('restaurant_id', restaurantId)
                  .ilike('email', _escapeLike(userEmail))
                  .limit(5),
            );
            matches = List<Map<String, dynamic>>.from(rows)
                .where(
                  (r) =>
                      (r['email'] ?? '').toString().toLowerCase().trim() ==
                      userEmail,
                )
                .toList();
          }
          if (matches.length == 1) {
            final candidate = matches.first;
            final sid = candidate['id']?.toString() ?? '';
            if (sid.isNotEmpty) {
              final openRows = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('staff_time_clock')
                    .select('id, clock_in')
                    .eq('restaurant_id', restaurantId)
                    .eq('staff_id', sid)
                    .isFilter('clock_out', null)
                    .order('clock_in', ascending: false)
                    .limit(1),
              );
              final openList = List<Map<String, dynamic>>.from(openRows);
              if (openList.isNotEmpty) {
                myOpenClockId = openList.first['id']?.toString();
                myClockInAt = DateTime.tryParse(
                  openList.first['clock_in']?.toString() ?? '',
                )?.toLocal();
              }
              verifiedMyStaff = candidate;
              clockStateKnown = true;
            }
          } else {
            clockStateKnown = true;
          }
        } catch (e) {
          debugPrint('[DashboardService] verified myStaff note: $e');
        }
      }

      if (!reuseStatic && staticGen == _staticCacheGen[restaurantId]) {
        _staticCache[restaurantId] = _DashboardStaticCache(
          generation: staticGen,
          reportingDay: reportingDay,
          role: role,
          userEmail: userEmail,
          canSeeTables: canSeeTables,
          canSeeInventory: canSeeInventory,
          tables: tables,
          tickets: tickets,
          inventory: inventory,
          staff: staff,
          timeClocks: timeClocks,
          pendingLeaves: pendingLeaves,
          verifiedMyStaff: verifiedMyStaff,
          myOpenClockId: myOpenClockId,
          myClockInAt: myClockInAt,
          clockStateKnown: clockStateKnown,
          tablesOk: tablesOk,
          ticketsOk: ticketsOk,
          staticDataTruncated: staticDataTruncated,
        );
      }

      if (ordersOk || netTablesOk || netTicketsOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    // Fallback to period-scoped cache only when a read failed or ran offline.
    // Filter cached rows by requested range BEFORE empty checks so stale midnight caches trigger fallback / Unavailable.
    if (canSeeSales && !ordersOk) {
      offlineCacheUsed = true;
      final cached = await OfflineSyncManager()
          .loadSnapshot(ordersCacheKey, restaurantId);
      periodOrders = cached
          .where((o) =>
              DashboardAggregators.isInRange(o, rangeStartLocal, rangeEndLocal))
          .toList();
      if (periodOrders.isEmpty && period == DashboardPeriod.today) {
        final posCached =
            await OfflineSyncManager().loadSnapshot('orders', restaurantId);
        periodOrders = posCached
            .where((o) => DashboardAggregators.isInRange(
                  o,
                  rangeStartLocal,
                  rangeEndLocal,
                ))
            .toList();
      }
      if (periodOrders.isEmpty) {
        ordersUnavailable = true;
      }
    }
    if (canSeeTables && !tablesOk) {
      tables = await OfflineSyncManager()
          .loadSnapshot('dashboard_tables', restaurantId);
      if (tables.isEmpty) {
        tables = await OfflineSyncManager()
            .loadSnapshot('restaurant_tables', restaurantId);
      }
    }
    if (!ticketsOk) {
      tickets = await OfflineSyncManager()
          .loadSnapshot('dashboard_kitchen_orders', restaurantId);
      if (tickets.isEmpty) {
        tickets = await OfflineSyncManager()
            .loadSnapshot('kitchen_orders', restaurantId);
      }
    }

    if (canSeeSales) {
      periodOrders = await OfflineSyncManager()
          .mergeWithMirrors('orders', restaurantId, periodOrders);
    }
    tickets = await OfflineSyncManager()
        .mergeWithMirrors('kitchen_orders', restaurantId, tickets);

    // Enrich pending leaves with staff names
    final staffById = <String, Map<String, dynamic>>{
      for (final s in staff)
        if (s['id'] != null) s['id'].toString(): s,
    };
    final enrichedLeaves = pendingLeaves.map((l) {
      final m = staffById[l['staff_id']?.toString()];
      final name = [m?['first_name'], m?['last_name']]
          .where((e) => e != null && e.toString().trim().isNotEmpty)
          .join(' ');
      return {
        ...l,
        'staff_name': name.isNotEmpty ? name : 'Staff Member',
        'position': m?['position']?.toString() ?? '',
      };
    }).toList();

    // Use strictly verified email-linked staff record (never fallback to display name).
    final myStaffId = verifiedMyStaff?['id']?.toString();
    final myShiftLabel = verifiedMyStaff?['Shift']?.toString();

    return DashboardAggregators.buildSnapshot(
      period: period,
      periodOrders: periodOrders,
      prevPeriodOrders: prevOrders,
      tables: tables,
      openTickets: tickets,
      expenses: expenses,
      cancelLogs: cancelLogs,
      inventoryItems: inventory,
      staffList: staff,
      timeClocks: timeClocks,
      pendingLeaves: enrichedLeaves,
      nowLocal: now,
      rangeStartLocal: rangeStartLocal,
      rangeEndLocal: rangeEndLocal,
      expensesOk: expensesOk,
      ordersUnavailable: ordersUnavailable,
      dataTruncated: dataTruncated,
      myStaffId: myStaffId,
      myOpenClockId: myOpenClockId,
      myClockInAt: myClockInAt,
      myShiftLabel: myShiftLabel,
      offlineCacheUsed: offlineCacheUsed,
      clockStateKnown: clockStateKnown,
      prevSalesOverride: prevSalesOverride,
    );
  }

  Future<String> clockIn(String restaurantId, String staffId) async {
    // Prevent duplicate open attendance rows across devices.
    final existing = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('staff_time_clock')
          .select('id')
          .eq('restaurant_id', restaurantId)
          .eq('staff_id', staffId)
          .isFilter('clock_out', null)
          .order('clock_in', ascending: false)
          .limit(1),
    );
    final openRows = List<Map<String, dynamic>>.from(existing);
    if (openRows.isNotEmpty) {
      return openRows.first['id'].toString();
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final res = await SupabaseConfig.client
        .from('staff_time_clock')
        .insert({
          'restaurant_id': restaurantId,
          'staff_id': staffId,
          'clock_in': nowIso,
          // Match Web Index.tsx (`no_shift`) instead of falsely recording late clock-ins as `on_time`.
          'clock_in_status': 'no_shift',
        })
        .select('id')
        .single()
        .timeout(_mutationTimeout);
    return res['id'].toString();
  }

  Future<void> clockOut(String clockRowId) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final updated = await SupabaseConfig.client
        .from('staff_time_clock')
        .update({'clock_out': nowIso, 'updated_at': nowIso})
        .eq('id', clockRowId)
        .isFilter('clock_out', null)
        .select('id')
        .maybeSingle()
        .timeout(_mutationTimeout);
    if (updated == null) {
      throw StateError('Shift is already closed or unavailable');
    }
  }

  Future<void> decideLeave({
    required String leaveId,
    required bool approve,
    String? managerUserId,
  }) async {
    final updated = await SupabaseConfig.client
        .from('staff_leave_requests')
        .update({
          'status': approve ? 'approved' : 'denied',
          if (managerUserId != null && managerUserId.isNotEmpty)
            'approved_by': managerUserId,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', leaveId)
        .eq('status', 'pending')
        .select('id')
        .maybeSingle()
        .timeout(_mutationTimeout);
    if (updated == null) {
      throw StateError('Leave request is no longer pending or access denied');
    }
  }

  Future<void> submitLeaveRequest({
    required String restaurantId,
    required String staffId,
    required String leaveType,
    required DateTime startDate,
    required DateTime endDate,
    String? reason,
  }) async {
    final fmt = DateFormat('yyyy-MM-dd');
    await SupabaseConfig.client.from('staff_leave_requests').insert({
      'restaurant_id': restaurantId,
      'staff_id': staffId,
      'leave_type': leaveType,
      'start_date': fmt.format(startDate),
      'end_date': fmt.format(endDate),
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      'status': 'pending',
    }).timeout(_mutationTimeout);
  }
}

class _DashboardStaticCache {
  final int generation;
  final String reportingDay;
  final DashboardRole role;
  final String userEmail;
  final bool canSeeTables;
  final bool canSeeInventory;
  final List<Map<String, dynamic>> tables;
  final List<Map<String, dynamic>> tickets;
  final List<Map<String, dynamic>> inventory;
  final List<Map<String, dynamic>> staff;
  final List<Map<String, dynamic>> timeClocks;
  final List<Map<String, dynamic>> pendingLeaves;
  final Map<String, dynamic>? verifiedMyStaff;
  final String? myOpenClockId;
  final DateTime? myClockInAt;
  final bool clockStateKnown;
  final bool tablesOk;
  final bool ticketsOk;
  final bool staticDataTruncated;

  const _DashboardStaticCache({
    required this.generation,
    required this.reportingDay,
    required this.role,
    required this.userEmail,
    required this.canSeeTables,
    required this.canSeeInventory,
    required this.tables,
    required this.tickets,
    required this.inventory,
    required this.staff,
    required this.timeClocks,
    required this.pendingLeaves,
    required this.verifiedMyStaff,
    required this.myOpenClockId,
    required this.myClockInAt,
    required this.clockStateKnown,
    required this.tablesOk,
    required this.ticketsOk,
    required this.staticDataTruncated,
  });
}
