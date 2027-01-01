import 'dart:math' as math;
import 'package:intl/intl.dart';

enum AnalyticsRange {
  d7(7, '7D'),
  d30(30, '30D'),
  d90(90, '90D'),
  y1(365, '1Y');

  final int days;
  final String label;
  const AnalyticsRange(this.days, this.label);
}

class AnalyticsDailyPoint {
  final DateTime date;
  final double revenue;
  final int orders;
  final int uniqueCustomers;

  const AnalyticsDailyPoint({
    required this.date,
    required this.revenue,
    required this.orders,
    required this.uniqueCustomers,
  });
}

class AnalyticsSlice {
  final String label;
  final double amount;
  final int count;
  final double percentage;

  const AnalyticsSlice({
    required this.label,
    required this.amount,
    required this.count,
    required this.percentage,
  });
}

class AnalyticsTopItem {
  final String name;
  final String category;
  final int qty;
  final double revenue;
  final bool inStock;
  final String trend; // 'up' | 'down' | 'stable'

  const AnalyticsTopItem({
    required this.name,
    required this.category,
    required this.qty,
    required this.revenue,
    required this.inStock,
    required this.trend,
  });
}

class AnalyticsStandRow {
  final String id;
  final String name;
  final String type;
  final int qrScans;
  final int nfcTaps;

  const AnalyticsStandRow({
    required this.id,
    required this.name,
    required this.type,
    required this.qrScans,
    required this.nfcTaps,
  });
}

class AnalyticsStandsSummary {
  final int activeStands;
  final int totalQrScans;
  final int totalNfcTaps;
  final int qrEvents;
  final int nfcEvents;
  final int pageViews;
  final int menuOpens;
  final int buttonClicks;
  final List<MapEntry<String, int>> topActions;
  final List<AnalyticsStandRow> rows;

  const AnalyticsStandsSummary({
    required this.activeStands,
    required this.totalQrScans,
    required this.totalNfcTaps,
    required this.qrEvents,
    required this.nfcEvents,
    required this.pageViews,
    required this.menuOpens,
    required this.buttonClicks,
    required this.topActions,
    required this.rows,
  });
}

class AnalyticsForecastPoint {
  final DateTime date;
  final double predicted;
  final double low;
  final double high;

  const AnalyticsForecastPoint({
    required this.date,
    required this.predicted,
    required this.low,
    required this.high,
  });
}

class AnalyticsSnapshot {
  final double totalRevenue;
  final double restaurantRevenue;
  final double hotelRevenue;
  final int totalOrders;
  final int ordersToday;
  final int uniqueCustomers;
  final int totalCustomersInDb;
  final double avgOrderValue;
  final double? prevRevenue;
  final int? prevOrders;
  final int? prevCustomers;
  final double? prevAov;
  final List<AnalyticsDailyPoint> dailyTrend;
  final List<AnalyticsSlice> paymentMix;
  final List<AnalyticsSlice> channelMix;
  final List<AnalyticsSlice> categoryMix;
  final List<AnalyticsTopItem> topItems;
  final AnalyticsStandsSummary stands;
  final List<AnalyticsForecastPoint> forecast7d;
  final List<AnalyticsForecastPoint> forecast14d;
  final List<AnalyticsForecastPoint> forecast30d;

  const AnalyticsSnapshot({
    required this.totalRevenue,
    required this.restaurantRevenue,
    required this.hotelRevenue,
    required this.totalOrders,
    required this.ordersToday,
    required this.uniqueCustomers,
    required this.totalCustomersInDb,
    required this.avgOrderValue,
    this.prevRevenue,
    this.prevOrders,
    this.prevCustomers,
    this.prevAov,
    required this.dailyTrend,
    required this.paymentMix,
    required this.channelMix,
    required this.categoryMix,
    required this.topItems,
    required this.stands,
    required this.forecast7d,
    required this.forecast14d,
    required this.forecast30d,
  });
}

double asAnalyticsDouble(dynamic v) {
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : 0.0;
  }
  final parsed = double.tryParse(v?.toString() ?? '');
  return (parsed != null && parsed.isFinite) ? parsed : 0.0;
}

int asAnalyticsInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

DateTime? parseAnalyticsDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toLocal();
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  final dt = DateTime.tryParse(s);
  return dt?.toLocal();
}

bool isChargeableCompleted(Map<String, dynamic> o) {
  final status = (o['status'] ?? '').toString().toLowerCase();
  if (status != 'completed') return false;
  final type = (o['order_type'] ?? '').toString().toLowerCase();
  final ps = (o['payment_status'] ?? '').toString().toLowerCase();
  final pm = (o['payment_method'] ?? '').toString().toLowerCase();
  return type != 'nc' &&
      type != 'non-chargeable' &&
      type != 'non_chargeable' &&
      ps != 'nc' &&
      pm != 'nc';
}

String? _customerKey(Map<String, dynamic> o) {
  final phone =
      (o['customer_phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
  if (phone.length >= 6) {
    return 'p:${phone.length > 10 ? phone.substring(phone.length - 10) : phone}';
  }
  final name = (o['customer_name'] ?? '').toString().trim().toLowerCase();
  if (name.isNotEmpty &&
      name != 'walk-in' &&
      name != 'walk in' &&
      name != 'guest') {
    return 'n:$name';
  }
  return null;
}

String _channelLabel(Map<String, dynamic> o) {
  final t = (o['order_type'] ?? '').toString().trim().toLowerCase();
  if (t.contains('room')) return 'Room Service';
  if (t.contains('take') || t.contains('parcel') || t.contains('pickup')) {
    return 'Takeaway';
  }
  if (t.contains('deliv') ||
      t.contains('zomato') ||
      t.contains('swiggy') ||
      t.contains('online') ||
      t.contains('agg')) {
    return 'Online / Delivery';
  }
  if (t.contains('qsr') || t.contains('counter') || t.contains('quick')) {
    return 'QSR Counter';
  }
  return 'Dine-In';
}

List<Map<String, dynamic>> _parseOrderItems(Map<String, dynamic> order) {
  final ki = order['kitchen_items'];
  if (ki is List && ki.isNotEmpty) {
    return ki
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  final rawItems = order['items'];
  if (rawItems is! List) return const [];
  final out = <Map<String, dynamic>>[];
  final qtyRe = RegExp(r'^(\d+(?:\.\d+)?)\s*x\s+(.+)$', caseSensitive: false);
  for (final raw in rawItems) {
    if (raw is Map) {
      out.add(Map<String, dynamic>.from(raw));
      continue;
    }
    final s = raw.toString().trim();
    if (s.isEmpty) continue;
    final m = qtyRe.firstMatch(s);
    if (m != null) {
      out.add({
        'name': m.group(2)!.trim(),
        'quantity': double.tryParse(m.group(1)!) ?? 1,
        'price': 0,
      });
    } else {
      out.add({'name': s, 'quantity': 1, 'price': 0});
    }
  }
  return out;
}

String _paymentLabel(String raw) {
  final m = raw.toLowerCase();
  if (m.contains('room')) return 'Room Charge';
  if (m.contains('upi') ||
      m.contains('gpay') ||
      m.contains('phonepe') ||
      m.contains('paytm') ||
      m.contains('online')) {
    return 'UPI';
  }
  if (m.contains('card') || m.contains('debit') || m.contains('credit')) {
    return 'Card';
  }
  if (m.contains('cash')) return 'Cash';
  return 'Other';
}

void _accumulatePayments(
  Map<String, ({double amount, int count})> map,
  Map<String, dynamic> o,
) {
  void bump(String label, double amt) {
    if (amt <= 0) return;
    final prev = map[label] ?? (amount: 0.0, count: 0);
    map[label] = (amount: prev.amount + amt, count: prev.count + 1);
  }

  final split = o['split_payments'];
  if (split is Map && split.isNotEmpty) {
    for (final entry in split.entries) {
      bump(_paymentLabel(entry.key.toString()), asAnalyticsDouble(entry.value));
    }
    return;
  }
  if (split is List && split.isNotEmpty) {
    for (final s in split) {
      if (s is! Map) continue;
      bump(
        _paymentLabel((s['method'] ?? '').toString()),
        asAnalyticsDouble(s['amount']),
      );
    }
    return;
  }
  bump(
    _paymentLabel((o['payment_method'] ?? 'cash').toString()),
    asAnalyticsDouble(o['total']),
  );
}

List<AnalyticsSlice> _toSlices(
  Map<String, ({double amount, int count})> map, {
  int? maxNamed,
}) {
  final total = map.values.fold<double>(0, (s, v) => s + v.amount);
  final entries = map.entries.toList()
    ..sort((a, b) => b.value.amount.compareTo(a.value.amount));

  List<MapEntry<String, ({double amount, int count})>> merged = entries;
  if (maxNamed != null && entries.length > maxNamed) {
    final top = entries.take(maxNamed).toList();
    final rest = entries.skip(maxNamed).toList();
    final restAmt = rest.fold<double>(0, (s, e) => s + e.value.amount);
    final restCnt = rest.fold<int>(0, (s, e) => s + e.value.count);
    if (restAmt > 0) {
      merged = [
        ...top,
        MapEntry('Other (${rest.length})', (amount: restAmt, count: restCnt)),
      ];
    } else {
      merged = top;
    }
  }

  return merged
      .map(
        (e) => AnalyticsSlice(
          label: e.key,
          amount: e.value.amount,
          count: e.value.count,
          percentage: total > 0 ? (e.value.amount / total) * 100 : 0,
        ),
      )
      .toList();
}

List<AnalyticsForecastPoint> _buildForecast(
  List<AnalyticsDailyPoint> history,
  DateTime startAfter,
  int horizonDays,
) {
  if (history.isEmpty) return const [];
  final vals = history.map((h) => h.revenue).toList();
  final mean = vals.reduce((a, b) => a + b) / vals.length;
  double slope = 0;
  if (vals.length >= 2) {
    final n = vals.length.toDouble();
    final xMean = (n - 1) / 2.0;
    double num = 0;
    double den = 0;
    for (int i = 0; i < vals.length; i++) {
      final dx = i - xMean;
      num += dx * (vals[i] - mean);
      den += dx * dx;
    }
    if (den > 0) slope = (num / den).clamp(-mean * 0.15, mean * 0.15);
  }
  final variance = vals.fold<double>(0, (s, v) => s + math.pow(v - mean, 2)) /
      vals.length;
  final stdDev = math.sqrt(variance);
  final last = vals.last;
  final base = (last * 0.35 + mean * 0.65).clamp(0.0, double.infinity);

  return List.generate(horizonDays, (i) {
    final day = DateTime(startAfter.year, startAfter.month, startAfter.day + i + 1);
    final pred = math.max(0.0, base + slope * (i + 1));
    final band = math.max(pred * 0.12, stdDev * 0.65);
    return AnalyticsForecastPoint(
      date: day,
      predicted: pred,
      low: math.max(0.0, pred - band),
      high: pred + band,
    );
  });
}

AnalyticsSnapshot computeAnalyticsSnapshot({
  required List<Map<String, dynamic>> orders,
  required List<Map<String, dynamic>> roomOrders,
  required List<Map<String, dynamic>> prevOrders,
  List<Map<String, dynamic>> prevRoomOrders = const [],
  required List<Map<String, dynamic>> roomBillings,
  required List<Map<String, dynamic>> prevRoomBillings,
  required List<Map<String, dynamic>> menuItems,
  required List<Map<String, dynamic>> qrStands,
  required List<Map<String, dynamic>> venueEvents,
  required int totalCustomersInDb,
  required AnalyticsRange range,
  DateTime? clockNow,
}) {
  final now = clockNow ?? DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final startDay = DateTime(today.year, today.month, today.day - (range.days - 1));
  final prevStart = DateTime(startDay.year, startDay.month, startDay.day - range.days);
  final nextMidnight = DateTime(today.year, today.month, today.day + 1);
  final midMs = startDay.millisecondsSinceEpoch +
      ((nextMidnight.millisecondsSinceEpoch - startDay.millisecondsSinceEpoch) ~/ 2);

  final menuById = <String, Map<String, dynamic>>{};
  final menuByName = <String, Map<String, dynamic>>{};
  for (final mi in menuItems) {
    final id = (mi['id'] ?? '').toString();
    final name = (mi['name'] ?? '').toString().trim().toLowerCase();
    if (id.isNotEmpty) menuById[id] = mi;
    if (name.isNotEmpty) menuByName[name] = mi;
  }

  final regularValid = orders.where(isChargeableCompleted).toList();
  // Retain ALL parent order IDs (incl. excluded NC orders) so linked room mirrors cannot bypass NC filtering.
  final allParentIds = orders
      .map((o) => (o['id'] ?? '').toString())
      .where((id) => id.isNotEmpty)
      .toSet();
  final validOrders = [
    ...regularValid,
    ...roomOrders
        .where((r) =>
            (r['status'] ?? '').toString().toLowerCase() == 'completed' &&
            ((r['order_id'] ?? '').toString().isEmpty ||
                !allParentIds.contains((r['order_id'] ?? '').toString())))
        .map((r) => {...r, 'order_type': 'room_service', 'payment_method': 'room_charge'}),
  ].where((o) {
    final dt = parseAnalyticsDate(o['created_at']);
    if (dt == null) return false;
    final day = DateTime(dt.year, dt.month, dt.day);
    return !day.isBefore(startDay) && !day.isAfter(today);
  }).toList();

  double restRev = 0;
  int ordersToday = 0;
  final uniqueCusts = <String>{};
  final byDayRev = <DateTime, double>{};
  final byDayOrd = <DateTime, int>{};
  final byDayCust = <DateTime, Set<String>>{};
  final payMap = <String, ({double amount, int count})>{};
  final chanMap = <String, ({double amount, int count})>{};
  final catMap = <String, ({double amount, int count})>{};
  final prodMap = <String, ({
    String category,
    int qty,
    double rev,
    int firstHalf,
    int secondHalf,
    bool inStock,
  })>{};

  for (final o in validOrders) {
    final dt = parseAnalyticsDate(o['created_at'])!;
    final day = DateTime(dt.year, dt.month, dt.day);
    final total = asAnalyticsDouble(o['total']);
    restRev += total;
    if (day == today) ordersToday++;
    byDayRev[day] = (byDayRev[day] ?? 0) + total;
    byDayOrd[day] = (byDayOrd[day] ?? 0) + 1;

    final ck = _customerKey(o);
    if (ck != null) {
      uniqueCusts.add(ck);
      (byDayCust[day] ??= <String>{}).add(ck);
    }

    _accumulatePayments(payMap, o);
    final ch = _channelLabel(o);
    final prevCh = chanMap[ch] ?? (amount: 0.0, count: 0);
    chanMap[ch] = (amount: prevCh.amount + total, count: prevCh.count + 1);

    final isSecondHalf = dt.millisecondsSinceEpoch >= midMs;
    for (final it in _parseOrderItems(o)) {
      final id = (it['id'] ?? it['menu_item_id'] ?? '').toString();
      final rawName = (it['name'] ?? it['item_name'] ?? '').toString().trim();
      final mi = (id.isNotEmpty ? menuById[id] : null) ??
          menuByName[rawName.toLowerCase()];
      final name = rawName.isNotEmpty ? rawName : (mi?['name'] ?? '').toString();
      if (name.isEmpty) continue;
      final cat = (mi?['category'] ?? 'Other').toString().trim();
      final qty = asAnalyticsDouble(it['quantity'] ?? it['qty'] ?? 1);
      final safeQty = qty <= 0 ? 1 : qty;
      final rawPrice = asAnalyticsDouble(it['price'] ?? it['unit_price']);
      final unitPrice = rawPrice > 0 ? rawPrice : asAnalyticsDouble(mi?['price']);
      final itemRev = safeQty * unitPrice;

      if (itemRev > 0) {
        final prevCat = catMap[cat] ?? (amount: 0.0, count: 0);
        catMap[cat] = (amount: prevCat.amount + itemRev, count: prevCat.count + safeQty.round());
      }
      final existing = prodMap[name] ??
          (
            category: cat.isEmpty ? 'Other' : cat,
            qty: 0,
            rev: 0.0,
            firstHalf: 0,
            secondHalf: 0,
            inStock: mi == null ? true : mi['is_available'] != false,
          );
      prodMap[name] = (
        category: existing.category,
        qty: existing.qty + safeQty.round(),
        rev: existing.rev + itemRev,
        firstHalf: existing.firstHalf + (isSecondHalf ? 0 : safeQty.round()),
        secondHalf: existing.secondHalf + (isSecondHalf ? safeQty.round() : 0),
        inStock: existing.inStock,
      );
    }
  }

  double hotelRev = 0;
  int hotelBills = 0;
  for (final b in roomBillings) {
    if ((b['payment_status'] ?? '').toString().toLowerCase() != 'paid') continue;
    final dt = parseAnalyticsDate(b['checkout_date']);
    if (dt == null) continue;
    final day = DateTime(dt.year, dt.month, dt.day);
    if (day.isBefore(startDay) || day.isAfter(today)) continue;
    // Subtract food_orders_total so room food counted in room_food_orders isn't double-counted.
    final amt = math.max(
      0.0,
      asAnalyticsDouble(b['total_amount']) - asAnalyticsDouble(b['food_orders_total']),
    );
    hotelRev += amt;
    hotelBills++;
    byDayRev[day] = (byDayRev[day] ?? 0) + amt;
  }
  if (hotelRev > 0) {
    final prevHotel = chanMap['Hotel Rooms'] ?? (amount: 0.0, count: 0);
    chanMap['Hotel Rooms'] = (
      amount: prevHotel.amount + hotelRev,
      count: prevHotel.count + hotelBills,
    );
  }

  // Previous period comparison (real DB only, matching current order population incl. room_food_orders)
  final prevRegular = prevOrders.where((o) {
    if (!isChargeableCompleted(o)) return false;
    final dt = parseAnalyticsDate(o['created_at']);
    if (dt == null) return false;
    final day = DateTime(dt.year, dt.month, dt.day);
    return !day.isBefore(prevStart) && day.isBefore(startDay);
  }).toList();
  final allPrevParentIds = prevOrders
      .map((o) => (o['id'] ?? '').toString())
      .where((id) => id.isNotEmpty)
      .toSet();
  final prevRoomValid = prevRoomOrders.where((r) {
    if ((r['status'] ?? '').toString().toLowerCase() != 'completed') return false;
    final oid = (r['order_id'] ?? '').toString();
    if (oid.isNotEmpty && allPrevParentIds.contains(oid)) return false;
    final dt = parseAnalyticsDate(r['created_at']);
    if (dt == null) return false;
    final day = DateTime(dt.year, dt.month, dt.day);
    return !day.isBefore(prevStart) && day.isBefore(startDay);
  }).toList();
  final validPrev = [...prevRegular, ...prevRoomValid];
  double prevRestRev = 0;
  final prevCusts = <String>{};
  for (final o in validPrev) {
    prevRestRev += asAnalyticsDouble(o['total']);
    final ck = _customerKey(o);
    if (ck != null) prevCusts.add(ck);
  }
  final prevHotelRev = prevRoomBillings.fold<double>(0, (s, b) {
    if ((b['payment_status'] ?? '').toString().toLowerCase() != 'paid') return s;
    final dt = parseAnalyticsDate(b['checkout_date']);
    if (dt == null) return s;
    final day = DateTime(dt.year, dt.month, dt.day);
    if (day.isBefore(prevStart) || !day.isBefore(startDay)) return s;
    return s + math.max(
      0.0,
      asAnalyticsDouble(b['total_amount']) - asAnalyticsDouble(b['food_orders_total']),
    );
  });
  final hasPrev = validPrev.isNotEmpty || prevHotelRev > 0;

  // Build dense calendar-day series across the full selected range so zero-sales days inform forecast & chart spacing.
  final hasAnyDailyData = byDayRev.isNotEmpty || byDayOrd.isNotEmpty;
  final dailyTrend = hasAnyDailyData
      ? List.generate(range.days, (i) {
          final d = DateTime(startDay.year, startDay.month, startDay.day + i);
          return AnalyticsDailyPoint(
            date: d,
            revenue: byDayRev[d] ?? 0,
            orders: byDayOrd[d] ?? 0,
            uniqueCustomers: byDayCust[d]?.length ?? 0,
          );
        })
      : const <AnalyticsDailyPoint>[];

  final topItems = prodMap.entries
      .map((e) {
        final v = e.value;
        String trend = 'stable';
        if (v.firstHalf > 0 || v.secondHalf > 0) {
          if (v.secondHalf > v.firstHalf) {
            trend = 'up';
          } else if (v.secondHalf < v.firstHalf) {
            trend = 'down';
          }
        }
        return AnalyticsTopItem(
          name: e.key,
          category: v.category,
          qty: v.qty,
          revenue: v.rev,
          inStock: v.inStock,
          trend: trend,
        );
      })
      .toList()
    ..sort((a, b) => b.revenue.compareTo(a.revenue));

  // Stands summary
  int qrTotal = 0;
  int nfcTotal = 0;
  int activeStands = 0;
  final standRows = <AnalyticsStandRow>[];
  for (int i = 0; i < qrStands.length; i++) {
    final s = qrStands[i];
    if (s['is_active'] != false) activeStands++;
    final q = asAnalyticsInt(s['qr_scan_count']);
    final n = asAnalyticsInt(s['nfc_tap_count']);
    qrTotal += q;
    nfcTotal += n;
    standRows.add(
      AnalyticsStandRow(
        id: (s['id'] ?? '$i').toString(),
        name: (s['name'] ?? 'Stand ${i + 1}').toString(),
        type: (s['entity_type'] ?? 'table').toString(),
        qrScans: q,
        nfcTaps: n,
      ),
    );
  }
  standRows.sort((a, b) => (b.qrScans + b.nfcTaps).compareTo(a.qrScans + a.nfcTaps));

  int qrEv = 0, nfcEv = 0, pageV = 0, menuV = 0, clicks = 0;
  final actionMap = <String, int>{};
  for (final ev in venueEvents) {
    final src = (ev['source'] ?? '').toString().toLowerCase();
    final et = (ev['event_type'] ?? '').toString().toLowerCase();
    if (src == 'qr') qrEv++;
    if (src == 'nfc') nfcEv++;
    if (et == 'page_view') pageV++;
    if (et == 'menu_view') menuV++;
    if (et == 'button_click') {
      clicks++;
      final t = (ev['target'] ?? 'other').toString().trim();
      if (t.isNotEmpty) actionMap[t] = (actionMap[t] ?? 0) + 1;
    }
  }
  final topActions = actionMap.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final totalRevenue = restRev + hotelRev;
  final aov = validOrders.isNotEmpty ? restRev / validOrders.length : 0.0;

  return AnalyticsSnapshot(
    totalRevenue: totalRevenue,
    restaurantRevenue: restRev,
    hotelRevenue: hotelRev,
    totalOrders: validOrders.length,
    ordersToday: ordersToday,
    uniqueCustomers: uniqueCusts.length,
    totalCustomersInDb: totalCustomersInDb,
    avgOrderValue: aov,
    prevRevenue: hasPrev ? prevRestRev + prevHotelRev : null,
    prevOrders: hasPrev ? validPrev.length : null,
    prevCustomers: hasPrev ? prevCusts.length : null,
    prevAov: hasPrev && validPrev.isNotEmpty ? prevRestRev / validPrev.length : null,
    dailyTrend: dailyTrend,
    paymentMix: _toSlices(payMap),
    channelMix: _toSlices(chanMap),
    categoryMix: _toSlices(catMap, maxNamed: 5),
    topItems: topItems.take(10).toList(),
    stands: AnalyticsStandsSummary(
      activeStands: activeStands,
      totalQrScans: qrTotal,
      totalNfcTaps: nfcTotal,
      qrEvents: qrEv,
      nfcEvents: nfcEv,
      pageViews: pageV,
      menuOpens: menuV,
      buttonClicks: clicks,
      topActions: topActions.take(6).toList(),
      rows: standRows,
    ),
    forecast7d: _buildForecast(dailyTrend, today, 7),
    forecast14d: _buildForecast(dailyTrend, today, 14),
    forecast30d: _buildForecast(dailyTrend, today, 30),
  );
}

String escapeAnalyticsCsv(dynamic raw) {
  var s = (raw ?? '').toString();
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) {
    s = "'$s";
  }
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String buildAnalyticsCsv(AnalyticsSnapshot snap, AnalyticsRange range) {
  final df = DateFormat('yyyy-MM-dd');
  final buf = StringBuffer()
    ..writeln('Section,Metric,Value')
    ..writeln('Summary,Range,${escapeAnalyticsCsv(range.label)}')
    ..writeln('Summary,Total Revenue,${snap.totalRevenue.toStringAsFixed(2)}')
    ..writeln('Summary,Total Orders,${snap.totalOrders}')
    ..writeln('Summary,Active Customers,${snap.uniqueCustomers}')
    ..writeln('Summary,CRM Customers,${snap.totalCustomersInDb}')
    ..writeln('Summary,Avg Order Value,${snap.avgOrderValue.toStringAsFixed(2)}')
    ..writeln('Stands,QR Scans,${snap.stands.totalQrScans}')
    ..writeln('Stands,NFC Taps,${snap.stands.totalNfcTaps}')
    ..writeln('Stands,Menu Opens,${snap.stands.menuOpens}');
  for (final d in snap.dailyTrend) {
    buf.writeln(
      'Daily,${df.format(d.date)},${d.revenue.toStringAsFixed(2)}',
    );
  }
  for (final item in snap.topItems) {
    buf.writeln(
      'TopItem,${escapeAnalyticsCsv(item.name)},${item.revenue.toStringAsFixed(2)}',
    );
  }
  return buf.toString();
}
