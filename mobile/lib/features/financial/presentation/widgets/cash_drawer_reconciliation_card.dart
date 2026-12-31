import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/offline/offline_sync_manager.dart';
import '../../../../core/theme/app_theme.dart';

class CashDrawerMath {
  final double posCashSales;
  final double cashExpenses;
  final double expectedCash;
  final double variance;
  final bool isMatched;
  final bool isExcess;
  final bool isShort;

  const CashDrawerMath({
    required this.posCashSales,
    required this.cashExpenses,
    required this.expectedCash,
    required this.variance,
    required this.isMatched,
    required this.isExcess,
    required this.isShort,
  });
}

CashDrawerMath computeCashDrawerReconciliation({
  required double openingCash,
  required double posCashSales,
  required double cashExpenses,
  required double? actualCash,
}) {
  final safeOpening = openingCash < 0 ? 0.0 : openingCash;
  final expected =
      ((safeOpening + posCashSales - cashExpenses) * 100).roundToDouble() / 100;
  final safeActual = actualCash == null ? null : (actualCash < 0 ? 0.0 : actualCash);
  final variance = safeActual == null
      ? 0.0
      : ((safeActual - expected) * 100).roundToDouble() / 100;

  return CashDrawerMath(
    posCashSales: (posCashSales * 100).roundToDouble() / 100,
    cashExpenses: (cashExpenses * 100).roundToDouble() / 100,
    expectedCash: expected,
    variance: variance,
    isMatched: safeActual != null && variance.abs() < 1.0,
    isExcess: safeActual != null && variance >= 1.0,
    isShort: safeActual != null && variance <= -1.0,
  );
}

double sumCashFromOrdersAndExpenses({
  required List<Map<String, dynamic>> orders,
  DateTime? day,
}) {
  final target = day ?? DateTime.now();
  double total = 0.0;

  void addSplitOrMethod(
      dynamic splitPayments, dynamic paymentMethod, dynamic amount) {
    if (splitPayments is List && splitPayments.isNotEmpty) {
      for (final p in splitPayments) {
        if (p is Map &&
            (p['method'] ?? '').toString().toLowerCase().contains('cash')) {
          total += (p['amount'] as num?)?.toDouble() ??
              double.tryParse(p['amount']?.toString() ?? '0') ??
              0.0;
        }
      }
    } else if ((paymentMethod ?? '').toString().toLowerCase().contains('cash')) {
      total += (amount as num?)?.toDouble() ??
          double.tryParse(amount?.toString() ?? '0') ??
          0.0;
    }
  }

  for (final o in orders) {
    final status = (o['status'] ?? '').toString().toLowerCase();
    if (status != 'completed') continue;
    final type = (o['order_type'] ?? '').toString().toLowerCase();
    final pStatus = (o['payment_status'] ?? '').toString().toLowerCase();
    if (type == 'nc' || type == 'non-chargeable' || pStatus == 'nc') continue;

    final created = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
    if (created != null &&
        (created.year != target.year ||
            created.month != target.month ||
            created.day != target.day)) {
      continue;
    }
    addSplitOrMethod(o['split_payments'], o['payment_method'], o['total']);
  }

  return (total * 100).roundToDouble() / 100;
}

double sumTodayCashExpenses(
  List<Map<String, dynamic>> expenses, {
  DateTime? day,
}) {
  final target = day ?? DateTime.now();
  final dateStr = DateFormat('yyyy-MM-dd').format(target);
  double total = 0.0;
  for (final e in expenses) {
    final pm = (e['payment_method'] ?? '').toString().toLowerCase();
    if (pm != 'cash') continue;
    final expDate = (e['expense_date'] ?? '').toString();
    if (expDate.isNotEmpty) {
      if (!expDate.startsWith(dateStr)) continue;
    } else {
      final created =
          DateTime.tryParse(e['created_at']?.toString() ?? '')?.toLocal();
      if (created != null &&
          (created.year != target.year ||
              created.month != target.month ||
              created.day != target.day)) {
        continue;
      }
    }
    total += (e['amount'] as num?)?.toDouble() ??
        double.tryParse(e['amount']?.toString() ?? '0') ??
        0.0;
  }
  return (total * 100).roundToDouble() / 100;
}

class CashDrawerReconciliationCard extends StatefulWidget {
  final List<Map<String, dynamic>> orders;
  final List<Map<String, dynamic>> expenses;

  const CashDrawerReconciliationCard({
    super.key,
    required this.orders,
    required this.expenses,
  });

  @override
  State<CashDrawerReconciliationCard> createState() =>
      _CashDrawerReconciliationCardState();
}

class _CashDrawerReconciliationCardState
    extends State<CashDrawerReconciliationCard> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );
  final _openingCtrl = TextEditingController(text: '0');
  final _actualCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  static const _uuid = Uuid();

  String _shiftLabel = 'Full Day';
  bool _saving = false;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _openingCtrl.dispose();
    _actualCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    List<Map<String, dynamic>> rows = [];
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('cash_drawer_reconciliations')
              .select()
              .eq('restaurant_id', rid)
              .order('created_at', ascending: false)
              .limit(5),
        );
        rows = List<Map<String, dynamic>>.from(res);
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('cash_drawer_reconciliations', rid, rows),
        );
      } catch (_) {}
    }
    if (rows.isEmpty) {
      rows = await OfflineSyncManager()
          .loadSnapshot('cash_drawer_reconciliations', rid);
    }
    final merged = await OfflineSyncManager()
        .mergeWithMirrors('cash_drawer_reconciliations', rid, rows);

    if (!mounted) return;
    setState(() => _history = merged.take(5).toList());
  }

  Future<void> _saveReconciliation(CashDrawerMath math) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (_actualCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter counted physical drawer cash first.'),
          backgroundColor: AppColors.destructive,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final now = DateTime.now();
    final dateStr = DateFormat('yyyy-MM-dd').format(now);
    final opening = double.tryParse(_openingCtrl.text.trim()) ?? 0.0;
    final actual = double.tryParse(_actualCtrl.text.trim()) ?? 0.0;
    final staffName = AccessController().serverName ?? 'Manager';
    final recordId = _uuid.v4();

    final payload = <String, dynamic>{
      'id': recordId,
      'restaurant_id': rid,
      'shift_date': dateStr,
      'shift_label': _shiftLabel,
      'opening_cash': opening < 0 ? 0.0 : opening,
      'pos_cash_sales': math.posCashSales,
      'cash_expenses': math.cashExpenses,
      'expected_drawer_cash': math.expectedCash,
      'actual_drawer_cash': actual < 0 ? 0.0 : actual,
      'variance': math.variance,
      'cancelled_cash_bills_count': 0,
      'cancelled_cash_bills_amount': 0,
      'denied_cancel_attempts': 0,
      'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      'reconciled_by': AccessController().userId,
      'reconciled_by_name': staffName,
      'created_at': now.toUtc().toIso8601String(),
    };

    bool savedOnline = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('cash_drawer_reconciliations')
            .insert(payload);
        savedOnline = true;
        if (math.variance.abs() >= 1.0) {
          SupabaseConfig.client.functions.invoke(
            'notify-bill-cancel',
            body: {
              'restaurantId': rid,
              'eventType': 'cash_variance',
              'staffName': staffName,
              'billAmount': math.variance.abs(),
              'shiftLabel': _shiftLabel,
              'expectedCash': math.expectedCash,
              'actualCash': actual < 0 ? 0.0 : actual,
              'variance': math.variance,
              'timestamp': now.toUtc().toIso8601String(),
            },
          ).ignore();
        }
      } catch (_) {}
    }

    if (!savedOnline) {
      await OfflineSyncManager().enqueueWrite(
        type: 'cash_drawer_reconciliation',
        operation: 'insert',
        payload: payload,
      );
    }
    await OfflineSyncManager()
        .upsertLocalMirror('cash_drawer_reconciliations', rid, payload);

    if (!mounted) return;
    setState(() {
      _saving = false;
      _history = [payload, ..._history].take(5).toList();
      _actualCtrl.clear();
      _notesCtrl.clear();
    });

    final msg = math.isMatched
        ? 'Shift cash matched! ✓'
        : (math.isExcess
            ? 'Excess recorded (+${_currency.format(math.variance)})'
            : 'Short recorded (-${_currency.format(math.variance.abs())})');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(savedOnline ? msg : '$msg (queued offline)'),
        backgroundColor: math.isMatched
            ? AppColors.available
            : (math.isExcess ? AppColors.warning : AppColors.destructive),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final posCash = sumCashFromOrdersAndExpenses(orders: widget.orders);
    final cashExp = sumTodayCashExpenses(widget.expenses);
    final opening = double.tryParse(_openingCtrl.text.trim()) ?? 0.0;
    final actual = _actualCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(_actualCtrl.text.trim());

    final math = computeCashDrawerReconciliation(
      openingCash: opening,
      posCashSales: posCash,
      cashExpenses: cashExp,
      actualCash: actual,
    );

    final statusColor = actual == null
        ? context.mutedTextColor
        : (math.isMatched
            ? AppColors.available
            : (math.isExcess ? AppColors.warning : AppColors.destructive));
    final statusLabel = actual == null
        ? 'Enter Physical Cash'
        : (math.isMatched
            ? 'Matched ✓'
            : (math.isExcess
                ? 'Excess +${_currency.format(math.variance)}'
                : 'Short -${_currency.format(math.variance.abs())}'));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.wallet, color: AppColors.primary, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Shift Cash Drawer Reconciliation',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusLabel,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MetricChip(
                label: 'Cash Sales (Today)',
                value: _currency.format(math.posCashSales),
                color: AppColors.success,
              ),
              _MetricChip(
                label: 'Cash Expenses',
                value: _currency.format(math.cashExpenses),
                color: AppColors.destructive,
              ),
              _MetricChip(
                label: 'Expected Drawer',
                value: _currency.format(math.expectedCash),
                color: AppColors.primary,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _openingCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Opening Float (₹)',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _shiftLabel,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Shift',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  items: const ['Morning', 'Afternoon', 'Evening', 'Full Day']
                      .map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(
                              s,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _shiftLabel = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _actualCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Actual Cash Counted (₹)',
                    hintText: '0.00',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : () => _saveReconciliation(math),
              icon: _saving
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(LucideIcons.checkCircle2, size: 16),
              label: Text(_saving ? 'Saving...' : 'Close & Save Shift Cash'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (_history.isNotEmpty) ...[
            const Divider(height: 22),
            Text(
              'Recent Reconciliations',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.mutedTextColor,
              ),
            ),
            const SizedBox(height: 6),
            for (final h in _history.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        '${h['shift_date'] ?? ''} • ${h['shift_label'] ?? 'Shift'} (${h['reconciled_by_name'] ?? 'Staff'})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      () {
                        final v = (h['variance'] as num?)?.toDouble() ?? 0.0;
                        if (v.abs() < 1) return 'Matched';
                        return '${v > 0 ? '+' : ''}${_currency.format(v)}';
                      }(),
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: ((h['variance'] as num?)?.toDouble() ?? 0.0)
                                    .abs() <
                                1
                            ? AppColors.available
                            : AppColors.destructive,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricChip({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              color: context.mutedTextColor,
            ),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
