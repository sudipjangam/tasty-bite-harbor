import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/theme/app_theme.dart';
import '../../quickserve/presentation/daily_summary_sheet.dart';
import '../data/financial_models.dart';
import 'widgets/financial_sub_screens.dart';

class FinancialScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialOrders;
  final List<Map<String, dynamic>>? initialExpenses;
  final List<Map<String, dynamic>>? initialInvoices;
  final List<Map<String, dynamic>>? initialPayments;
  final List<Map<String, dynamic>>? initialBudgets;
  final List<Map<String, dynamic>>? initialAccounts;

  const FinancialScreen({
    super.key,
    this.initialOrders,
    this.initialExpenses,
    this.initialInvoices,
    this.initialPayments,
    this.initialBudgets,
    this.initialAccounts,
  });

  @override
  State<FinancialScreen> createState() => _FinancialScreenState();
}

class _FinancialScreenState extends State<FinancialScreen> {
  FinancialView _activeView = FinancialView.hub;
  int _daysWindow = 30;
  bool _loading = false;

  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _expenses = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _budgets = [];
  List<Map<String, dynamic>> _accounts = [];

  RealtimeChannel? _channel;
  int _loadGen = 0;

  bool get _hasInjectedData =>
      widget.initialOrders != null ||
      widget.initialExpenses != null ||
      widget.initialInvoices != null ||
      widget.initialPayments != null ||
      widget.initialBudgets != null ||
      widget.initialAccounts != null;

  @override
  void initState() {
    super.initState();
    if (_hasInjectedData) {
      _orders = List<Map<String, dynamic>>.from(widget.initialOrders ?? const []);
      _expenses = List<Map<String, dynamic>>.from(widget.initialExpenses ?? const []);
      _invoices = List<Map<String, dynamic>>.from(widget.initialInvoices ?? const []);
      _payments = List<Map<String, dynamic>>.from(widget.initialPayments ?? const []);
      _budgets = List<Map<String, dynamic>>.from(widget.initialBudgets ?? const []);
      _accounts = List<Map<String, dynamic>>.from(widget.initialAccounts ?? const []);
    } else {
      _loadFinancials();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    super.dispose();
  }

  void _scheduleRealtimeReload() {
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 800), () {
      if (mounted) unawaited(_loadFinancials(silent: true));
    });
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      final filter = PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'restaurant_id',
        value: rid,
      );
      _channel = SupabaseConfig.client
          .channel('financial_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'expenses',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'invoices',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'payments',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'budgets',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[FinancialScreen] Realtime note: $e');
    }
  }

  Future<void> _loadFinancials({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    final gen = ++_loadGen;
    if (!silent && mounted) setState(() => _loading = true);

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day - (_daysWindow - 1))
        .toUtc()
        .toIso8601String();

    var orderRows = _orders;
    var expRows = _expenses;
    var invRows = _invoices;
    var payRows = _payments;
    var budRows = _budgets;
    var accRows = _accounts;

    var oOk = false;
    var eOk = false;
    var iOk = false;
    var pOk = false;
    var bOk = false;
    Object? firstErr;

    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('orders')
                  .select()
                  .eq('restaurant_id', rid)
                  .gte('created_at', start)
                  .order('created_at', ascending: false),
            );
            orderRows = List<Map<String, dynamic>>.from(res);
            oOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('financial_orders', rid, orderRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] orders snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] orders load error: $e');
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('expenses')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('expense_date', ascending: false),
            );
            expRows = List<Map<String, dynamic>>.from(res);
            eOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('expenses', rid, expRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] expenses snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] expenses load error: $e');
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('invoices')
                  .select('*, invoice_line_items(*)')
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            invRows = List<Map<String, dynamic>>.from(res);
            iOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('financial_invoices', rid, invRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] invoices snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] invoices load error: $e');
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('payments')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('payment_date', ascending: false),
            );
            payRows = List<Map<String, dynamic>>.from(res);
            pOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('financial_payments', rid, payRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] payments snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] payments load error: $e');
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('budgets')
                  .select('*, budget_line_items(*, account:chart_of_accounts(*))')
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            budRows = List<Map<String, dynamic>>.from(res);
            bOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('financial_budgets', rid, budRows)
                  .catchError((Object e) {
                debugPrint('[FinancialScreen] budgets snapshot note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[FinancialScreen] budgets load error: $e');
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('chart_of_accounts')
                  .select('id, account_name, account_code, account_type')
                  .eq('restaurant_id', rid)
                  .eq('is_active', true)
                  .order('account_code'),
            );
            accRows = List<Map<String, dynamic>>.from(res);
          } catch (_) {}
        }(),
      ]);

      if (oOk || eOk || iOk || pOk || bOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!oOk) {
      orderRows = await OfflineSyncManager().loadSnapshot('financial_orders', rid);
      if (orderRows.isEmpty) {
        orderRows = await OfflineSyncManager().loadSnapshot('orders', rid);
      }
    }
    if (!eOk) {
      expRows = await OfflineSyncManager().loadSnapshot('expenses', rid);
    }
    if (!iOk) {
      invRows = await OfflineSyncManager().loadSnapshot('financial_invoices', rid);
    }
    if (!pOk) {
      payRows = await OfflineSyncManager().loadSnapshot('financial_payments', rid);
    }
    if (!bOk) {
      budRows = await OfflineSyncManager().loadSnapshot('financial_budgets', rid);
    }

    orderRows = await OfflineSyncManager().mergeWithMirrors('orders', rid, orderRows);
    expRows = await OfflineSyncManager().mergeWithMirrors('expenses', rid, expRows);

    if (!mounted || gen != _loadGen) return;
    setState(() {
      _orders = orderRows;
      _expenses = expRows;
      _invoices = invRows;
      _payments = payRows;
      _budgets = budRows;
      _accounts = accRows;
      _loading = false;
    });
  }

  String get _periodLabel {
    if (_daysWindow == 1) return 'Today';
    if (_daysWindow == 7) return 'Last 7 Days';
    if (_daysWindow == 30) return 'Last 30 Days';
    return 'Last 90 Days';
  }

  void _printSummary(
    DailySummaryStats summary,
    ProfitLossSummary pl,
  ) {
    final access = AccessController();
    final bytes = ThermalPrinterService().buildDailySummaryReceiptBytes(
      restaurantName: access.restaurantName ?? 'Swadeshi POS',
      title: 'FINANCIAL P&L REPORT',
      periodLabel: _periodLabel,
      totalOrders: summary.totalOrders,
      ncOrders: pl.ncOrderCount,
      grossSales: summary.grossSales,
      discountTotal: pl.totalCosts,
      netRevenue: pl.netProfit,
      cashTotal: summary.cashTotal,
      upiTotal: summary.upiTotal,
      cardTotal: summary.cardTotal,
    );
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Sending P&L report to printer...'),
          duration: Duration(seconds: 2),
        ),
      );
    ThermalPrinterService().printBufferBackground(
      bytes: bytes,
      onDone: (ok) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                ok
                    ? 'P&L report printed ✓'
                    : 'Connect printer in Settings to print report',
              ),
              backgroundColor: ok ? AppColors.available : AppColors.warning,
            ),
          );
      },
    );
  }

  static const _uuid = Uuid();

  Future<void> _markInvoicePaid(Map<String, dynamic> inv) async {
    final rid = AccessController().restaurantId;
    final id = inv['id']?.toString() ?? '';
    final total = asDouble(inv['total_amount']);
    final prevStatus = inv['status'];
    final prevPaid = inv['paid_amount'];
    final balance = (total - asDouble(prevPaid)).clamp(0.0, double.infinity);
    if (id.isEmpty) return;

    var method = 'upi';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Record Payment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Mark ${inv['invoice_number'] ?? 'invoice'} paid (${fmtInr(balance > 0 ? balance : total)})',
                style: GoogleFonts.inter(fontSize: 13),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Payment Method'),
                items: const [
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'card', child: Text('Card')),
                  DropdownMenuItem(value: 'bank_transfer', child: Text('Bank Transfer')),
                  DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
                  DropdownMenuItem(value: 'online', child: Text('Online')),
                ],
                onChanged: (v) {
                  if (v != null) setDlgState(() => method = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: SwadeshiFinColors.emerald,
                foregroundColor: Colors.white,
              ),
              child: const Text('Mark Paid'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    setState(() {
      _invoices = _invoices.map((row) {
        if (row['id']?.toString() == id) {
          return {...row, 'status': 'paid', 'paid_amount': total};
        }
        return row;
      }).toList();
    });

    if (rid == null || rid.isEmpty || _hasInjectedData) return;
    try {
      final now = DateTime.now();
      final paymentNo =
          'PAY-${DateFormat('yyyyMMdd').format(now)}-${_uuid.v4().substring(0, 6).toUpperCase()}';
      await SupabaseConfig.client.rpc(
        'settle_invoice_atomic',
        params: {
          'p_invoice_id': id,
          'p_payment_number': paymentNo,
          'p_payment_method': method,
          'p_payment_date': DateFormat('yyyy-MM-dd').format(now),
        },
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invoice marked as paid (${method.toUpperCase()})'),
          backgroundColor: SwadeshiFinColors.emerald,
        ),
      );
      unawaited(_loadFinancials(silent: true));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _invoices = _invoices.map((row) {
          if (row['id']?.toString() == id) {
            return {...row, 'status': prevStatus, 'paid_amount': prevPaid};
          }
          return row;
        }).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update invoice: $e'),
          backgroundColor: SwadeshiFinColors.rose,
        ),
      );
      unawaited(_loadFinancials(silent: true));
    }
  }

  Future<void> _showCreateInvoiceDialog() async {
    final nameCtrl = TextEditingController();
    final gstinCtrl = TextEditingController();
    final descCtrl = TextEditingController(text: 'Restaurant Catering');
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController();
    double taxRate = 5;
    String placeOfSupply = '27-Maharashtra';
    bool isInterState = false;
    final dueDate = DateTime.now().add(const Duration(days: 30));

    const states = [
      '27-Maharashtra',
      '29-Karnataka',
      '07-Delhi',
      '24-Gujarat',
      '33-Tamil Nadu',
      '36-Telangana',
      '09-Uttar Pradesh',
      '19-West Bengal',
      '08-Rajasthan',
    ];

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'New GST Invoice',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ctx.textColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Customer Name *'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: gstinCtrl,
                      decoration: const InputDecoration(labelText: 'Customer GSTIN (optional)'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(labelText: 'Item Description'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Qty'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Unit Price (₹) *'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<double>(
                      initialValue: taxRate,
                      decoration: const InputDecoration(labelText: 'GST Slab'),
                      items: const [0.0, 5.0, 12.0, 18.0, 28.0]
                          .map((r) => DropdownMenuItem(
                                value: r,
                                child: Text(r == 0 ? '0% Exempt' : 'GST @ ${r.toInt()}%'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => taxRate = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: placeOfSupply,
                      decoration: const InputDecoration(labelText: 'Place of Supply'),
                      items: states
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => placeOfSupply = v);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Inter-state supply (IGST)'),
                      value: isInterState,
                      onChanged: (v) => setModalState(() => isInterState = v),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        if (nameCtrl.text.trim().isEmpty ||
                            asDouble(priceCtrl.text) <= 0) {
                          return;
                        }
                        Navigator.pop(ctx, true);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Create Invoice'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (created != true) return;
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    final qty = asDouble(qtyCtrl.text) > 0 ? asDouble(qtyCtrl.text) : 1.0;
    final unitPrice = asDouble(priceCtrl.text);
    final subtotal = qty * unitPrice;
    final taxAmount = subtotal * (taxRate / 100.0);
    final total = subtotal + taxAmount;
    final now = DateTime.now();
    final invNo =
        'INV-${DateFormat('yyyyMMdd').format(now)}-${_uuid.v4().substring(0, 6).toUpperCase()}';

    try {
      await SupabaseConfig.client.rpc(
        'create_invoice_atomic',
        params: {
          'p_restaurant_id': rid,
          'p_invoice_number': invNo,
          'p_customer_name': nameCtrl.text.trim(),
          'p_customer_gstin': gstinCtrl.text.trim().isEmpty ? null : gstinCtrl.text.trim(),
          'p_place_of_supply': placeOfSupply,
          'p_invoice_date': DateFormat('yyyy-MM-dd').format(now),
          'p_due_date': DateFormat('yyyy-MM-dd').format(dueDate),
          'p_subtotal': subtotal,
          'p_tax_amount': taxAmount,
          'p_cgst_amount': isInterState ? 0 : taxAmount / 2,
          'p_sgst_amount': isInterState ? 0 : taxAmount / 2,
          'p_igst_amount': isInterState ? taxAmount : 0,
          'p_total_amount': total,
          'p_description': descCtrl.text.trim().isEmpty ? 'Restaurant Service' : descCtrl.text.trim(),
          'p_hsn_code': '996331',
          'p_quantity': qty,
          'p_unit_price': unitPrice,
          'p_tax_rate': taxRate,
        },
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invoice $invNo created'),
          backgroundColor: SwadeshiFinColors.emerald,
        ),
      );
      unawaited(_loadFinancials(silent: true));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create invoice: $e'),
          backgroundColor: SwadeshiFinColors.rose,
        ),
      );
    }
  }

  Future<void> _showCreateBudgetDialog() async {
    if (_accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add an account category in Chart of Accounts before creating a budget.'),
          backgroundColor: SwadeshiFinColors.amber,
        ),
      );
      return;
    }

    final nameCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    String type = 'monthly';
    String? accountId = _accounts.first['id']?.toString();
    String? formError;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'New Budget',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ctx.textColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Budget Name *'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Period Type'),
                      items: const [
                        DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                        DropdownMenuItem(value: 'quarterly', child: Text('Quarterly')),
                        DropdownMenuItem(value: 'annual', child: Text('Annual')),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => type = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: accountId,
                      decoration: const InputDecoration(labelText: 'Account Category *'),
                      items: _accounts
                          .map((a) => DropdownMenuItem(
                                value: a['id']?.toString(),
                                child: Text((a['account_name'] ?? 'Account').toString()),
                              ))
                          .toList(),
                      onChanged: (v) => setModalState(() => accountId = v),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Budget Limit (₹) *'),
                    ),
                    if (formError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        formError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: SwadeshiFinColors.rose,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        final amt = asDouble(amountCtrl.text);
                        if (nameCtrl.text.trim().isEmpty) {
                          setModalState(() => formError = 'Enter a budget name.');
                          return;
                        }
                        if (accountId == null || accountId!.isEmpty) {
                          setModalState(() => formError = 'Select an account category.');
                          return;
                        }
                        if (amt <= 0) {
                          setModalState(() => formError = 'Enter a positive budget limit.');
                          return;
                        }
                        Navigator.pop(ctx, true);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Save Budget'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (created != true) return;
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty || accountId == null || accountId!.isEmpty) return;
    final now = DateTime.now();
    final year = now.year;
    final amount = asDouble(amountCtrl.text);
    if (amount <= 0) return;

    // Derive period_start / period_end from selected budget_type
    DateTime periodStart;
    DateTime periodEnd;
    if (type == 'monthly') {
      periodStart = DateTime(year, now.month, 1);
      periodEnd = DateTime(year, now.month + 1, 0);
    } else if (type == 'quarterly') {
      final qStartMonth = ((now.month - 1) ~/ 3) * 3 + 1;
      periodStart = DateTime(year, qStartMonth, 1);
      periodEnd = DateTime(year, qStartMonth + 3, 0);
    } else {
      periodStart = DateTime(year, 1, 1);
      periodEnd = DateTime(year, 12, 31);
    }

    try {
      await SupabaseConfig.client.rpc(
        'create_budget_atomic',
        params: {
          'p_restaurant_id': rid,
          'p_budget_name': nameCtrl.text.trim(),
          'p_budget_type': type,
          'p_budget_year': year,
          'p_account_id': accountId,
          'p_budgeted_amount': amount,
          'p_period_start': DateFormat('yyyy-MM-dd').format(periodStart),
          'p_period_end': DateFormat('yyyy-MM-dd').format(periodEnd),
        },
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Budget created'),
          backgroundColor: SwadeshiFinColors.emerald,
        ),
      );
      unawaited(_loadFinancials(silent: true));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create budget: $e'),
          backgroundColor: SwadeshiFinColors.rose,
        ),
      );
    }
  }

  String _titleForView(FinancialView v) => switch (v) {
        FinancialView.hub => 'Financial P&L & GST',
        FinancialView.profitLoss => 'Profit & Loss',
        FinancialView.cashFlow => 'Cash Flow',
        FinancialView.invoices => 'Invoices',
        FinancialView.budgets => 'Budgets',
        FinancialView.gst => 'GST & Tax',
        FinancialView.reports => 'Reports & Drawer',
      };

  // Memoize expensive P&L / GST / CashFlow / Trend recomputes across tab switches.
  List<Map<String, dynamic>>? _memoOrdersRef;
  List<Map<String, dynamic>>? _memoExpensesRef;
  List<Map<String, dynamic>>? _memoInvoicesRef;
  List<Map<String, dynamic>>? _memoPaymentsRef;
  List<Map<String, dynamic>>? _memoBudgetsRef;
  int? _memoDaysWindow;
  DateTime? _memoDayBucket;
  DailySummaryStats? _memoSummary;
  ProfitLossSummary? _memoPl;
  CashFlowSummary? _memoCf;
  GstOverview? _memoGst;
  List<GstFilingDueDate>? _memoFilingDates;
  BudgetTotals? _memoBudgetTotals;
  List<PeriodTrendPoint>? _memoTrend;

  void _ensureFinancialMemo() {
    final now = DateTime.now();
    final dayBucket = DateTime(now.year, now.month, now.day);
    if (identical(_memoOrdersRef, _orders) &&
        identical(_memoExpensesRef, _expenses) &&
        identical(_memoInvoicesRef, _invoices) &&
        identical(_memoPaymentsRef, _payments) &&
        identical(_memoBudgetsRef, _budgets) &&
        _memoDaysWindow == _daysWindow &&
        _memoDayBucket == dayBucket) {
      return;
    }
    _memoOrdersRef = _orders;
    _memoExpensesRef = _expenses;
    _memoInvoicesRef = _invoices;
    _memoPaymentsRef = _payments;
    _memoBudgetsRef = _budgets;
    _memoDaysWindow = _daysWindow;
    _memoDayBucket = dayBucket;

    // Use midnight N-1 calendar days ago (inclusive) so online query and cache match exactly.
    final cutoff = DateTime(dayBucket.year, dayBucket.month, dayBucket.day - (_daysWindow - 1));
    final scopedOrders = _orders.where((o) {
      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '');
      return dt == null || !dt.toLocal().isBefore(cutoff);
    }).toList();
    final scopedExpenses = _expenses.where((e) {
      final dt = DateTime.tryParse(
          (e['expense_date'] ?? e['created_at'] ?? '').toString());
      return dt == null || !dt.toLocal().isBefore(cutoff);
    }).toList();
    final scopedInvoices = _invoices.where((inv) {
      final dt = DateTime.tryParse(
          (inv['invoice_date'] ?? inv['created_at'] ?? '').toString());
      return dt == null || !dt.toLocal().isBefore(cutoff);
    }).toList();

    _memoSummary = computeDailySummaryStats(scopedOrders);
    _memoPl = computeProfitLoss(scopedOrders, scopedExpenses);
    _memoCf = computeCashFlowSummary(_invoices, _payments);
    _memoGst = computeGstOverview(scopedOrders, scopedInvoices);
    _memoFilingDates = computeGstFilingDates();
    _memoBudgetTotals = computeBudgetTotals(_budgets);
    _memoTrend = computeRecentTrendBuckets(
      scopedOrders,
      scopedExpenses,
      daysWindow: _daysWindow,
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureFinancialMemo();
    final summary = _memoSummary!;
    final pl = _memoPl!;
    final cf = _memoCf!;
    final gst = _memoGst!;
    final filingDates = _memoFilingDates!;
    final budgetTotals = _memoBudgetTotals!;
    final trend = _memoTrend!;

    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final bodyContent = _loading
        ? const Center(child: CircularProgressIndicator())
        : _buildViewBody(
            activeView: _activeView,
            summary: summary,
            pl: pl,
            cf: cf,
            gst: gst,
            filingDates: filingDates,
            budgetTotals: budgetTotals,
            trend: trend,
          );

    return PopScope(
      canPop: _activeView == FinancialView.hub || isWide,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _activeView != FinancialView.hub) {
          setState(() => _activeView = FinancialView.hub);
        }
      },
      child: Scaffold(
        backgroundColor: context.bgColor,
        appBar: AppBar(
          leading: (!isWide && _activeView != FinancialView.hub)
              ? IconButton(
                  icon: const Icon(LucideIcons.chevronLeft),
                  tooltip: 'Back to Financials',
                  onPressed: () => setState(() => _activeView = FinancialView.hub),
                )
              : null,
          title: Row(
            children: [
              if (isWide || _activeView == FinancialView.hub) ...[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    gradient: SwadeshiFinColors.orangeGradient,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    LucideIcons.indianRupee,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Flexible(
                child: Text(
                  isWide ? 'Financial P&L & GST' : _titleForView(_activeView),
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            PopupMenuButton<int>(
              tooltip: 'Date range',
              initialValue: _daysWindow,
              onSelected: (days) {
                setState(() => _daysWindow = days);
                if (!_hasInjectedData) _loadFinancials();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 1, child: Text('Today')),
                PopupMenuItem(value: 7, child: Text('Last 7 Days')),
                PopupMenuItem(value: 30, child: Text('Last 30 Days')),
                PopupMenuItem(value: 90, child: Text('Last 90 Days')),
              ],
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 11),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: SwadeshiFinColors.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: SwadeshiFinColors.orange.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _daysWindow == 1 ? 'Today' : '${_daysWindow}D',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: SwadeshiFinColors.orangeDeep,
                      ),
                    ),
                    const Icon(
                      LucideIcons.chevronDown,
                      size: 13,
                      color: SwadeshiFinColors.orangeDeep,
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Print P&L Summary',
              onPressed: () => _printSummary(summary, pl),
              icon: const Icon(LucideIcons.printer, size: 19),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: () => _loadFinancials(),
              icon: const Icon(LucideIcons.refreshCw, size: 18),
            ),
          ],
        ),
        body: Column(
          children: [
            const OfflineStatusBanner(),
            Expanded(
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSidebar(),
                        Expanded(child: bodyContent),
                      ],
                    )
                  : bodyContent,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar() {
    final items = <(FinancialView, String, IconData, Color)>[
      (FinancialView.hub, 'Home Hub', LucideIcons.layoutGrid, SwadeshiFinColors.orangeDeep),
      (FinancialView.profitLoss, 'Profit & Loss', LucideIcons.trendingUp, SwadeshiFinColors.orangeDeep),
      (FinancialView.cashFlow, 'Cash Flow', LucideIcons.wallet, SwadeshiFinColors.blue),
      (FinancialView.invoices, 'Invoices', LucideIcons.receipt, SwadeshiFinColors.navy),
      (FinancialView.budgets, 'Budgets', LucideIcons.target, SwadeshiFinColors.amber),
      (FinancialView.gst, 'GST & Tax', LucideIcons.landmark, SwadeshiFinColors.emerald),
      (FinancialView.reports, 'Reports & Drawer', LucideIcons.fileText, SwadeshiFinColors.slate),
    ];

    return Container(
      width: 224,
      margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: items.map((item) {
          final active = _activeView == item.$1;
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _activeView = item.$1),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: active ? item.$4.withValues(alpha: 0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      item.$3,
                      size: 16,
                      color: active ? item.$4 : context.mutedTextColor,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        item.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? item.$4 : context.textColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildViewBody({
    required FinancialView activeView,
    required DailySummaryStats summary,
    required ProfitLossSummary pl,
    required CashFlowSummary cf,
    required GstOverview gst,
    required List<GstFilingDueDate> filingDates,
    required BudgetTotals budgetTotals,
    required List<PeriodTrendPoint> trend,
  }) {
    switch (activeView) {
      case FinancialView.profitLoss:
        return ProfitLossSubView(
          pl: pl,
          periodLabel: _periodLabel,
          onPrint: () => _printSummary(summary, pl),
        );
      case FinancialView.cashFlow:
        return CashFlowSubView(
          cf: cf,
          invoices: _invoices,
          payments: _payments,
        );
      case FinancialView.invoices:
        return InvoicesSubView(
          invoices: _invoices,
          onCreateInvoice: _showCreateInvoiceDialog,
          onMarkPaid: _markInvoicePaid,
        );
      case FinancialView.budgets:
        return BudgetsSubView(
          budgets: _budgets,
          totals: budgetTotals,
          onCreateBudget: _showCreateBudgetDialog,
        );
      case FinancialView.gst:
        return GstSubView(
          gst: gst,
          filingDates: filingDates,
          periodLabel: _periodLabel,
        );
      case FinancialView.reports:
        return ReportsDrawerSubView(
          pl: pl,
          gst: gst,
          periodLabel: _periodLabel,
          orders: _orders,
          expenses: _expenses,
          onPrint: () => _printSummary(summary, pl),
        );
      case FinancialView.hub:
        return _buildHub(pl, cf, gst, filingDates, budgetTotals, trend);
    }
  }

  Widget _buildHub(
    ProfitLossSummary pl,
    CashFlowSummary cf,
    GstOverview gst,
    List<GstFilingDueDate> filingDates,
    BudgetTotals budgetTotals,
    List<PeriodTrendPoint> trend,
  ) {
    final gstr1 = filingDates.first;
    final tools = [
      _ToolCardData(
        view: FinancialView.profitLoss,
        title: 'Profit & Loss',
        subtitle: 'Sales, costs & net margin',
        stat: pl.totalRevenue > 0
            ? '${fmtShortInr(pl.netProfit)} net · ${pl.profitMarginPct.toStringAsFixed(1)}%'
            : 'View statement',
        icon: LucideIcons.trendingUp,
        accent: SwadeshiFinColors.orange,
      ),
      _ToolCardData(
        view: FinancialView.cashFlow,
        title: 'Cash Flow',
        subtitle: 'Pending & received cash',
        stat: cf.receivables > 0
            ? '${fmtShortInr(cf.receivables)} to collect'
            : '₹0 pending',
        icon: LucideIcons.wallet,
        accent: SwadeshiFinColors.blue,
      ),
      _ToolCardData(
        view: FinancialView.invoices,
        title: 'Invoices',
        subtitle: 'Create & track customer bills',
        stat: cf.overdueCount > 0
            ? '${cf.overdueCount} overdue · ${cf.unpaidCount} open'
            : _invoices.isNotEmpty
                ? '${_invoices.length} bills'
                : 'Create first bill',
        statAlert: cf.overdueCount > 0,
        icon: LucideIcons.receipt,
        accent: SwadeshiFinColors.navy,
      ),
      _ToolCardData(
        view: FinancialView.budgets,
        title: 'Budgets',
        subtitle: 'Monthly spending limits',
        stat: budgetTotals.totalBudgeted > 0
            ? '${budgetTotals.usedPct.round()}% used'
            : 'Set targets',
        icon: LucideIcons.target,
        accent: SwadeshiFinColors.amber,
      ),
      _ToolCardData(
        view: FinancialView.gst,
        title: 'GST & Tax',
        subtitle: 'GSTR-1, GSTR-3B, ITC & HSN',
        stat: gstr1.isOverdue
            ? 'GSTR-1 overdue'
            : 'GSTR-1 due ${DateFormat('dd MMM').format(gstr1.date)}',
        statAlert: gstr1.isOverdue,
        icon: LucideIcons.landmark,
        accent: SwadeshiFinColors.emerald,
      ),
      _ToolCardData(
        view: FinancialView.reports,
        title: 'Reports & Drawer',
        subtitle: 'Print, CSV & cash register',
        stat: gst.totalTax > 0 ? 'GST ${fmtShortInr(gst.totalTax)}' : 'Open drawer check',
        icon: LucideIcons.fileText,
        accent: SwadeshiFinColors.slate,
      ),
    ];

    final maxBar = trend.fold<double>(1000, (m, pt) {
      final localMax = pt.revenue > pt.costs ? pt.revenue : pt.costs;
      return localMax > m ? localMax : m;
    });

    return RefreshIndicator(
      onRefresh: () => _loadFinancials(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          // Deep Navy -> Royal Blue Hero Net Profit Card with Swadeshi Orange top bar
          Container(
            decoration: BoxDecoration(
              gradient: SwadeshiFinColors.heroGradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: SwadeshiFinColors.navy.withValues(alpha: 0.25),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 4,
                  decoration: const BoxDecoration(
                    gradient: SwadeshiFinColors.orangeGradient,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Net Profit · $_periodLabel',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: SwadeshiFinColors.orange.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: SwadeshiFinColors.orange.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Text(
                              '${pl.profitMarginPct.toStringAsFixed(1)}% Margin',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFED7AA),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        fmtInr(pl.netProfit),
                        style: GoogleFonts.poppins(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.only(top: 12),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: Colors.white24),
                          ),
                        ),
                        child: Row(
                          children: [
                            _HeroMetric(
                              label: 'Revenue',
                              value: fmtShortInr(pl.totalRevenue),
                              color: Colors.white,
                            ),
                            _HeroMetric(
                              label: 'Expenses',
                              value: fmtShortInr(pl.totalCosts),
                              color: const Color(0xFFFDBA74),
                            ),
                            _HeroMetric(
                              label: 'Est. GST',
                              value: fmtShortInr(gst.totalTax),
                              color: const Color(0xFF6EE7B7),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // Zero-scroll 2x3 Tool Grid (3-col on wide)
          Row(
            children: [
              Expanded(
                child: Text(
                  'ALL FINANCIAL TOOLS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Tap any section',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tools.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.sizeOf(context).width >= 700 ? 3 : 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.24,
            ),
            itemBuilder: (context, idx) {
              final t = tools[idx];
              return _ToolCard(
                data: t,
                onTap: () => setState(() => _activeView = t.view),
              );
            },
          ),

          const SizedBox(height: 18),

          // Revenue vs Expenses Bar Chart (Royal Blue vs Swadeshi Orange)
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Revenue vs Expenses',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        _LegendDot(label: 'Sales', color: SwadeshiFinColors.navy),
                        const SizedBox(width: 10),
                        _LegendDot(label: 'Costs', color: SwadeshiFinColors.orange),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 155,
                  child: BarChart(
                    BarChartData(
                      maxY: maxBar * 1.18,
                      alignment: BarChartAlignment.spaceAround,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: (maxBar / 3).clamp(1, double.infinity),
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: context.borderColor,
                          strokeWidth: 0.7,
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (val, _) {
                              final i = val.toInt();
                              return Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  i >= 0 && i < trend.length ? trend[i].label : '',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      barGroups: List.generate(trend.length, (i) {
                        final pt = trend[i];
                        return BarChartGroupData(
                          x: i,
                          barsSpace: 3,
                          barRods: [
                            BarChartRodData(
                              toY: pt.revenue.clamp(0, double.infinity),
                              color: SwadeshiFinColors.navy,
                              width: 10,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                            BarChartRodData(
                              toY: pt.costs.clamp(0, double.infinity),
                              color: SwadeshiFinColors.orange,
                              width: 10,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Needs Attention
          Container(
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 9),
                  child: Text(
                    'NEEDS ATTENTION',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: context.mutedTextColor,
                    ),
                  ),
                ),
                const Divider(height: 1),
                if (cf.overdueCount > 0) ...[
                  _AttentionRow(
                    dotColor: SwadeshiFinColors.rose,
                    title: '${cf.overdueCount} overdue invoice${cf.overdueCount == 1 ? '' : 's'} (${fmtInr(cf.overdueAmount)})',
                    subtitle: 'Tap to follow up and record payment',
                    onTap: () => setState(() => _activeView = FinancialView.invoices),
                  ),
                  const Divider(height: 1),
                ],
                _AttentionRow(
                  dotColor: gstr1.isOverdue
                      ? SwadeshiFinColors.rose
                      : SwadeshiFinColors.emerald,
                  title: 'GSTR-1 ${gstr1.isOverdue ? 'overdue' : 'due ${DateFormat('dd MMM yyyy').format(gstr1.date)}'}',
                  subtitle: gstr1.isOverdue
                      ? 'File immediately under GST & Tax'
                      : '${gstr1.daysRemaining} days left · ${gstr1.period}',
                  onTap: () => setState(() => _activeView = FinancialView.gst),
                ),
                if (pl.totalRevenue == 0) ...[
                  const Divider(height: 1),
                  _AttentionRow(
                    dotColor: SwadeshiFinColors.orange,
                    title: 'No sales recorded in $_periodLabel',
                    subtitle: 'Completed POS bills auto-populate P&L and GST',
                    onTap: () => setState(() => _activeView = FinancialView.profitLoss),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _HeroMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 11, color: Colors.white60),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolCardData {
  final FinancialView view;
  final String title;
  final String subtitle;
  final String stat;
  final bool statAlert;
  final IconData icon;
  final Color accent;

  const _ToolCardData({
    required this.view,
    required this.title,
    required this.subtitle,
    required this.stat,
    this.statAlert = false,
    required this.icon,
    required this.accent,
  });
}

class _ToolCard extends StatelessWidget {
  final _ToolCardData data;
  final VoidCallback onTap;

  const _ToolCard({required this.data, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.cardColor,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 3.5, color: data.accent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: data.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(data.icon, size: 16, color: data.accent),
                          ),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 16,
                            color: context.mutedTextColor,
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            data.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.only(top: 5),
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: context.borderColor)),
                        ),
                        child: Text(
                          data.stat,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: data.statAlert
                                ? SwadeshiFinColors.rose
                                : data.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final String label;
  final Color color;

  const _LegendDot({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
        ),
      ],
    );
  }
}

class _AttentionRow extends StatelessWidget {
  final Color dotColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AttentionRow({
    required this.dotColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 16, color: dotColor),
          ],
        ),
      ),
    );
  }
}
