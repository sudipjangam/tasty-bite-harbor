import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/network/supabase_config.dart';
import '../models/reports_models.dart';

/// Pure CSV formatter matching web UTF-8 export style.
String rowsToCsv(List<String> headers, List<List<String>> rows) {
  String esc(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  final buf = StringBuffer();
  buf.writeln(headers.map(esc).join(','));
  for (final r in rows) {
    buf.writeln(r.map(esc).join(','));
  }
  return buf.toString();
}

double _toDouble(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '') ?? 0.0;
}

bool isNcOrder(Map<String, dynamic> o) {
  final type = (o['order_type'] ?? '').toString().toLowerCase();
  final pStatus = (o['payment_status'] ?? '').toString().toLowerCase();
  final pm = (o['payment_method'] ?? '').toString().toLowerCase();
  return type == 'nc' ||
      type == 'non-chargeable' ||
      pStatus == 'nc' ||
      pm == 'nc';
}

String resolveNcReason(Map<String, dynamic> o) {
  final r = (o['nc_reason'] ?? o['discount_notes'] ?? '').toString().trim();
  return r.isEmpty ? 'Unspecified' : r;
}

double getNcOrderValue(Map<String, dynamic> o) {
  final orig = _toDouble(o['original_subtotal']);
  if (orig > 0) return orig;
  final disc = _toDouble(o['discount_amount']);
  if (disc > 0) return disc;
  return _toDouble(o['total']);
}

/// Extract payment breakdown from orders (matching screenshot 7 tally logic).
({double cash, double upi, double card, double total, double unsettled})
    computePaymentBreakdown(List<Map<String, dynamic>> orders) {
  double cash = 0, upi = 0, card = 0, total = 0;
  for (final o in orders) {
    final status = (o['status'] ?? '').toString().toLowerCase();
    if (status == 'cancelled' || isNcOrder(o)) continue;
    final amt = _toDouble(o['total']);
    total += amt;

    final split = o['split_payments'];
    if (split is Map && split.isNotEmpty) {
      cash += _toDouble(split['cash']);
      upi += _toDouble(split['upi']);
      card += _toDouble(split['card']);
      continue;
    }
    if (split is List && split.isNotEmpty) {
      for (final p in split) {
        if (p is! Map) continue;
        final m = (p['method'] ?? '').toString().toLowerCase();
        final a = _toDouble(p['amount']);
        if (m.contains('cash')) {
          cash += a;
        } else if (m.contains('upi')) {
          upi += a;
        } else if (m.contains('card')) {
          card += a;
        }
      }
      continue;
    }
    final pm = (o['payment_method'] ?? '').toString().toLowerCase();
    if (pm.contains('cash')) {
      cash += amt;
    } else if (pm.contains('upi') || pm.contains('online')) {
      upi += amt;
    } else if (pm.contains('card')) {
      card += amt;
    }
  }
  final collected = cash + upi + card;
  final unsettled = (total - collected).clamp(0.0, double.infinity);
  return (
    cash: cash,
    upi: upi,
    card: card,
    total: total,
    unsettled: unsettled,
  );
}

List<Map<String, dynamic>> _parseOrderItemsList(Map<String, dynamic> o) {
  final ki = o['kitchen_items'];
  if (ki is List) {
    return ki
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  final items = o['items'];
  final out = <Map<String, dynamic>>[];
  if (items is List) {
    for (final raw in items) {
      final s = raw.toString().trim();
      if (s.isEmpty) continue;
      final qtyMatch = RegExp(r'^(\d+)\s*x\s+(.+)$', caseSensitive: false)
          .firstMatch(s);
      if (qtyMatch != null) {
        out.add({
          'name': qtyMatch.group(2)!.replaceAll('([])', '').trim(),
          'quantity': int.tryParse(qtyMatch.group(1)!) ?? 1,
          'price': 0.0,
        });
      } else {
        out.add({'name': s.replaceAll('([])', '').trim(), 'quantity': 1, 'price': 0.0});
      }
    }
  }
  return out;
}

/// Build Orders & Sales report (screenshot 7).
GeneratedReportData buildOrdersSalesReport(
  List<Map<String, dynamic>> orders,
  NumberFormat cur,
) {
  final valid = orders
      .where((o) =>
          (o['status'] ?? '').toString().toLowerCase() != 'cancelled' &&
          !isNcOrder(o))
      .toList();
  final pay = computePaymentBreakdown(orders);
  final discounts =
      valid.fold<double>(0, (s, o) => s + _toDouble(o['discount_amount']));
  final avg = valid.isNotEmpty ? pay.total / valid.length : 0.0;

  final byType = <String, int>{};
  for (final o in valid) {
    final t = (o['order_type'] ?? 'Other').toString().trim();
    final key = t.isEmpty
        ? 'Other'
        : '${t[0].toUpperCase()}${t.substring(1).toLowerCase()}';
    byType[key] = (byType[key] ?? 0) + 1;
  }
  const palette = [
    Color(0xFFF97316),
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
  ];
  int ci = 0;
  final slices = byType.entries
      .map((e) => ChartSlice(
            label: e.key,
            value: e.value.toDouble(),
            color: palette[ci++ % palette.length],
          ))
      .toList();

  final df = DateFormat('MMM dd, yyyy HH:mm');
  final rows = valid.map((o) {
    final dt =
        DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
    return [
      dt != null ? df.format(dt) : '-',
      (o['customer_name'] ?? 'Walk-in Customer').toString(),
      (o['customer_phone'] ?? o['customer_mobile'] ?? '-').toString(),
      (o['order_type'] ?? '-').toString(),
      (o['payment_method'] ?? '-').toString().toUpperCase(),
      cur.format(_toDouble(o['total'])),
    ];
  }).toList();

  return GeneratedReportData(
    title: 'Orders & Sales Report',
    chartTitle: 'Orders & Sales Report — Visual Breakdown',
    kpis: [
      ReportKpi(
        label: 'TOTAL REVENUE',
        value: NumberFormat.currency(
                locale: 'en_IN', symbol: '₹', decimalDigits: 2)
            .format(pay.total),
        valueColor: const Color(0xFFEC4899),
      ),
      ReportKpi(label: 'TOTAL ORDERS', value: '${valid.length}'),
      ReportKpi(label: 'AVG ORDER', value: cur.format(avg)),
      ReportKpi(label: 'TOTAL DISCOUNTS', value: cur.format(discounts)),
    ],
    columns: const [
      'ORDER DATE',
      'CUSTOMER',
      'PHONE',
      'TYPE',
      'PAYMENT',
      'AMOUNT'
    ],
    rows: rows,
    cashTotal: pay.cash,
    upiTotal: pay.upi,
    cardTotal: pay.card,
    unsettledTotal: pay.unsettled,
    showPaymentBreakdown: true,
    pieSlices: slices,
  );
}

/// Build Menu Items Sales Summary (screenshot 8).
GeneratedReportData buildMenuItemsReport({
  required List<Map<String, dynamic>> orders,
  required List<Map<String, dynamic>> menuItems,
  required NumberFormat cur,
}) {
  final soldQty = <String, int>{};
  final soldRev = <String, double>{};
  final catByName = <String, String>{};
  final priceByName = <String, double>{};
  final categories = <String>{};

  for (final m in menuItems) {
    final name = (m['name'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    final cat = (m['category'] ?? 'General').toString().trim();
    categories.add(cat);
    catByName[name.toLowerCase()] = cat;
    priceByName[name.toLowerCase()] = _toDouble(m['price']);
  }

  for (final o in orders) {
    if ((o['status'] ?? '').toString().toLowerCase() == 'cancelled') continue;
    for (final it in _parseOrderItemsList(o)) {
      final rawName = (it['name'] ?? '').toString().trim();
      final clean = rawName.split('@').first.trim();
      if (clean.isEmpty) continue;
      final qty = (it['quantity'] as num?)?.toInt() ?? 1;
      final price = _toDouble(it['price']) > 0
          ? _toDouble(it['price'])
          : (priceByName[clean.toLowerCase()] ?? 0);
      soldQty[clean] = (soldQty[clean] ?? 0) + qty;
      soldRev[clean] = (soldRev[clean] ?? 0) + (qty * price);
    }
  }

  final totalItemsSold = soldQty.values.fold<int>(0, (s, q) => s + q);
  final totalRev = soldRev.values.fold<double>(0, (s, r) => s + r);

  final allNames = <String>{
    ...soldQty.keys,
    ...menuItems.map((m) => (m['name'] ?? '').toString().trim()),
  }..removeWhere((s) => s.isEmpty);

  final sorted = allNames.toList()
    ..sort((a, b) => (soldQty[b] ?? 0).compareTo(soldQty[a] ?? 0));

  final bars = sorted
      .where((n) => (soldQty[n] ?? 0) > 0)
      .take(6)
      .map((n) => (label: n, value: (soldQty[n] ?? 0).toDouble()))
      .toList();

  final rows = sorted.map((name) {
    final key = name.toLowerCase();
    return [
      name,
      catByName[key] ?? 'Custom Item',
      cur.format(priceByName[key] ?? 0),
      '${soldQty[name] ?? 0}',
      cur.format(soldRev[name] ?? 0),
    ];
  }).toList();

  return GeneratedReportData(
    title: 'Menu Item Sales Summary',
    chartTitle: 'Menu Item Sales Summary — Visual Breakdown',
    kpis: [
      ReportKpi(label: 'TOTAL MENU ITEMS', value: '${menuItems.length}'),
      ReportKpi(label: 'ITEMS SOLD', value: '$totalItemsSold'),
      ReportKpi(
        label: 'TOTAL REVENUE',
        value: NumberFormat.currency(
                locale: 'en_IN', symbol: '₹', decimalDigits: 2)
            .format(totalRev),
        valueColor: const Color(0xFFEC4899),
      ),
      ReportKpi(label: 'CATEGORIES', value: '${categories.length}'),
    ],
    columns: const ['ITEM NAME', 'CATEGORY', 'RATE (₹)', 'QTY SOLD', 'REVENUE'],
    rows: rows,
    barPoints: bars,
  );
}

/// Build Staff Cancellation Pattern Analysis (screenshot 6).
List<({String staffName, int cashCancels, int denied, double totalVal, bool isWatch})>
    buildCancelPatternAnalysis(List<BillCancelLogModel> logs) {
  final map = <String, ({int cash, int denied, double val})>{};
  for (final l in logs) {
    final cur = map[l.staffName] ?? (cash: 0, denied: 0, val: 0.0);
    final isCash = l.paymentMethod.toLowerCase().contains('cash');
    map[l.staffName] = (
      cash: cur.cash +
          (l.attemptStatus == 'approved' && isCash ? 1 : 0),
      denied: cur.denied + (l.attemptStatus == 'denied' ? 1 : 0),
      val: cur.val + (l.attemptStatus == 'approved' ? l.billAmount : 0),
    );
  }
  final out = map.entries
      .map((e) => (
            staffName: e.key,
            cashCancels: e.value.cash,
            denied: e.value.denied,
            totalVal: e.value.val,
            isWatch: e.value.cash >= 1 || e.value.denied >= 1,
          ))
      .toList()
    ..sort((a, b) => b.totalVal.compareTo(a.totalVal));
  return out;
}

/// Supabase data fetcher for all Reporting tabs.
class ReportsService {
  Future<List<Map<String, dynamic>>> fetchOrders(
    String rid,
    DateTimeRange range,
  ) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('orders')
          .select()
          .eq('restaurant_id', rid)
          .gte('created_at', range.start.toUtc().toIso8601String())
          .lte('created_at', range.end.toUtc().toIso8601String())
          .order('created_at', ascending: false)
          .limit(2000),
    );
    return List<Map<String, dynamic>>.from(res);
  }

  Future<int> fetchCount(
    String tableName,
    String rid, {
    DateTimeRange? range,
  }) async {
    final resp = await SupabaseConfig.runRead(() {
      var q = SupabaseConfig.client
          .from(tableName)
          .select('id')
          .eq('restaurant_id', rid);
      if (range != null) {
        q = q
            .gte('created_at', range.start.toUtc().toIso8601String())
            .lte('created_at', range.end.toUtc().toIso8601String());
      }
      return q.count();
    });
    return resp.count;
  }

  Future<List<Map<String, dynamic>>> fetchTable(
    String tableName,
    String rid, {
    DateTimeRange? range,
    int limit = 1000,
  }) async {
    final res = await SupabaseConfig.runRead(() {
      var q = SupabaseConfig.client
          .from(tableName)
          .select()
          .eq('restaurant_id', rid);
      if (range != null) {
        q = q
            .gte('created_at', range.start.toUtc().toIso8601String())
            .lte('created_at', range.end.toUtc().toIso8601String());
      }
      return q.limit(limit);
    });
    return List<Map<String, dynamic>>.from(res);
  }

  Future<List<BillCancelLogModel>> fetchCancelLogs(
    String rid, {
    int days = 30,
  }) async {
    final now = DateTime.now();
    final since = days <= 1
        ? DateTime(now.year, now.month, now.day)
        : DateTime(now.year, now.month, now.day).subtract(Duration(days: days));
    try {
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('bill_cancellation_logs')
            .select(
                'id, restaurant_name, bill_number, customer_name, bill_amount, payment_method, attempt_status, attempted_by_name, staff_role, reason, items_summary, created_at')
            .eq('restaurant_id', rid)
            .gte('created_at', since.toUtc().toIso8601String())
            .order('created_at', ascending: false)
            .limit(200),
      );
      return List<Map<String, dynamic>>.from(res)
          .map(BillCancelLogModel.fromMap)
          .toList();
    } catch (e) {
      debugPrint('[ReportsService] bill_cancellation_logs note: $e');
      return [];
    }
  }

  Future<GeneratedReportData> generateCategoryReport({
    required String categoryId,
    required String rid,
    required DateTimeRange range,
    required List<Map<String, dynamic>> orders,
    required NumberFormat cur,
  }) async {
    if (categoryId == 'orders_sales') {
      return buildOrdersSalesReport(orders, cur);
    }
    if (categoryId == 'menu_items') {
      final menu = await fetchTable('menu_items', rid);
      return buildMenuItemsReport(orders: orders, menuItems: menu, cur: cur);
    }
    if (categoryId == 'inventory') {
      final rows = await fetchTable('inventory_items', rid);
      final low = rows.where((r) {
        final q = _toDouble(r['quantity']);
        final min = _toDouble(r['reorder_level']);
        return min > 0 && q <= min;
      }).length;
      final val = rows.fold<double>(
          0, (s, r) => s + _toDouble(r['quantity']) * _toDouble(r['cost_per_unit']));
      return GeneratedReportData(
        title: 'Inventory Report',
        chartTitle: 'Inventory Snapshot',
        kpis: [
          ReportKpi(label: 'TOTAL ITEMS', value: '${rows.length}'),
          ReportKpi(
            label: 'LOW STOCK',
            value: '$low',
            valueColor: const Color(0xFFE11D48),
          ),
          ReportKpi(label: 'STOCK VALUE', value: cur.format(val)),
          ReportKpi(label: 'HEALTHY', value: '${rows.length - low}'),
        ],
        columns: const ['NAME', 'CATEGORY', 'QTY', 'UNIT', 'REORDER'],
        rows: rows
            .map((r) => [
                  (r['name'] ?? '-').toString(),
                  (r['category'] ?? '-').toString(),
                  _toDouble(r['quantity']).toStringAsFixed(1),
                  (r['unit'] ?? '-').toString(),
                  _toDouble(r['reorder_level']).toStringAsFixed(1),
                ])
            .toList(),
      );
    }
    if (categoryId == 'customers' || categoryId == 'repeat_customers') {
      final all = await fetchTable('customers', rid);
      final filtered = categoryId == 'repeat_customers'
          ? all.where((c) => ((c['visit_count'] as num?)?.toInt() ?? 0) > 1).toList()
          : all;
      final spent =
          filtered.fold<double>(0, (s, c) => s + _toDouble(c['total_spent']));
      return GeneratedReportData(
        title: categoryId == 'repeat_customers'
            ? 'Repeat Customers Report'
            : 'Customers Report',
        chartTitle: 'Top Customers',
        kpis: [
          ReportKpi(label: 'CUSTOMERS', value: '${filtered.length}'),
          ReportKpi(label: 'TOTAL SPENT', value: cur.format(spent)),
          ReportKpi(
            label: 'LOYALTY',
            value:
                '${filtered.where((c) => c['loyalty_enrolled'] == true).length}',
          ),
          ReportKpi(
            label: 'AVG SPENT',
            value: cur.format(
                filtered.isNotEmpty ? spent / filtered.length : 0),
          ),
        ],
        columns: const ['NAME', 'PHONE', 'VISITS', 'POINTS', 'SPENT'],
        rows: filtered
            .map((c) => [
                  (c['name'] ?? '-').toString(),
                  (c['phone'] ?? '-').toString(),
                  '${c['visit_count'] ?? 0}',
                  '${c['loyalty_points'] ?? 0}',
                  cur.format(_toDouble(c['total_spent'])),
                ])
            .toList(),
      );
    }
    if (categoryId == 'staff') {
      final rows = await fetchTable('staff', rid);
      return GeneratedReportData(
        title: 'Staff Report',
        chartTitle: 'Team Overview',
        kpis: [
          ReportKpi(label: 'TOTAL STAFF', value: '${rows.length}'),
          ReportKpi(
            label: 'ACTIVE',
            value: '${rows.where((r) => r['status'] != 'inactive').length}',
          ),
        ],
        columns: const ['NAME', 'POSITION', 'PHONE', 'STATUS'],
        rows: rows
            .map((r) => [
                  '${r['first_name'] ?? ''} ${r['last_name'] ?? ''}'.trim(),
                  (r['position'] ?? '-').toString(),
                  (r['phone'] ?? '-').toString(),
                  (r['status'] ?? '-').toString(),
                ])
            .toList(),
      );
    }
    if (categoryId == 'suppliers') {
      final rows = await fetchTable('suppliers', rid);
      return GeneratedReportData(
        title: 'Suppliers Report',
        chartTitle: 'Suppliers Directory',
        kpis: [
          ReportKpi(label: 'SUPPLIERS', value: '${rows.length}'),
        ],
        columns: const ['NAME', 'CONTACT', 'PHONE', 'EMAIL'],
        rows: rows
            .map((r) => [
                  (r['name'] ?? '-').toString(),
                  (r['contact_person'] ?? '-').toString(),
                  (r['phone'] ?? '-').toString(),
                  (r['email'] ?? '-').toString(),
                ])
            .toList(),
      );
    }
    if (categoryId == 'expenses') {
      final rows = await fetchTable('expenses', rid, range: range);
      final total = rows.fold<double>(0, (s, r) => s + _toDouble(r['amount']));
      return GeneratedReportData(
        title: 'Expenses Report',
        chartTitle: 'Expense Summary',
        kpis: [
          ReportKpi(label: 'TOTAL EXPENSES', value: cur.format(total)),
          ReportKpi(label: 'ENTRIES', value: '${rows.length}'),
        ],
        columns: const ['CATEGORY', 'DESCRIPTION', 'METHOD', 'AMOUNT'],
        rows: rows
            .map((r) => [
                  (r['category'] ?? '-').toString(),
                  (r['description'] ?? '-').toString(),
                  (r['payment_method'] ?? '-').toString().toUpperCase(),
                  cur.format(_toDouble(r['amount'])),
                ])
            .toList(),
      );
    }
    if (categoryId == 'recipes') {
      final rows = await fetchTable('recipes', rid);
      return GeneratedReportData(
        title: 'Recipes Report',
        chartTitle: 'Recipe Costing',
        kpis: [ReportKpi(label: 'RECIPES', value: '${rows.length}')],
        columns: const ['NAME', 'CATEGORY', 'PREP TIME', 'COST'],
        rows: rows
            .map((r) => [
                  (r['name'] ?? '-').toString(),
                  (r['category'] ?? '-').toString(),
                  '${r['prep_time_minutes'] ?? '-'} min',
                  cur.format(_toDouble(r['total_cost'])),
                ])
            .toList(),
      );
    }
    final rows = await fetchTable('promotion_campaigns', rid);
    return GeneratedReportData(
      title: 'Promotions Report',
      chartTitle: 'Active Campaigns',
      kpis: [ReportKpi(label: 'CAMPAIGNS', value: '${rows.length}')],
      columns: const ['NAME', 'CODE', 'DISCOUNT', 'STATUS'],
      rows: rows
          .map((r) => [
                (r['name'] ?? '-').toString(),
                (r['promo_code'] ?? '-').toString(),
                '${r['discount_percentage'] ?? r['discount_amount'] ?? 0}',
                (r['status'] ?? '-').toString(),
              ])
          .toList(),
    );
  }
}
