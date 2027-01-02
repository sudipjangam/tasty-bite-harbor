enum DashboardPeriod { today, yday, week }

enum DashboardRole { owner, manager, staff }

class DashboardOutletOption {
  final String id;
  final String name;
  const DashboardOutletOption({required this.id, required this.name});
}

class DashboardChannelStat {
  final String label;
  final int count;
  final int percent;
  const DashboardChannelStat({
    required this.label,
    required this.count,
    required this.percent,
  });
}

class DashboardTopItem {
  final int rank;
  final String name;
  final int count;
  const DashboardTopItem({
    required this.rank,
    required this.name,
    required this.count,
  });
}

class DashboardChartPoint {
  final double x;
  final double y;
  const DashboardChartPoint(this.x, this.y);
}

class DashboardSnapshot {
  final DashboardPeriod period;
  final double totalSales;
  final double prevSales;
  final double? salesDeltaPct; // null when previous period has no sales
  final int billCount;
  final double avgBill;
  final double openRunningTotal;
  final int occupiedTables;
  final int totalTables;
  final int activeKitchenTickets;
  final double upiTotal;
  final double cashTotal;
  final double cardTotal;
  final double otherPaidTotal;
  final int upiPct;
  final int cashPct;
  final int cardPct;
  final int otherPct;
  final double todayExpenses;
  final double cashExpenses;
  final bool expensesOk;
  final bool ordersUnavailable;
  final bool dataTruncated;
  final double netInHand;
  final double expectedGalla;
  final double udharTotal;
  final int udharCount;
  final double cancelTotal;
  final int cancelCount;
  final double ncTotal;
  final int ncCount;
  final int staffPresent;
  final int staffCurrentlyIn;
  final int staffTotal;
  final int staffLate;
  final int lowStockCount;
  final String? lowStockSample;
  final List<Map<String, dynamic>> pendingLeaves;
  final List<Map<String, dynamic>> onDutyStaff;
  final List<Map<String, dynamic>> activeTablesPreview;
  final List<DashboardChannelStat> channels;
  final List<DashboardTopItem> topItems;
  final List<Map<String, dynamic>> recentOrders;
  final List<DashboardChartPoint> velocityPoints;
  final List<String> velocityXLabels;
  final double velocityMaxY;
  final String? myStaffId;
  final String? myOpenClockId;
  final DateTime? myClockInAt;
  final String? myShiftLabel;
  final int cancelLogAlertsCount;
  final bool offlineCacheUsed;
  final bool clockStateKnown;

  const DashboardSnapshot({
    this.period = DashboardPeriod.today,
    this.totalSales = 0,
    this.prevSales = 0,
    this.salesDeltaPct,
    this.billCount = 0,
    this.avgBill = 0,
    this.openRunningTotal = 0,
    this.occupiedTables = 0,
    this.totalTables = 0,
    this.activeKitchenTickets = 0,
    this.upiTotal = 0,
    this.cashTotal = 0,
    this.cardTotal = 0,
    this.otherPaidTotal = 0,
    this.upiPct = 0,
    this.cashPct = 0,
    this.cardPct = 0,
    this.otherPct = 0,
    this.todayExpenses = 0,
    this.cashExpenses = 0,
    this.expensesOk = true,
    this.ordersUnavailable = false,
    this.dataTruncated = false,
    this.netInHand = 0,
    this.expectedGalla = 0,
    this.udharTotal = 0,
    this.udharCount = 0,
    this.cancelTotal = 0,
    this.cancelCount = 0,
    this.ncTotal = 0,
    this.ncCount = 0,
    this.staffPresent = 0,
    this.staffCurrentlyIn = 0,
    this.staffTotal = 0,
    this.staffLate = 0,
    this.lowStockCount = 0,
    this.lowStockSample,
    this.pendingLeaves = const [],
    this.onDutyStaff = const [],
    this.activeTablesPreview = const [],
    this.channels = const [],
    this.topItems = const [],
    this.recentOrders = const [],
    this.velocityPoints = const [],
    this.velocityXLabels = const [],
    this.velocityMaxY = 10000,
    this.myStaffId,
    this.myOpenClockId,
    this.myClockInAt,
    this.myShiftLabel,
    this.cancelLogAlertsCount = 0,
    this.offlineCacheUsed = false,
    this.clockStateKnown = true,
  });

  bool get isClockedIn => myOpenClockId != null && myOpenClockId!.isNotEmpty;
  int get totalAlertsCount =>
      (lowStockCount > 0 ? 1 : 0) +
      (cancelLogAlertsCount > 0 ? 1 : 0) +
      (pendingLeaves.isNotEmpty ? 1 : 0);
}

/// Pure helpers shared by DashboardService and unit tests.
class DashboardAggregators {
  static bool _isNcToken(String raw) {
    final norm = raw
        .toLowerCase()
        .trim()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ');
    return norm == 'nc' ||
        norm == 'non chargeable' ||
        norm.contains('non chargeable') ||
        norm.contains('complimentary') ||
        norm == 'comp';
  }

  /// Normalizes order_type casing so 'Dine In', 'dine_in', 'Dine-In' never split into duplicate slices.
  static String normalizeChannel(dynamic rawType, dynamic rawSource) {
    final t = (rawType ?? '').toString().trim().toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
    if (t.contains('take') || t.contains('parcel') || t.contains('pickup')) {
      return 'Takeaway';
    }
    if (t.contains('deliv') || t.contains('zomato') || t.contains('swiggy')) {
      return 'Delivery';
    }
    if (_isNcToken(t)) {
      return 'NC';
    }
    if (t.contains('dine') || t.contains('table')) {
      return 'Dine In';
    }
    final s = (rawSource ?? '').toString().trim().toLowerCase();
    if (s.contains('zomato') || s.contains('swiggy') || s.contains('delivery')) {
      return 'Delivery';
    }
    if (s.contains('quickserve') || s.contains('take')) {
      return 'Takeaway';
    }
    return 'Dine In';
  }

  /// Extracts a clean display name without exposing email handles like `mithileshbhasme8`.
  static String cleanGreetingName({String? fullName, String? email}) {
    final fn = (fullName ?? '').trim();
    if (fn.isNotEmpty && !fn.contains('@')) {
      final first = fn.split(RegExp(r'\s+')).first.trim();
      if (first.isNotEmpty && first.length <= 20) {
        return first[0].toUpperCase() + first.substring(1);
      }
    }
    final em = (email ?? '').trim();
    if (em.contains('@')) {
      final local = em.split('@').first.replaceAll(RegExp(r'[0-9._-]+$'), '').trim();
      if (local.isNotEmpty && local.length <= 16) {
        return local[0].toUpperCase() + local.substring(1);
      }
    }
    return '';
  }

  /// Table-first human order label (never shows raw UUID prefix like `#70946...`).
  static String formatOrderTitle(Map<String, dynamic> order) {
    final entity = (order['entity_name'] ??
            order['table_name'] ??
            order['table_number'] ??
            '')
        .toString()
        .trim();
    final orderNum = order['order_number']?.toString().trim() ?? '';
    final shortNum = (orderNum.isNotEmpty && orderNum != '0')
        ? '#$orderNum'
        : '';
    if (entity.isNotEmpty) {
      return shortNum.isNotEmpty ? '$entity • $shortNum' : entity;
    }
    final ch = normalizeChannel(order['order_type'], order['source']);
    return shortNum.isNotEmpty ? '$ch • $shortNum' : ch;
  }

  static double toDouble(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(',', '').trim()) ?? 0.0;
    return 0.0;
  }

  static bool isNcOrder(Map<String, dynamic> o) {
    final t = (o['order_type'] ?? '').toString();
    final p = (o['payment_method'] ?? '').toString();
    final ps = (o['payment_status'] ?? '').toString();
    final reason = (o['nc_reason'] ?? '').toString().trim();
    return _isNcToken(t) || _isNcToken(p) || _isNcToken(ps) || reason.isNotEmpty;
  }

  static bool isCancelled(Map<String, dynamic> o) {
    return (o['status'] ?? '').toString().toLowerCase().trim() == 'cancelled';
  }

  static bool isRefunded(Map<String, dynamic> o) {
    final st = (o['status'] ?? '').toString().toLowerCase().trim();
    final ps = (o['payment_status'] ?? '').toString().toLowerCase().trim();
    return st == 'refunded' || ps == 'refunded';
  }

  static bool isPayLater(Map<String, dynamic> o) {
    final ps = (o['payment_status'] ?? '').toString().toLowerCase().trim();
    if (ps == 'paid' || ps == 'completed') return false;
    final pm = (o['payment_method'] ?? '').toString().toLowerCase().trim();
    return pm == 'pay_later' || pm == 'pay later' || ps == 'pay_later' || ps == 'udhar';
  }

  static bool isSettledOrder(Map<String, dynamic> o) {
    final ps = (o['payment_status'] ?? '').toString().toLowerCase().trim();
    if (ps == 'paid' || ps == 'completed') return true;
    if (ps == 'unpaid' ||
        ps == 'pending' ||
        ps == 'refunded' ||
        ps == 'failed' ||
        ps == 'pay_later' ||
        ps == 'udhar') {
      return false;
    }
    // Legacy rows missing payment_status
    final st = (o['status'] ?? '').toString().toLowerCase().trim();
    return st == 'completed' || st == 'paid';
  }

  static bool isInRange(
    Map<String, dynamic> o,
    DateTime? startLocal,
    DateTime? endLocal,
  ) {
    if (startLocal == null && endLocal == null) return true;
    final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
    if (dt == null) return false;
    if (startLocal != null && dt.isBefore(startLocal)) return false;
    if (endLocal != null && !dt.isBefore(endLocal)) return false;
    return true;
  }

  /// Computes expected payment totals + Galla cash after cash expenses.
  static DashboardSnapshot buildSnapshot({
    required DashboardPeriod period,
    required List<Map<String, dynamic>> periodOrders,
    required List<Map<String, dynamic>> prevPeriodOrders,
    required List<Map<String, dynamic>> tables,
    required List<Map<String, dynamic>> openTickets,
    required List<Map<String, dynamic>> expenses,
    required List<Map<String, dynamic>> cancelLogs,
    required List<Map<String, dynamic>> inventoryItems,
    required List<Map<String, dynamic>> staffList,
    required List<Map<String, dynamic>> timeClocks,
    required List<Map<String, dynamic>> pendingLeaves,
    required DateTime nowLocal,
    DateTime? rangeStartLocal,
    DateTime? rangeEndLocal,
    bool expensesOk = true,
    bool ordersUnavailable = false,
    bool dataTruncated = false,
    String? myStaffId,
    String? myOpenClockId,
    DateTime? myClockInAt,
    String? myShiftLabel,
    bool offlineCacheUsed = false,
    bool clockStateKnown = true,
    double? prevSalesOverride,
  }) {
    final scopedOrders = (rangeStartLocal != null || rangeEndLocal != null)
        ? periodOrders
            .where((o) => isInRange(o, rangeStartLocal, rangeEndLocal))
            .toList()
        : periodOrders;
    double totalSales = 0;
    double upi = 0;
    double cash = 0;
    double card = 0;
    double other = 0;
    double udhar = 0;
    int udharCount = 0;
    double ncTotal = 0;
    int ncCount = 0;
    double cancelOrdersTotal = 0;
    int cancelOrdersCount = 0;
    double openRunning = 0;
    int billCount = 0;
    int paidBillCount = 0;

    final channelCounts = <String, int>{};
    final itemCounts = <String, int>{};

    for (final o in scopedOrders) {
      final total = toDouble(o['total'] ?? o['total_amount']);
      if (isCancelled(o)) {
        cancelOrdersTotal += total;
        cancelOrdersCount++;
        continue;
      }
      if (isRefunded(o)) {
        continue;
      }
      if (isNcOrder(o)) {
        ncTotal += total;
        ncCount++;
        continue;
      }

      final ch = normalizeChannel(o['order_type'], o['source']);
      if (ch != 'NC') {
        channelCounts[ch] = (channelCounts[ch] ?? 0) + 1;
      }

      // Accumulate best sellers from kitchen_items (structured) or items
      final rawItems = o['kitchen_items'] ?? o['items'];
      if (rawItems is List) {
        for (final it in rawItems) {
          if (it is Map) {
            final name = (it['name'] ?? it['item_name'] ?? '').toString().trim();
            final qtyRaw = it['quantity'] ?? it['qty'] ?? 1;
            final qty = (qtyRaw is num) ? qtyRaw.round() : (int.tryParse(qtyRaw.toString()) ?? 1);
            if (name.isNotEmpty && qty > 0) {
              itemCounts[name] = (itemCounts[name] ?? 0) + qty;
            }
          } else if (it is String && it.trim().isNotEmpty) {
            final cleaned = it.trim().replaceFirst(RegExp(r'^\d+\s*[xX]\s*'), '');
            if (cleaned.isNotEmpty) {
              itemCounts[cleaned] = (itemCounts[cleaned] ?? 0) + 1;
            }
          }
        }
      }

      if (isPayLater(o)) {
        udhar += total;
        udharCount++;
        billCount++;
        continue;
      }

      if (isSettledOrder(o)) {
        totalSales += total;
        billCount++;
        paidBillCount++;
        final split = o['split_payments'];
        if (split is List && split.isNotEmpty) {
          for (final s in split) {
            if (s is Map) {
              final m = (s['method'] ?? s['payment_method'] ?? '').toString().toLowerCase();
              final amt = toDouble(s['amount']);
              if (m.contains('upi') || m.contains('qr') || m.contains('online')) {
                upi += amt;
              } else if (m.contains('cash')) {
                cash += amt;
              } else if (m.contains('card')) {
                card += amt;
              } else {
                other += amt;
              }
            }
          }
        } else {
          final pm = (o['payment_method'] ?? '').toString().toLowerCase();
          if (pm.contains('upi') || pm.contains('qr') || pm.contains('online')) {
            upi += total;
          } else if (pm.contains('cash')) {
            cash += total;
          } else if (pm.contains('card')) {
            card += total;
          } else {
            other += total;
          }
        }
      } else {
        openRunning += total;
      }
    }

    double prevSales = prevSalesOverride ?? 0;
    if (prevSalesOverride == null) {
      for (final o in prevPeriodOrders) {
        if (isCancelled(o) || isNcOrder(o) || isPayLater(o)) continue;
        if (isSettledOrder(o)) {
          prevSales += toDouble(o['total'] ?? o['total_amount']);
        }
      }
    }
    final double? deltaPct =
        prevSales > 0 ? ((totalSales - prevSales) / prevSales) * 100.0 : null;

    final paidTotal = upi + cash + card + other;
    final upiPct = paidTotal > 0 ? ((upi / paidTotal) * 100).round() : 0;
    final cashPct = paidTotal > 0 ? ((cash / paidTotal) * 100).round() : 0;
    final cardPct = paidTotal > 0 ? ((card / paidTotal) * 100).round() : 0;
    final otherPct = paidTotal > 0 ? ((other / paidTotal) * 100).round() : 0;

    // Expenses (total + cash-drawer expenses)
    double totalExp = 0;
    double cashExp = 0;
    for (final e in expenses) {
      final amt = toDouble(e['amount']);
      totalExp += amt;
      final pm = (e['payment_method'] ?? 'cash').toString().toLowerCase();
      if (pm.contains('cash') || pm.isEmpty) {
        cashExp += amt;
      }
    }

    // Cancels (prefer larger of order cancels vs audit log count for leak visibility)
    double cancelLogAmount = 0;
    int cancelLogApproved = 0;
    for (final l in cancelLogs) {
      final st = (l['attempt_status'] ?? '').toString().toLowerCase();
      if (st == 'approved' || st == 'completed') {
        cancelLogAmount += toDouble(l['bill_amount']);
        cancelLogApproved++;
      }
    }
    final useLogCancel = cancelLogApproved > cancelOrdersCount;
    final effectiveCancelTotal = useLogCancel ? cancelLogAmount : cancelOrdersTotal;
    final effectiveCancelCount = useLogCancel ? cancelLogApproved : cancelOrdersCount;

    // Low stock items
    int lowStockCount = 0;
    String? lowStockSample;
    for (final inv in inventoryItems) {
      final qty = toDouble(inv['quantity']);
      final reorder = toDouble(inv['reorder_level']);
      if (reorder > 0 && qty <= reorder) {
        lowStockCount++;
        lowStockSample ??= '${inv['name'] ?? 'Item'} (${_fmtQty(qty)} ${inv['unit'] ?? ''})'.trim();
      }
    }

    // Tables & active preview
    final occupiedTables = tables.where((t) {
      final st = (t['status'] ?? '').toString().toLowerCase();
      return st == 'occupied' || st == 'billed';
    }).length;

    // Staff attendance snapshot
    final staffById = <String, Map<String, dynamic>>{
      for (final s in staffList)
        if (s['id'] != null) s['id'].toString(): s,
    };
    final activeStaffTotal = staffList.where((s) {
      final st = (s['status'] ?? 'active').toString().toLowerCase();
      return st != 'inactive' && st != 'terminated';
    }).length;
    final seenPresentIds = <String>{};
    final openClockIds = <String>{};
    int lateCount = 0;
    final onDuty = <Map<String, dynamic>>[];
    for (final tc in timeClocks) {
      final sid = tc['staff_id']?.toString() ?? '';
      if (sid.isEmpty) continue;
      final isOpen = tc['clock_out'] == null || tc['clock_out'].toString().isEmpty;
      final inStatus = (tc['clock_in_status'] ?? '').toString().toLowerCase();
      if (seenPresentIds.add(sid)) {
        if (inStatus == 'late') lateCount++;
      }
      if (isOpen) {
        final added = openClockIds.add(sid);
        if (added && onDuty.length < 6) {
          final member = staffById[sid];
          final full = [member?['first_name'], member?['last_name']]
              .where((e) => e != null && e.toString().trim().isNotEmpty)
              .join(' ');
          onDuty.add({
            'staff_id': sid,
            'name': full.isNotEmpty ? full : 'Staff',
            'role': member?['position']?.toString() ?? 'Team',
            'clock_in': tc['clock_in']?.toString(),
            'is_late': inStatus == 'late',
          });
        }
      }
    }

    // Normalized channels sorted desc
    final totalChan = channelCounts.values.fold<int>(0, (a, b) => a + b);
    final channels = channelCounts.entries
        .map(
          (e) => DashboardChannelStat(
            label: e.key,
            count: e.value,
            percent: totalChan > 0 ? ((e.value / totalChan) * 100).round() : 0,
          ),
        )
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    // Top 4 best sellers
    final sortedItems = itemCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topItems = [
      for (var i = 0; i < sortedItems.length && i < 4; i++)
        DashboardTopItem(
          rank: i + 1,
          name: sortedItems[i].key,
          count: sortedItems[i].value,
        ),
    ];

    // Auto-scaled velocity curve
    final vel = _buildVelocitySeries(
      period: period,
      orders: scopedOrders,
      nowLocal: nowLocal,
    );

    return DashboardSnapshot(
      period: period,
      totalSales: totalSales,
      prevSales: prevSales,
      salesDeltaPct: deltaPct,
      billCount: billCount,
      avgBill: paidBillCount > 0 ? totalSales / paidBillCount : 0,
      openRunningTotal: openRunning,
      occupiedTables: occupiedTables,
      totalTables: tables.length,
      activeKitchenTickets: openTickets.length,
      upiTotal: upi,
      cashTotal: cash,
      cardTotal: card,
      otherPaidTotal: other,
      upiPct: upiPct,
      cashPct: cashPct,
      cardPct: cardPct,
      otherPct: otherPct,
      todayExpenses: totalExp,
      cashExpenses: cashExp,
      expensesOk: expensesOk,
      ordersUnavailable: ordersUnavailable,
      dataTruncated: dataTruncated,
      netInHand: totalSales - totalExp,
      expectedGalla: cash - cashExp,
      udharTotal: udhar,
      udharCount: udharCount,
      cancelTotal: effectiveCancelTotal,
      cancelCount: effectiveCancelCount,
      ncTotal: ncTotal,
      ncCount: ncCount,
      staffPresent: seenPresentIds.length,
      staffCurrentlyIn: openClockIds.length,
      staffTotal: activeStaffTotal,
      staffLate: lateCount,
      lowStockCount: lowStockCount,
      lowStockSample: lowStockSample,
      pendingLeaves: pendingLeaves,
      onDutyStaff: onDuty,
      activeTablesPreview: tables.take(6).toList(),
      channels: channels,
      topItems: topItems,
      // Keep full scoped list so owner Open/Paid filters never miss older open bills.
      recentOrders: scopedOrders,
      velocityPoints: vel.points,
      velocityXLabels: vel.labels,
      velocityMaxY: vel.maxY,
      myStaffId: myStaffId,
      myOpenClockId: myOpenClockId,
      myClockInAt: myClockInAt,
      myShiftLabel: myShiftLabel,
      cancelLogAlertsCount: cancelLogs.length,
      offlineCacheUsed: offlineCacheUsed,
      clockStateKnown: clockStateKnown,
    );
  }

  static ({
    List<DashboardChartPoint> points,
    List<String> labels,
    double maxY,
  }) _buildVelocitySeries({
    required DashboardPeriod period,
    required List<Map<String, dynamic>> orders,
    required DateTime nowLocal,
  }) {
    final valid = orders.where((o) => !isCancelled(o) && !isNcOrder(o) && !isPayLater(o) && isSettledOrder(o));
    final points = <DashboardChartPoint>[];
    final labels = <String>[];

    if (period == DashboardPeriod.week) {
      final startDay = DateTime(nowLocal.year, nowLocal.month, nowLocal.day - 6);
      final buckets = List<double>.filled(7, 0);
      for (final o in valid) {
        final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
        if (dt == null) continue;
        final diff = DateTime(dt.year, dt.month, dt.day).difference(startDay).inDays;
        if (diff >= 0 && diff < 7) {
          buckets[diff] += toDouble(o['total'] ?? o['total_amount']);
        }
      }
      double running = 0;
      for (var i = 0; i < 7; i++) {
        running += buckets[i];
        points.add(DashboardChartPoint(i.toDouble(), running));
      }
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      for (final idx in [0, 2, 4, 6]) {
        final d = startDay.add(Duration(days: idx));
        labels.add('${d.day} ${months[d.month - 1]}');
      }
      final maxY = _niceMaxY(running);
      return (points: points, labels: labels, maxY: maxY);
    }

    // Today / Yesterday cumulative hourly curve (9 AM -> 11 PM)
    final maxHour = period == DashboardPeriod.today ? nowLocal.hour.clamp(9, 23) : 23;
    final hourly = List<double>.filled(15, 0); // 9..23
    for (final o in valid) {
      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
      if (dt == null) continue;
      final h = dt.hour.clamp(9, 23);
      hourly[h - 9] += toDouble(o['total'] ?? o['total_amount']);
    }
    double running = 0;
    for (var h = 9; h <= maxHour; h++) {
      running += hourly[h - 9];
      points.add(DashboardChartPoint(h.toDouble(), running));
    }
    if (points.isEmpty) {
      points.add(const DashboardChartPoint(9, 0));
    }
    return (
      points: points,
      labels: const ['9 AM', '2 PM', '7 PM', '11 PM'],
      maxY: _niceMaxY(running),
    );
  }

  static double _niceMaxY(double value) {
    if (value <= 0) return 5000;
    final padded = value * 1.22;
    if (padded <= 1000) return 1000;
    if (padded <= 5000) return ((padded / 1000).ceil() * 1000).toDouble();
    if (padded <= 50000) return ((padded / 5000).ceil() * 5000).toDouble();
    return ((padded / 10000).ceil() * 10000).toDouble();
  }

  static String _fmtQty(double q) {
    if (q == q.roundToDouble()) return q.toInt().toString();
    return q.toStringAsFixed(1);
  }

  /// Resolves active role view matching Web `RoleBasedDashboard.tsx` (`dashboard.view` gate).
  static DashboardRole resolveRole({
    required bool isOwnerOrAdmin,
    required bool isManager,
    required bool hasDashboardView,
  }) {
    if (isOwnerOrAdmin) return DashboardRole.owner;
    if (isManager || hasDashboardView) return DashboardRole.manager;
    return DashboardRole.staff;
  }
}
