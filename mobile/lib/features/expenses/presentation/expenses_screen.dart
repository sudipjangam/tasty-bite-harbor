import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart';
import '../data/expense_models.dart';
import '../data/expense_service.dart';
import 'widgets/expense_forms_and_imports.dart';
import 'widgets/expense_tabs.dart';

class ExpensesScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialExpenses;
  final List<Map<String, dynamic>>? initialInventoryTxns;
  final List<ExpenseCategoryInfo>? initialCustomCategories;
  final double? initialMonthlyBudget;
  final DateTime? clockNow;

  const ExpensesScreen({
    super.key,
    this.initialExpenses,
    this.initialInventoryTxns,
    this.initialCustomCategories,
    this.initialMonthlyBudget,
    this.clockNow,
  });

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _service = ExpenseService();

  int _activeTab = 0; // 0: Overview, 1: Expenses, 2: Analytics, 3: Wastage
  bool _loading = false;
  List<Map<String, dynamic>> _expenses = [];
  List<ExpenseCategoryInfo> _customCategories = [];
  List<Map<String, dynamic>> _inventoryTxns = [];
  List<String> _vendorSuggestions = [];
  double? _configuredMonthlyBudget;

  // Ledger filters & sort
  String _searchQuery = '';
  String _selectedCategory = 'all';
  String _dateRange = '30';
  String _sortBy = 'newest';
  int _wastageMonthOffset = 0;

  RealtimeChannel? _channel;
  Timer? _rtDebounce;
  String? _loadedRestaurantId;

  @override
  void initState() {
    super.initState();
    AccessController().addListener(_handleAccessChange);
    if (widget.initialExpenses != null) {
      _expenses = List<Map<String, dynamic>>.from(widget.initialExpenses!);
      _inventoryTxns = List<Map<String, dynamic>>.from(
        widget.initialInventoryTxns ?? const [],
      );
      _customCategories = List<ExpenseCategoryInfo>.from(
        widget.initialCustomCategories ?? const [],
      );
      _configuredMonthlyBudget = widget.initialMonthlyBudget;
      _collectVendors();
    } else {
      _loadedRestaurantId = AccessController().restaurantId;
      _loadBundle();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    AccessController().removeListener(_handleAccessChange);
    _rtDebounce?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }

  void _handleAccessChange() {
    if (widget.initialExpenses != null) return;
    final rid = AccessController().restaurantId;
    if (rid != _loadedRestaurantId) {
      _loadedRestaurantId = rid;
      _rtDebounce?.cancel();
      _channel?.unsubscribe();
      _channel = null;
      setState(() {
        _expenses = [];
        _customCategories = [];
        _inventoryTxns = [];
        _vendorSuggestions = [];
        _configuredMonthlyBudget = null;
        _selectedCategory = 'all';
      });
      _loadBundle();
      _subscribeRealtime();
    }
  }

  void _collectVendors() {
    final set = <String>{};
    for (final e in _expenses) {
      final v = (e['vendor_name'] ?? '').toString().trim();
      if (v.isNotEmpty) set.add(v);
    }
    _vendorSuggestions = set.toList()..sort();
  }

  void _scheduleRealtimeRefresh() {
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _loadBundle(silent: true);
    });
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('expenses_hub_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'expenses',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'expense_categories',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'inventory_transactions',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[ExpensesScreen] Realtime note: $e');
    }
  }

  Future<void> _loadBundle({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);
    final bundle = await _service.loadBundle(rid);
    if (!mounted || AccessController().restaurantId != rid) return;
    setState(() {
      _expenses = bundle.expenses;
      _customCategories = bundle.customCategories;
      _inventoryTxns = bundle.inventoryTxns;
      _vendorSuggestions = bundle.vendorSuggestions;
      _configuredMonthlyBudget = bundle.configuredMonthlyBudget;
      _loading = false;
    });
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : SwadeshiFinColors.navy,
        content: Text(msg),
      ),
    );
  }

  List<Map<String, dynamic>> _filteredExpenses() {
    final now = widget.clockNow ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final minDate = _dateRange == 'all'
        ? null
        : today.subtract(Duration(days: (int.tryParse(_dateRange) ?? 30) - 1));
    final q = _searchQuery.trim().toLowerCase();

    final list = _expenses.where((e) {
      final cat = normalizeExpenseCategory(e['category']);
      if (_selectedCategory != 'all' && cat != _selectedCategory) return false;
      if (minDate != null) {
        final dt = parseExpenseDate(e['expense_date'] ?? e['created_at']);
        if (dt == null) return false;
        final day = DateTime(dt.year, dt.month, dt.day);
        if (day.isBefore(minDate) || day.isAfter(today)) {
          return false;
        }
      }
      if (q.isNotEmpty) {
        final vendor = (e['vendor_name'] ?? '').toString().toLowerCase();
        final desc = (e['description'] ?? '').toString().toLowerCase();
        final sub = (e['subcategory'] ?? '').toString().toLowerCase();
        final label = resolveExpenseCategory(
          e['category'],
          customCategories: _customCategories,
        ).label.toLowerCase();
        return vendor.contains(q) ||
            desc.contains(q) ||
            sub.contains(q) ||
            cat.contains(q) ||
            label.contains(q);
      }
      return true;
    }).toList();

    list.sort((a, b) {
      if (_sortBy == 'highest') {
        return asExpenseDouble(b['amount']).compareTo(asExpenseDouble(a['amount']));
      }
      if (_sortBy == 'lowest') {
        return asExpenseDouble(a['amount']).compareTo(asExpenseDouble(b['amount']));
      }
      final da = parseExpenseDate(a['expense_date'] ?? a['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final db = parseExpenseDate(b['expense_date'] ?? b['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });
    return list;
  }

  void _openAddEditSheet({
    Map<String, dynamic>? initial,
    bool isEdit = false,
  }) {
    final rid = AccessController().restaurantId ?? '';
    AddEditExpenseSheet.show(
      context,
      restaurantId: rid,
      service: _service,
      customCategories: _customCategories,
      vendorSuggestions: _vendorSuggestions,
      initialExpense: initial,
      isEdit: isEdit,
      onCategoryCreated: (cat) {
        if (!mounted || AccessController().restaurantId != rid) return;
        setState(() => _customCategories = [..._customCategories, cat]);
        _toast('Added category "${cat.label}"');
      },
      onSaved: (row, queued, wasEdit) {
        if (!mounted || AccessController().restaurantId != rid) return;
        setState(() {
          if (wasEdit) {
            final idx = _expenses.indexWhere((e) => e['id'] == row['id']);
            if (idx >= 0) {
              _expenses[idx] = row;
            } else {
              _expenses.insert(0, row);
            }
          } else {
            _expenses.insert(0, row);
          }
          _collectVendors();
        });
        _toast(
          queued
              ? 'Saved offline — will sync when online'
              : (wasEdit ? 'Expense updated' : 'Expense recorded'),
        );
      },
    );
  }

  void _openImportInventory() {
    final rid = AccessController().restaurantId ?? '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ImportInventoryExpensesSheet(
        restaurantId: rid,
        service: _service,
        inventoryTxns: _inventoryTxns,
        existingExpenses: _expenses,
        onImported: (rows) {
          if (!mounted || AccessController().restaurantId != rid) return;
          setState(() {
            final existingIds =
                _expenses.map((e) => (e['id'] ?? '').toString()).toSet();
            final fresh = rows
                .where((r) => !existingIds.contains((r['id'] ?? '').toString()))
                .toList();
            _expenses = [...fresh, ..._expenses];
          });
          _toast('Imported ${rows.length} inventory expense ${rows.length == 1 ? 'entry' : 'entries'}');
        },
      ),
    );
  }

  void _openImportSalaries() {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) {
      _toast('No active restaurant selected.', isError: true);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ImportStaffSalariesSheet(
        restaurantId: rid,
        service: _service,
        existingExpenses: _expenses,
        onImported: (row) {
          if (!mounted || AccessController().restaurantId != rid) return;
          setState(() => _expenses.insert(0, row));
          _toast('Staff salaries imported');
        },
      ),
    );
  }

  Future<void> _confirmDelete(Map<String, dynamic> expense) async {
    final id = (expense['id'] ?? '').toString();
    if (id.isEmpty) return;
    final rid = _loadedRestaurantId ?? AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Delete Expense?'),
        content: Text(
          'Remove ${fmtInr(asExpenseDouble(expense['amount']))} (${resolveExpenseCategory(expense['category'], customCategories: _customCategories).label})? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: SwadeshiFinColors.rose,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted || AccessController().restaurantId != rid) return;
    final queued = await _service.deleteExpense(restaurantId: rid, id: id);
    if (!mounted || AccessController().restaurantId != rid) return;
    setState(() => _expenses.removeWhere((e) => e['id'] == id));
    _toast(queued ? 'Deleted offline — will sync' : 'Expense deleted');
  }

  Future<void> _copyCsv(List<Map<String, dynamic>> rows) async {
    final buf = StringBuffer()
      ..writeln('Date,Category,Subcategory,Vendor,Payment Method,Status,Recurring,Amount,Description');
    for (final e in rows) {
      final cat = resolveExpenseCategory(
        e['category'],
        customCategories: _customCategories,
      ).label;
      buf.writeln([
        escapeCsvCell(e['expense_date']),
        escapeCsvCell(cat),
        escapeCsvCell(e['subcategory']),
        escapeCsvCell(e['vendor_name']),
        escapeCsvCell(paymentMethodLabel(e['payment_method'])),
        escapeCsvCell(e['status'] ?? 'paid'),
        escapeCsvCell(e['is_recurring'] == true ? (e['recurring_frequency'] ?? 'yes') : 'no'),
        asExpenseDouble(e['amount']).toStringAsFixed(2),
        escapeCsvCell(e['description']),
      ].join(','));
    }
    try {
      await Clipboard.setData(ClipboardData(text: buf.toString()));
      _toast('Copied ${rows.length} expenses as CSV');
    } catch (e) {
      _toast('Copy failed: $e', isError: true);
    }
  }

  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Expense Management Guide'),
        content: const Text(
          '• Overview tracks This Month, Last 30 Days, FIFO inventory usage, wastage cost, budget usage & smart alerts.\n'
          '• Expenses supports custom categories, recurring bill reminders (1-tap Log), receipt photos, CSV export & offline saving.\n'
          '• Import Inventory & Salaries match Web FIFO / leave-clipped payroll math.\n'
          '• Wastage tracks spoilage by item, category & daily trend.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = computeExpenseSummary(
      _expenses,
      inventoryTxns: _inventoryTxns,
      customCategories: _customCategories,
      configuredMonthlyBudget: _configuredMonthlyBudget,
      now: widget.clockNow,
    );
    final analytics = computeExpenseAnalytics(
      _expenses,
      customCategories: _customCategories,
      now: widget.clockNow,
    );
    final wastage = computeWastageSummary(
      _inventoryTxns,
      monthOffset: _wastageMonthOffset,
      now: widget.clockNow,
    );
    final filtered = _filteredExpenses();

    const tabs = [
      (label: 'Overview', icon: LucideIcons.layoutDashboard),
      (label: 'Expenses', icon: LucideIcons.list),
      (label: 'Analytics', icon: LucideIcons.barChart3),
      (label: 'Wastage', icon: LucideIcons.trash2),
    ];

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
                color: SwadeshiFinColors.emerald.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.inter(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: SwadeshiFinColors.emerald,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Help',
            onPressed: _showHelpDialog,
            icon: const Icon(LucideIcons.helpCircle, size: 19),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: widget.initialExpenses != null ? null : _loadBundle,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
      ),
      floatingActionButton: (_activeTab == 0 || _activeTab == 1)
          ? FloatingActionButton.extended(
              onPressed: () => _openAddEditSheet(),
              backgroundColor: SwadeshiFinColors.orangeDeep,
              foregroundColor: Colors.white,
              icon: const Icon(LucideIcons.plus, size: 18),
              label: Text(
                'Add Expense',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700),
              ),
            )
          : null,
      body: Column(
        children: [
          const OfflineStatusBanner(),
          // 4-Tab Swadeshi Bar (all 4 tabs visible directly at 360px, zero scroll)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: context.cardColor,
              border: Border(bottom: BorderSide(color: context.borderColor)),
            ),
            child: Row(
              children: List.generate(tabs.length, (i) {
                final t = tabs[i];
                final selected = _activeTab == i;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i < tabs.length - 1 ? 5 : 0),
                    child: InkWell(
                      onTap: () => setState(() => _activeTab = i),
                      borderRadius: BorderRadius.circular(11),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          gradient: selected
                              ? SwadeshiFinColors.navyGradient
                              : null,
                          color: selected
                              ? null
                              : context.surfaceMutedColor.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: selected
                                ? SwadeshiFinColors.navy
                                : context.borderColor,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  t.icon,
                                  size: 14,
                                  color: selected
                                      ? Colors.white
                                      : context.mutedTextColor,
                                ),
                                if (i == 1 && summary.dueRecurring.isNotEmpty)
                                  Positioned(
                                    right: -8,
                                    top: -5,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: SwadeshiFinColors.orange,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '${summary.dueRecurring.length}',
                                        style: GoogleFonts.inter(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              t.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: selected ? Colors.white : context.textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          Expanded(
            child: _loading && _expenses.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: widget.initialExpenses != null
                        ? () async {}
                        : _loadBundle,
                    child: IndexedStack(
                      index: _activeTab,
                      children: [
                        ExpenseOverviewTab(
                          summary: summary,
                          recentExpenses: _expenses,
                          customCategories: _customCategories,
                          onTapExpense: (e) => _openAddEditSheet(
                            initial: e,
                            isEdit: true,
                          ),
                          onOpenLedger: () => setState(() => _activeTab = 1),
                          onOpenAdd: () => _openAddEditSheet(),
                        ),
                        ExpenseLedgerTab(
                          expenses: filtered,
                          dueRecurring: summary.dueRecurring,
                          customCategories: _customCategories,
                          searchQuery: _searchQuery,
                          selectedCategory: _selectedCategory,
                          dateRange: _dateRange,
                          sortBy: _sortBy,
                          onSearchChanged: (v) => setState(() => _searchQuery = v),
                          onCategoryChanged: (v) =>
                              setState(() => _selectedCategory = v),
                          onDateRangeChanged: (v) => setState(() => _dateRange = v),
                          onSortChanged: (v) => setState(() => _sortBy = v),
                          onAddExpense: () => _openAddEditSheet(),
                          onImportInventory: _openImportInventory,
                          onImportSalaries: _openImportSalaries,
                          onCopyCsv: () => _copyCsv(filtered),
                          onLogRecurring: (re) => _openAddEditSheet(
                            initial: re,
                            isEdit: false,
                          ),
                          onEdit: (e) => _openAddEditSheet(
                            initial: e,
                            isEdit: true,
                          ),
                          onDuplicate: (e) => _openAddEditSheet(
                            initial: e,
                            isEdit: false,
                          ),
                          onDelete: _confirmDelete,
                        ),
                        ExpenseAnalyticsTab(
                          analytics: analytics,
                          activeCategoryCount: summary.activeCategoriesCount,
                        ),
                        ExpenseWastageTab(
                          wastage: wastage,
                          monthOffset: _wastageMonthOffset,
                          onMonthOffsetChanged: (v) =>
                              setState(() => _wastageMonthOffset = v),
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
