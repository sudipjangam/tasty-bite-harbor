import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/theme/app_theme.dart';

class DailySummaryStats {
  final int totalOrders;
  final int ncOrders;
  final double ncAmount;
  final double grossSales;
  final double discountTotal;
  final double netRevenue;
  final double averageOrderValue;
  final double cashTotal;
  final double upiTotal;
  final double cardTotal;
  final double otherTotal;
  final String peakHourLabel;
  final List<Map<String, dynamic>> topItems;
  final Map<String, int> orderTypeCounts;

  const DailySummaryStats({
    required this.totalOrders,
    required this.ncOrders,
    required this.ncAmount,
    required this.grossSales,
    required this.discountTotal,
    required this.netRevenue,
    required this.averageOrderValue,
    required this.cashTotal,
    required this.upiTotal,
    required this.cardTotal,
    required this.otherTotal,
    required this.peakHourLabel,
    required this.topItems,
    required this.orderTypeCounts,
  });
}

DailySummaryStats computeDailySummaryStats(
  List<Map<String, dynamic>> orders, {
  List<Map<String, dynamic>> transactions = const [],
}) {
  final txByOrderId = <String, Map<String, dynamic>>{};
  for (final tx in transactions) {
    final oid = tx['order_id']?.toString() ?? '';
    if (oid.isNotEmpty) {
      txByOrderId[oid] = tx;
    }
  }

  int totalOrders = 0;
  int ncOrders = 0;
  double ncAmount = 0;
  double grossSales = 0;
  double discountTotal = 0;
  double cashTotal = 0;
  double upiTotal = 0;
  double cardTotal = 0;
  double otherTotal = 0;

  final itemMap = <String, Map<String, dynamic>>{};
  final hourCounts = <int, int>{};
  final orderTypeCounts = <String, int>{
    'counter': 0,
    'takeaway': 0,
    'delivery': 0,
    'dine_in': 0,
    'nc': 0,
  };

  for (final order in orders) {
    final status = (order['status']?.toString() ?? '').toLowerCase();
    if (status == 'cancelled' || status == 'deleted' || status == 'held') {
      continue;
    }

    totalOrders++;
    final orderId = order['id']?.toString() ?? '';
    final orderType = (order['order_type']?.toString() ?? 'counter').toLowerCase();
    final paymentStatus = (order['payment_status']?.toString() ?? '').toLowerCase();
    final ncReason = order['nc_reason']?.toString() ?? '';
    final isNc = orderType == 'non-chargeable' ||
        orderType == 'nc' ||
        paymentStatus == 'nc' ||
        ncReason.trim().isNotEmpty;

    final total = (order['total'] as num?)?.toDouble() ?? 0.0;
    final discount = (order['discount_amount'] as num?)?.toDouble() ?? 0.0;
    discountTotal += discount;

    if (isNc) {
      ncOrders++;
      ncAmount += total;
      orderTypeCounts['nc'] = (orderTypeCounts['nc'] ?? 0) + 1;
    } else {
      grossSales += total + discount;
      if (orderType.contains('takeaway')) {
        orderTypeCounts['takeaway'] = (orderTypeCounts['takeaway'] ?? 0) + 1;
      } else if (orderType.contains('delivery')) {
        orderTypeCounts['delivery'] = (orderTypeCounts['delivery'] ?? 0) + 1;
      } else if (orderType.contains('dine')) {
        orderTypeCounts['dine_in'] = (orderTypeCounts['dine_in'] ?? 0) + 1;
      } else {
        orderTypeCounts['counter'] = (orderTypeCounts['counter'] ?? 0) + 1;
      }

      final tx = txByOrderId[orderId];
      final rawMethod = (tx?['payment_method'] ?? order['payment_method'] ?? 'cash')
          .toString()
          .toLowerCase();
      final split = tx?['split_payments'] ?? order['split_payments'];
      if (rawMethod == 'split' && split is Map) {
        final sc = (split['cash'] as num?)?.toDouble() ?? 0.0;
        final su = (split['upi'] as num?)?.toDouble() ?? 0.0;
        final sd = (split['card'] as num?)?.toDouble() ?? 0.0;
        cashTotal += sc;
        upiTotal += su;
        cardTotal += sd;
        final rem = total - (sc + su + sd);
        if (rem > 0.01) otherTotal += rem;
      } else if (rawMethod.contains('upi') || rawMethod.contains('qr')) {
        upiTotal += total;
      } else if (rawMethod.contains('card')) {
        cardTotal += total;
      } else if (rawMethod.contains('cash')) {
        cashTotal += total;
      } else {
        otherTotal += total;
      }
    }

    final createdAt = DateTime.tryParse(order['created_at']?.toString() ?? '');
    if (createdAt != null) {
      final localHr = createdAt.toLocal().hour;
      hourCounts[localHr] = (hourCounts[localHr] ?? 0) + 1;
    }

    final parsedItems = OrderPayloadHelper.parseOrderItems(order);
    for (final item in parsedItems) {
      final name = (item['name']?.toString() ?? 'Item').trim();
      final qty = (item['quantity'] as num?)?.toInt() ?? 1;
      final price = (item['price'] as num?)?.toDouble() ?? 0.0;
      final prev = itemMap[name];
      if (prev == null) {
        itemMap[name] = {
          'name': name,
          'quantity': qty,
          'revenue': isNc ? 0.0 : price * qty,
        };
      } else {
        prev['quantity'] = (prev['quantity'] as int) + qty;
        prev['revenue'] =
            (prev['revenue'] as double) + (isNc ? 0.0 : price * qty);
      }
    }
  }

  final netRevenue = cashTotal + upiTotal + cardTotal + otherTotal;
  final paidOrders = (totalOrders - ncOrders).clamp(0, totalOrders);
  final avgOrder = paidOrders > 0 ? netRevenue / paidOrders : 0.0;

  String peakHourLabel = '--';
  if (hourCounts.isNotEmpty) {
    final peakEntry = hourCounts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final hr = peakEntry.key;
    final startFmt = DateFormat('ha').format(DateTime(2025, 1, 1, hr));
    final endFmt = DateFormat('ha').format(DateTime(2025, 1, 1, (hr + 1) % 24));
    peakHourLabel = '$startFmt–$endFmt';
  }

  final topItems = itemMap.values.toList()
    ..sort((a, b) {
      final qCmp = (b['quantity'] as int).compareTo(a['quantity'] as int);
      if (qCmp != 0) return qCmp;
      return (b['revenue'] as double).compareTo(a['revenue'] as double);
    });

  return DailySummaryStats(
    totalOrders: totalOrders,
    ncOrders: ncOrders,
    ncAmount: ncAmount,
    grossSales: grossSales,
    discountTotal: discountTotal,
    netRevenue: netRevenue,
    averageOrderValue: avgOrder,
    cashTotal: cashTotal,
    upiTotal: upiTotal,
    cardTotal: cardTotal,
    otherTotal: otherTotal,
    peakHourLabel: peakHourLabel,
    topItems: topItems.take(10).toList(),
    orderTypeCounts: orderTypeCounts,
  );
}

class DailySummarySheet extends StatefulWidget {
  final DateTime initialDate;

  const DailySummarySheet({super.key, required this.initialDate});

  static Future<void> show(BuildContext context, {DateTime? initialDate}) {
    final date = initialDate ?? DateTime.now();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.9,
        child: DailySummarySheet(initialDate: date),
      ),
    );
  }

  @override
  State<DailySummarySheet> createState() => _DailySummarySheetState();
}

class _DailySummarySheetState extends State<DailySummarySheet> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  late DateTime _selectedDate;
  bool _loading = true;
  bool _printing = false;
  bool _offlineSnapshot = false;
  DailySummaryStats _stats = const DailySummaryStats(
    totalOrders: 0,
    ncOrders: 0,
    ncAmount: 0,
    grossSales: 0,
    discountTotal: 0,
    netRevenue: 0,
    averageOrderValue: 0,
    cashTotal: 0,
    upiTotal: 0,
    cardTotal: 0,
    otherTotal: 0,
    peakHourLabel: '--',
    topItems: [],
    orderTypeCounts: {},
  );

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    setState(() => _loading = true);
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    final dayStart = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final startIso = dayStart.toUtc().toIso8601String();
    final endIso = dayEnd.toUtc().toIso8601String();

    List<Map<String, dynamic>> orders = [];
    List<Map<String, dynamic>> txns = [];
    var usedOffline = false;

    if (ConnectivityService().isOnline.value) {
      try {
        Object? ordersErr;
        final results = await Future.wait<dynamic>([
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('orders')
                .select()
                .eq('restaurant_id', rid)
                .gte('created_at', startIso)
                .lt('created_at', endIso)
                .order('created_at', ascending: false),
          )
              .then<List<dynamic>>((r) => r)
              .catchError((Object e) {
            ordersErr = e;
            return <dynamic>[];
          }),
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('pos_transactions')
                .select()
                .eq('restaurant_id', rid)
                .gte('created_at', startIso)
                .lt('created_at', endIso),
          )
              .then<List<dynamic>>((r) => r)
              .catchError((Object e) {
            debugPrint('[DailySummary] pos_transactions note: $e');
            usedOffline = true;
            return <dynamic>[];
          }),
        ]);
        orders = List<Map<String, dynamic>>.from(results[0] as List);
        txns = List<Map<String, dynamic>>.from(results[1] as List);
        if (ordersErr != null) {
          throw ordersErr!;
        }

        unawaited(OfflineSyncManager().saveSnapshot('orders', rid, orders));
        if (txns.isNotEmpty || !usedOffline) {
          unawaited(
            OfflineSyncManager().saveSnapshot('pos_transactions', rid, txns),
          );
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[DailySummary] Fetch error: $e');
        ConnectivityService().reportNetworkFailure();
        usedOffline = true;
      }
    } else {
      usedOffline = true;
    }

    if (orders.isEmpty) {
      final cached = await OfflineSyncManager().loadSnapshot('orders', rid);
      orders = cached.where((o) {
        final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
        if (dt == null) return false;
        return !dt.isBefore(dayStart) && dt.isBefore(dayEnd);
      }).toList();
    }

    if (txns.isEmpty) {
      final cachedTx = await OfflineSyncManager().loadSnapshot('pos_transactions', rid);
      txns = cachedTx.where((t) {
        final dt = DateTime.tryParse(t['created_at']?.toString() ?? '')?.toLocal();
        if (dt == null) return false;
        return !dt.isBefore(dayStart) && dt.isBefore(dayEnd);
      }).toList();
    }

    final mergedOrders = await OfflineSyncManager().mergeWithMirrors('orders', rid, orders);
    final dayOrders = mergedOrders.where((o) {
      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
      if (dt == null) return false;
      return !dt.isBefore(dayStart) && dt.isBefore(dayEnd);
    }).toList();

    final mergedTx =
        await OfflineSyncManager().mergeWithMirrors('pos_transactions', rid, txns);

    if (!mounted) return;
    setState(() {
      _offlineSnapshot = usedOffline;
      _stats = computeDailySummaryStats(dayOrders, transactions: mergedTx);
      _loading = false;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2023),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
      _loadSummary();
    }
  }

  Future<void> _printZReport() async {
    setState(() => _printing = true);
    final access = AccessController();
    final printer = ThermalPrinterService();
    final bytes = printer.buildDailySummaryReceiptBytes(
      restaurantName: access.restaurantName ?? 'Swadeshi POS',
      restaurantAddress: access.restaurantAddress,
      title: 'DAILY SUMMARY (Z-REPORT)',
      periodLabel: DateFormat('dd MMM yyyy').format(_selectedDate),
      totalOrders: _stats.totalOrders,
      ncOrders: _stats.ncOrders,
      grossSales: _stats.grossSales,
      discountTotal: _stats.discountTotal,
      netRevenue: _stats.netRevenue,
      cashTotal: _stats.cashTotal,
      upiTotal: _stats.upiTotal,
      cardTotal: _stats.cardTotal,
      otherTotal: _stats.otherTotal,
      topItems: _stats.topItems,
    );
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Sending Daily Z-Report to printer...'),
          duration: Duration(seconds: 2),
        ),
      );
    printer.printBufferBackground(
      bytes: bytes,
      onDone: (ok) {
        if (!mounted) return;
        setState(() => _printing = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                ok
                    ? 'Daily Z-Report printed'
                    : 'Connect printer in Settings to print Z-Report',
              ),
              backgroundColor: ok ? AppColors.success : AppColors.warning,
            ),
          );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('EEE, dd MMM yyyy').format(_selectedDate);
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());

    return Container(
      decoration: BoxDecoration(
        color: context.bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: BoxDecoration(
                color: context.borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: AppGradients.emeraldTeal,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(LucideIcons.barChart2, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Daily Summary (Z-Report)',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      Text(
                        isToday ? 'Today • $dateStr' : dateStr,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Pick date',
                  onPressed: _pickDate,
                  icon: Icon(LucideIcons.calendar, color: context.textColor, size: 20),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: _loadSummary,
                  icon: Icon(LucideIcons.refreshCw, color: context.textColor, size: 19),
                ),
              ],
            ),
          ),
          if (_offlineSnapshot)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Showing offline cached & local queued orders.',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.warning,
                ),
              ),
            ),
          Divider(height: 1, color: context.borderColor),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: MediaQuery.sizeOf(context).width >= 600 ? 4 : 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 1.55,
                        children: [
                          _KpiTile(
                            label: 'Net Revenue',
                            value: _currency.format(_stats.netRevenue),
                            icon: LucideIcons.indianRupee,
                            color: AppColors.success,
                          ),
                          _KpiTile(
                            label: 'Orders',
                            value: '${_stats.totalOrders}',
                            icon: LucideIcons.shoppingBag,
                            color: AppColors.primary,
                          ),
                          _KpiTile(
                            label: 'Avg Order Value',
                            value: _currency.format(_stats.averageOrderValue),
                            icon: LucideIcons.trendingUp,
                            color: AppColors.info,
                          ),
                          _KpiTile(
                            label: 'Peak Hour / NC',
                            value: _stats.peakHourLabel,
                            subtext: _stats.ncOrders > 0 ? '${_stats.ncOrders} NC' : null,
                            icon: LucideIcons.clock,
                            color: AppColors.accent,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Payment Collection',
                        child: Column(
                          children: [
                            _PaymentBarRow(
                              label: 'Cash',
                              amount: _stats.cashTotal,
                              total: _stats.netRevenue,
                              color: AppColors.success,
                              currency: _currency,
                            ),
                            const SizedBox(height: 10),
                            _PaymentBarRow(
                              label: 'UPI / QR',
                              amount: _stats.upiTotal,
                              total: _stats.netRevenue,
                              color: AppColors.primary,
                              currency: _currency,
                            ),
                            const SizedBox(height: 10),
                            _PaymentBarRow(
                              label: 'Card',
                              amount: _stats.cardTotal,
                              total: _stats.netRevenue,
                              color: AppColors.info,
                              currency: _currency,
                            ),
                            if (_stats.otherTotal > 0) ...[
                              const SizedBox(height: 10),
                              _PaymentBarRow(
                                label: 'Other / Split',
                                amount: _stats.otherTotal,
                                total: _stats.netRevenue,
                                color: AppColors.warning,
                                currency: _currency,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _SectionCard(
                        title: 'Top Selling Items',
                        child: _stats.topItems.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                child: Text(
                                  'No item sales recorded for this day.',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              )
                            : Column(
                                children: _stats.topItems.map((item) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.primary.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '${item['quantity']}x',
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            item['name']?.toString() ?? 'Item',
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: context.textColor,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          _currency.format(item['revenue'] ?? 0),
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: context.textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                      ),
                    ],
                  ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: context.cardColor,
                border: Border(top: BorderSide(color: context.borderColor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: _printing ? null : _printZReport,
                      icon: _printing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(LucideIcons.printer, size: 18),
                      label: Text(_printing ? 'Printing...' : 'Print Z-Report'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final String? subtext;
  final IconData icon;
  final Color color;

  const _KpiTile({
    required this.label,
    required this.value,
    this.subtext,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              if (subtext != null)
                Text(
                  subtext!,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _PaymentBarRow extends StatelessWidget {
  final String label;
  final double amount;
  final double total;
  final Color color;
  final NumberFormat currency;

  const _PaymentBarRow({
    required this.label,
    required this.amount,
    required this.total,
    required this.color,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final pct = total > 0 ? (amount / total).clamp(0.0, 1.0) : 0.0;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
            ),
            Text(
              '${currency.format(amount)} (${(pct * 100).toStringAsFixed(0)}%)',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 7,
            backgroundColor: context.surfaceMutedColor,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
