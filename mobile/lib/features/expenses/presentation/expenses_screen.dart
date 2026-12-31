import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/theme/app_theme.dart';

class ExpensesScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialExpenses;

  const ExpensesScreen({super.key, this.initialExpenses});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const _uuid = Uuid();
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _expenses = [];
  String _selectedCategory = 'All';
  String _searchQuery = '';
  bool _loading = false;
  RealtimeChannel? _channel;

  static const _categories = [
    'All',
    'Ingredients',
    'Utilities',
    'Salaries',
    'Rent',
    'Maintenance',
    'Packaging',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialExpenses != null) {
      _expenses = widget.initialExpenses!;
    } else {
      _loadExpenses();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    _searchController.dispose();
    super.dispose();
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('expenses_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'expenses',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _loadExpenses(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[ExpensesScreen] Realtime note: $e');
    }
  }

  Future<void> _loadExpenses() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    List<Map<String, dynamic>> rows = [];
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('expenses')
              .select()
              .eq('restaurant_id', rid)
              .order('expense_date', ascending: false)
              .limit(150),
        );
        rows = List<Map<String, dynamic>>.from(res);
        unawaited(OfflineSyncManager().saveSnapshot('expenses', rid, rows));
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot('expenses', rid);
    }
    rows = await OfflineSyncManager().mergeWithMirrors('expenses', rid, rows);

    if (!mounted) return;
    setState(() {
      _expenses = rows;
      _loading = false;
    });
  }

  Future<void> _openAddExpenseSheet() async {
    final rid = AccessController().restaurantId ?? '';
    final amountCtrl = TextEditingController();
    final vendorCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var category = 'Ingredients';
    var paymentMethod = 'cash';

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (mCtx) => StatefulBuilder(
        builder: (mCtx, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(mCtx).bottom),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: mCtx.cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Record Expense',
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: mCtx.textColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: _categories
                        .where((c) => c != 'All')
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setModalState(() => category = v ?? 'Other'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount (₹) *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: vendorCtrl,
                    decoration: const InputDecoration(labelText: 'Vendor / Payee'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMethod,
                    decoration: const InputDecoration(labelText: 'Payment Method'),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'upi', child: Text('UPI')),
                      DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                      DropdownMenuItem(value: 'card', child: Text('Card')),
                    ],
                    onChanged: (v) => setModalState(() => paymentMethod = v ?? 'cash'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(labelText: 'Notes / Description'),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () {
                      if ((double.tryParse(amountCtrl.text.trim()) ?? 0) <= 0) {
                        return;
                      }
                      Navigator.pop(mCtx, true);
                    },
                    child: const Text('Save Expense'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final now = DateTime.now();
      final nowIso = now.toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'category': category,
        'amount': double.parse(amountCtrl.text.trim()),
        if (vendorCtrl.text.trim().isNotEmpty)
          'vendor_name': vendorCtrl.text.trim(),
        if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
        'expense_date': DateFormat('yyyy-MM-dd').format(now),
        'payment_method': paymentMethod,
        'status': 'paid',
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('expenses').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('expenses', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'expense',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) {
        setState(() => _expenses.insert(0, payload));
      }
    }

    amountCtrl.dispose();
    vendorCtrl.dispose();
    descCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _expenses.where((e) {
      if (_selectedCategory != 'All' &&
          (e['category']?.toString() ?? '') != _selectedCategory) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final v = (e['vendor_name'] ?? '').toString().toLowerCase();
        final d = (e['description'] ?? '').toString().toLowerCase();
        final c = (e['category'] ?? '').toString().toLowerCase();
        return v.contains(q) || d.contains(q) || c.contains(q);
      }
      return true;
    }).toList();

    final totalSpend = filtered.fold<double>(
      0.0,
      (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0.0),
    );

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Expenses & Payouts',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadExpenses,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ElevatedButton.icon(
              onPressed: _openAddExpenseSheet,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Add'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Filtered Expenses (${filtered.length})',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: context.mutedTextColor,
                              ),
                            ),
                            Text(
                              _currency.format(totalSpend),
                              style: GoogleFonts.poppins(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: AppColors.destructive,
                              ),
                            ),
                          ],
                        ),
                        const Icon(
                          LucideIcons.receipt,
                          size: 26,
                          color: AppColors.destructive,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: const InputDecoration(
                hintText: 'Search vendor, category, notes...',
                prefixIcon: Icon(LucideIcons.search, size: 17),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final c = _categories[idx];
                final sel = _selectedCategory == c;
                return ChoiceChip(
                  label: Text(c),
                  selected: sel,
                  onSelected: (_) => setState(() => _selectedCategory = c),
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: sel ? Colors.white : context.textColor,
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No expenses recorded.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: context.mutedTextColor,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final e = filtered[idx];
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.cardColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e['vendor_name']?.toString().isNotEmpty == true
                                            ? '${e['category']} • ${e['vendor_name']}'
                                            : (e['category']?.toString() ?? 'Expense'),
                                        style: GoogleFonts.poppins(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: context.textColor,
                                        ),
                                      ),
                                      Text(
                                        '${e['expense_date'] ?? ''} • ${(e['payment_method'] ?? 'cash').toString().toUpperCase()}'
                                        '${e['description'] != null ? ' • ${e['description']}' : ''}',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: context.mutedTextColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  _currency.format(e['amount'] ?? 0),
                                  style: GoogleFonts.poppins(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.destructive,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
