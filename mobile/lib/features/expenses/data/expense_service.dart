import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import 'expense_models.dart';

class ExpenseBundle {
  final List<Map<String, dynamic>> expenses;
  final List<ExpenseCategoryInfo> customCategories;
  final List<Map<String, dynamic>> inventoryTxns;
  final List<String> vendorSuggestions;
  final double? configuredMonthlyBudget;

  const ExpenseBundle({
    required this.expenses,
    required this.customCategories,
    required this.inventoryTxns,
    required this.vendorSuggestions,
    this.configuredMonthlyBudget,
  });
}

class ExpenseService {
  static const _uuid = Uuid();

  Future<List<Map<String, dynamic>>> _fetchAllExpenses(
    String restaurantId,
  ) async {
    const pageSize = 1000;
    const maxPages = 200;
    final all = <Map<String, dynamic>>[];
    int page = 0;
    while (true) {
      if (page >= maxPages) {
        throw StateError(
          'Too many expense records to load (>$maxPages pages). Narrow the range.',
        );
      }
      final from = page * pageSize;
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('expenses')
            .select()
            .eq('restaurant_id', restaurantId)
            .order('expense_date', ascending: false)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1),
      );
      final batch = List<Map<String, dynamic>>.from(res);
      all.addAll(batch);
      if (batch.length < pageSize) break;
      page++;
    }
    return all;
  }

  Future<List<Map<String, dynamic>>> _fetchAllInventoryTxns(
    String restaurantId,
    String sinceIso,
  ) async {
    const pageSize = 1000;
    const maxPages = 200;
    final all = <Map<String, dynamic>>[];
    int page = 0;
    while (true) {
      if (page >= maxPages) {
        throw StateError(
          'Too many inventory transactions to load (>$maxPages pages). Narrow the date range.',
        );
      }
      final from = page * pageSize;
      final res = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('inventory_transactions')
            .select(
              'inventory_item_id, transaction_type, quantity_change, total_cost, created_at, inventory_items!inner(name, unit, category)',
            )
            .eq('restaurant_id', restaurantId)
            .inFilter('transaction_type', ['usage', 'waste'])
            .gte('created_at', sinceIso)
            .order('created_at', ascending: false)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1),
      );
      final batch = List<Map<String, dynamic>>.from(res);
      all.addAll(batch);
      if (batch.length < pageSize) break;
      page++;
    }
    return all;
  }

  Future<ExpenseBundle> loadBundle(String restaurantId) async {
    final now = DateTime.now();
    final fourMonthsAgo = DateTime(now.year, now.month - 3, 1);
    final fourMonthsAgoIso = fourMonthsAgo.toUtc().toIso8601String();

    List<Map<String, dynamic>> expenses = [];
    List<ExpenseCategoryInfo> customCategories = [];
    List<Map<String, dynamic>> inventoryTxns = [];
    final vendors = <String>{};
    double? monthlyBudget;

    if (ConnectivityService().isOnline.value) {
      try {
        final expFuture = _fetchAllExpenses(restaurantId);
        final catFuture = SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('expense_categories')
              .select()
              .eq('restaurant_id', restaurantId)
              .order('name'),
        ).catchError((e) {
          debugPrint('[ExpenseService] expense_categories fallback: $e');
          return <Map<String, dynamic>>[];
        });
        final invTxnFuture =
            _fetchAllInventoryTxns(restaurantId, fourMonthsAgoIso).catchError(
          (e) {
            debugPrint('[ExpenseService] inventory_transactions fallback: $e');
            return <Map<String, dynamic>>[];
          },
        );
        final suppliersFuture = SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('suppliers')
              .select('name')
              .eq('restaurant_id', restaurantId)
              .limit(100),
        ).catchError((_) => <Map<String, dynamic>>[]);
        final budgetFuture = _loadActiveMonthlyBudget(restaurantId, now.year);

        final results = await Future.wait([
          expFuture,
          catFuture,
          invTxnFuture,
          suppliersFuture,
          budgetFuture,
        ]);

        expenses = List<Map<String, dynamic>>.from(results[0] as List);
        unawaited(
          OfflineSyncManager().saveSnapshot('expenses', restaurantId, expenses),
        );

        final rawCats = List<Map<String, dynamic>>.from(results[1] as List);
        customCategories = rawCats
            .map(
              (c) => ExpenseCategoryInfo(
                slug: (c['slug'] ??
                        (c['name'] ?? '')
                            .toString()
                            .toLowerCase()
                            .replaceAll(RegExp(r'\s+'), '_'))
                    .toString(),
                label: (c['name'] ?? 'Custom').toString(),
                icon: resolveExpenseCategory('custom').icon,
                color: const Color(0xFF1D4ED8),
                isCustom: true,
              ),
            )
            .toList();

        inventoryTxns = List<Map<String, dynamic>>.from(results[2] as List);
        for (final s in List<Map<String, dynamic>>.from(results[3] as List)) {
          final name = (s['name'] ?? '').toString().trim();
          if (name.isNotEmpty) vendors.add(name);
        }
        monthlyBudget = results[4] as double?;
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[ExpenseService] loadBundle online failed: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (expenses.isEmpty) {
      expenses =
          await OfflineSyncManager().loadSnapshot('expenses', restaurantId);
    }
    expenses = await OfflineSyncManager()
        .mergeWithMirrors('expenses', restaurantId, expenses);

    for (final e in expenses) {
      final v = (e['vendor_name'] ?? '').toString().trim();
      if (v.isNotEmpty) vendors.add(v);
    }
    final sortedVendors = vendors.toList()..sort();

    return ExpenseBundle(
      expenses: expenses,
      customCategories: customCategories,
      inventoryTxns: inventoryTxns,
      vendorSuggestions: sortedVendors,
      configuredMonthlyBudget: monthlyBudget,
    );
  }

  Future<double?> _loadActiveMonthlyBudget(
    String restaurantId,
    int year,
  ) async {
    try {
      final budgets = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('budgets')
            .select('id, budget_type, status')
            .eq('restaurant_id', restaurantId)
            .eq('budget_year', year)
            .eq('status', 'active')
            .limit(5),
      );
      if (budgets.isEmpty) return null;
      final ids = budgets.map((b) => b['id']?.toString() ?? '').where((s) => s.isNotEmpty).toList();
      if (ids.isEmpty) return null;
      final lines = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('budget_line_items')
            .select('budget_id, budgeted_amount')
            .inFilter('budget_id', ids),
      );
      if (lines.isEmpty) return null;
      final typeById = <String, String>{};
      for (final b in budgets) {
        final id = (b['id'] ?? '').toString();
        typeById[id] = (b['budget_type'] ?? 'monthly').toString().toLowerCase();
      }
      double monthlySum = 0.0;
      for (final line in lines) {
        final amt = asExpenseDouble(line['budgeted_amount']);
        final bType = typeById[(line['budget_id'] ?? '').toString()] ?? 'monthly';
        if (bType == 'annual' || bType == 'yearly') {
          monthlySum += amt / 12.0;
        } else if (bType == 'quarterly') {
          monthlySum += amt / 3.0;
        } else {
          monthlySum += amt;
        }
      }
      return monthlySum > 0 ? monthlySum : null;
    } catch (_) {
      return null;
    }
  }

  Future<ExpenseCategoryInfo> createCustomCategory({
    required String restaurantId,
    required String name,
    String? description,
  }) async {
    final trimmed = name.trim();
    final slug = trimmed
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final finalSlug =
        slug.isEmpty ? 'custom_${DateTime.now().millisecondsSinceEpoch}' : slug;
    await SupabaseConfig.client.from('expense_categories').insert({
      'restaurant_id': restaurantId,
      'name': trimmed,
      'slug': finalSlug,
      if (description != null && description.trim().isNotEmpty)
        'description': description.trim(),
    });
    return ExpenseCategoryInfo(
      slug: finalSlug,
      label: trimmed,
      icon: resolveExpenseCategory('custom').icon,
      color: const Color(0xFF1D4ED8),
      isCustom: true,
    );
  }

  Future<String?> uploadReceiptPhoto({
    required String restaurantId,
    required XFile file,
  }) async {
    final bytes = await file.readAsBytes();
    final ext = file.name.contains('.')
        ? file.name.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')
        : 'jpg';
    final safeExt = (ext == 'png' || ext == 'webp' || ext == 'jpeg' || ext == 'jpg')
        ? ext
        : 'jpg';
    final path = 'expense-receipts/$restaurantId/${_uuid.v4()}.$safeExt';
    await SupabaseConfig.client.storage
        .from('images')
        .uploadBinary(path, bytes);
    return SupabaseConfig.client.storage.from('images').getPublicUrl(path);
  }

  /// Inserts or updates an expense with offline mirror + write-queue fallback.
  Future<({Map<String, dynamic> row, bool queued})> saveExpense({
    required String restaurantId,
    required Map<String, dynamic> data,
    String? existingId,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final userId = SupabaseConfig.client.auth.currentUser?.id;
    final id = (existingId != null && existingId.isNotEmpty)
        ? existingId
        : _uuid.v4();
    final isEdit = existingId != null && existingId.isNotEmpty;

    final payload = <String, dynamic>{
      'id': id,
      'restaurant_id': restaurantId,
      'category': normalizeExpenseCategory(data['category']),
      'subcategory': (data['subcategory']?.toString().trim().isNotEmpty == true)
          ? data['subcategory'].toString().trim()
          : null,
      'amount': ((asExpenseDouble(data['amount']) * 100).roundToDouble()) / 100.0,
      'description': (data['description']?.toString().trim().isNotEmpty == true)
          ? data['description'].toString().trim()
          : null,
      'expense_date': data['expense_date'],
      'payment_method': normalizePaymentMethod(data['payment_method']),
      'vendor_name': (data['vendor_name']?.toString().trim().isNotEmpty == true)
          ? data['vendor_name'].toString().trim()
          : null,
      'is_recurring': data['is_recurring'] == true,
      'recurring_frequency': data['is_recurring'] == true
          ? (data['recurring_frequency']?.toString().trim().isNotEmpty == true
              ? data['recurring_frequency'].toString().trim()
              : 'monthly')
          : null,
      'status': (data['status']?.toString().trim().isNotEmpty == true)
          ? data['status'].toString().trim()
          : 'paid',
      if (data.containsKey('receipt_url')) 'receipt_url': data['receipt_url'],
      if (!isEdit && userId != null) 'created_by': userId,
      if (!isEdit) 'created_at': nowIso,
      'updated_at': nowIso,
    };

    var queued = false;
    final hasPriorPending = await OfflineSyncManager()
        .hasPendingWritesForRecords({'expense'}, {id});
    if (!hasPriorPending && ConnectivityService().isOnline.value) {
      try {
        if (isEdit) {
          final updateFields = Map<String, dynamic>.from(payload)..remove('id');
          await SupabaseConfig.client
              .from('expenses')
              .update(updateFields)
              .eq('id', id);
        } else {
          await SupabaseConfig.client.from('expenses').insert(payload);
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[ExpenseService] saveExpense online failed: $e');
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    if (queued) {
      await OfflineSyncManager().upsertLocalMirror('expenses', restaurantId, {
        ...payload,
        '_offlinePending': true,
      });
      await OfflineSyncManager().enqueueWrite(
        type: 'expense',
        operation: isEdit ? 'update' : 'upsert',
        payload: payload,
      );
    } else {
      await OfflineSyncManager().removeLocalMirror('expenses', restaurantId, id);
      await OfflineSyncManager().upsertSnapshotRow('expenses', restaurantId, payload);
    }
    return (row: {...payload, if (queued) '_offlinePending': true}, queued: queued);
  }

  Future<bool> deleteExpense({
    required String restaurantId,
    required String id,
  }) async {
    var queued = false;
    final hasPriorPending = await OfflineSyncManager()
        .hasPendingWritesForRecords({'expense'}, {id});
    if (!hasPriorPending && ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client.from('expenses').delete().eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[ExpenseService] deleteExpense online failed: $e');
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }
    if (queued) {
      await OfflineSyncManager().upsertLocalMirror('expenses', restaurantId, {
        'id': id,
        'restaurant_id': restaurantId,
        '_pendingDelete': true,
      });
      await OfflineSyncManager().removeSnapshotRow('expenses', restaurantId, id);
      await OfflineSyncManager().enqueueWrite(
        type: 'expense',
        operation: 'delete',
        payload: {'id': id, 'restaurant_id': restaurantId},
      );
    } else {
      await OfflineSyncManager().removeLocalMirror('expenses', restaurantId, id);
      await OfflineSyncManager().removeSnapshotRow('expenses', restaurantId, id);
    }
    return queued;
  }

  Future<List<Map<String, dynamic>>> fetchActiveStaff(String restaurantId) async {
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('staff')
          .select('id, first_name, last_name, position, salary, salary_type, status')
          .eq('restaurant_id', restaurantId)
          .inFilter('status', ['active', 'working'])
          .order('first_name'),
    );
    return List<Map<String, dynamic>>.from(res);
  }

  Future<List<Map<String, dynamic>>> fetchApprovedLeaves({
    required String restaurantId,
    required DateTime targetMonth,
  }) async {
    final monthStart = DateTime(targetMonth.year, targetMonth.month, 1);
    final monthEnd = DateTime(targetMonth.year, targetMonth.month + 1, 0);
    final res = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('staff_leave_requests')
          .select('id, staff_id, start_date, end_date, status')
          .eq('restaurant_id', restaurantId)
          .eq('status', 'approved')
          .lte('start_date', DateFormat('yyyy-MM-dd').format(monthEnd))
          .gte('end_date', DateFormat('yyyy-MM-dd').format(monthStart)),
    );
    return List<Map<String, dynamic>>.from(res);
  }

  Future<List<Map<String, dynamic>>> importInventoryExpenses({
    required String restaurantId,
    required InventoryImportSummary summary,
    bool skipUsage = false,
    bool skipWaste = false,
    ValueChanged<Map<String, dynamic>>? onItemSaved,
  }) async {
    final created = <Map<String, dynamic>>[];
    final dateStr = DateFormat('yyyy-MM-dd').format(summary.monthEnd);

    if (!skipUsage && summary.totalUsage > 0) {
      final usageLines = summary.usageItems
          .map((i) =>
              '[USAGE] ${i.name}: ${i.qty.toStringAsFixed(2)} ${i.unit} = ₹${i.cost.toStringAsFixed(2)}')
          .toList();
      final wasteLines = summary.wasteItems
          .map((i) =>
              '[WASTE] ${i.name}: ${i.qty.toStringAsFixed(2)} ${i.unit} = ₹${i.cost.toStringAsFixed(2)}')
          .toList();
      final desc = 'FIFO Inventory Report for ${summary.monthLabel}\n'
          'Usage: ₹${summary.totalUsage.toStringAsFixed(2)}\n'
          'Wastage: ₹${summary.totalWaste.toStringAsFixed(2)}\n'
          '${[...usageLines, ...wasteLines].join('\n')}\n'
          'Grand Total: ₹${summary.grandTotal.toStringAsFixed(2)}';
      final res = await saveExpense(
        restaurantId: restaurantId,
        data: {
          'category': 'groceries',
          'subcategory': 'Inventory Consumption (FIFO)',
          'amount': summary.totalUsage,
          'description': desc,
          'expense_date': dateStr,
          'payment_method': 'cash',
          'status': 'paid',
          'is_recurring': false,
        },
      );
      created.add(res.row);
      onItemSaved?.call(res.row);
    }

    if (!skipWaste && summary.totalWaste > 0) {
      final desc = 'Inventory Wastage for ${summary.monthLabel}\n'
          '${summary.wasteItems.map((i) => '${i.name}: ${i.qty.toStringAsFixed(2)} ${i.unit} = ₹${i.cost.toStringAsFixed(2)}').join('\n')}\n'
          'Total Wastage: ₹${summary.totalWaste.toStringAsFixed(2)}';
      final res = await saveExpense(
        restaurantId: restaurantId,
        data: {
          'category': 'groceries',
          'subcategory': 'Inventory Wastage',
          'amount': summary.totalWaste,
          'description': desc,
          'expense_date': dateStr,
          'payment_method': 'cash',
          'status': 'paid',
          'is_recurring': false,
        },
      );
      created.add(res.row);
      onItemSaved?.call(res.row);
    }
    return created;
  }

  Future<Map<String, dynamic>> importStaffSalaries({
    required String restaurantId,
    required DateTime targetMonth,
    required double totalAmount,
    required String description,
  }) async {
    final monthLabel = DateFormat('MMMM yyyy').format(targetMonth);
    final res = await saveExpense(
      restaurantId: restaurantId,
      data: {
        'category': 'staff_salary',
        'subcategory': '$monthLabel Salaries',
        'amount': totalAmount,
        'description': description,
        'expense_date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'payment_method': 'bank_transfer',
        'status': 'paid',
        'is_recurring': false,
      },
    );
    return res.row;
  }
}
