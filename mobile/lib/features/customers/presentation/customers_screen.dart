import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';
import '../models/customer_model.dart';

class CustomersScreen extends StatefulWidget {
  final List<CustomerModel>? initialCustomers;

  const CustomersScreen({super.key, this.initialCustomers});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  static const _uuid = Uuid();
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  final TextEditingController _searchController = TextEditingController();

  List<CustomerModel> _customers = [];
  List<LoyaltyTransactionModel> _transactions = [];
  CustomerModel? _selectedCustomer;
  String _searchQuery = '';
  String _segment = 'All'; // All, Loyalty, VIP, High Value
  bool _loading = false;
  bool _loadingTx = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCustomers != null) {
      _customers = widget.initialCustomers!;
      if (_customers.isNotEmpty) {
        _selectedCustomer = _customers.first;
      }
    } else {
      _loadCustomers();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCustomers() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    List<Map<String, dynamic>> rows = [];
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('customers')
              .select()
              .eq('restaurant_id', rid)
              .order('created_at', ascending: false),
        );
        rows = List<Map<String, dynamic>>.from(res);
        unawaited(OfflineSyncManager().saveSnapshot('customers', rid, rows));
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[CustomersScreen] load error: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot('customers', rid);
    }
    rows = await OfflineSyncManager().mergeWithMirrors('customers', rid, rows);

    if (!mounted) return;
    final parsed = rows.map(CustomerModel.fromJson).toList();
    setState(() {
      _customers = parsed;
      if (_selectedCustomer != null) {
        final match = parsed.where((c) => c.id == _selectedCustomer!.id);
        _selectedCustomer = match.isNotEmpty
            ? match.first
            : (parsed.isNotEmpty ? parsed.first : null);
      } else if (parsed.isNotEmpty) {
        _selectedCustomer = parsed.first;
      }
      _loading = false;
    });

    if (_selectedCustomer != null) {
      _loadCustomerTransactions(_selectedCustomer!);
    }
  }

  Future<void> _loadCustomerTransactions(CustomerModel customer) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loadingTx = true);

    List<Map<String, dynamic>> rows = [];
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.client
            .from('loyalty_transactions')
            .select()
            .eq('restaurant_id', rid)
            .eq('customer_id', customer.id)
            .order('created_at', ascending: false)
            .limit(25);
        rows = List<Map<String, dynamic>>.from(res);
        await OfflineSyncManager().saveSnapshot(
          'loyalty_tx_${customer.id}',
          rid,
          rows,
        );
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[CustomersScreen] loyalty tx note: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot(
        'loyalty_tx_${customer.id}',
        rid,
      );
    }
    final mirrors = await OfflineSyncManager().loadLocalMirrors(
      'loyalty_transactions',
      rid,
    );
    final customerMirrors =
        mirrors.where((m) => m['customer_id']?.toString() == customer.id).toList();
    final combined = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      combined[r['id']?.toString() ?? _uuid.v4()] = r;
    }
    for (final m in customerMirrors) {
      combined[m['id']?.toString() ?? _uuid.v4()] = m;
    }

    final txList = combined.values.map(LoyaltyTransactionModel.fromJson).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    if (!mounted) return;
    setState(() {
      _transactions = txList;
      _loadingTx = false;
    });
  }

  List<CustomerModel> get _filteredCustomers {
    return _customers.where((c) {
      if (_segment == 'Loyalty' && !c.loyaltyEnrolled) return false;
      if (_segment == 'VIP' &&
          !c.tags.any((t) => t.toLowerCase().contains('vip'))) {
        return false;
      }
      if (_segment == 'High Value' && c.totalSpent < 2000) return false;
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final matchName = c.name.toLowerCase().contains(q);
        final matchPhone = (c.phone ?? '').toLowerCase().contains(q);
        final matchTag = c.tags.any((t) => t.toLowerCase().contains(q));
        return matchName || matchPhone || matchTag;
      }
      return true;
    }).toList();
  }

  Future<void> _openCustomerEditor({CustomerModel? existing}) async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final tagsCtrl = TextEditingController(
      text: existing?.tags.join(', ') ?? '',
    );
    var enrolled = existing?.loyaltyEnrolled ?? true;

    final saved = await showModalBottomSheet<bool>(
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
                    existing == null ? 'Add Customer' : 'Edit Customer',
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: mCtx.textColor,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone Number'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(labelText: 'Address'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tagsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tags (comma separated)',
                      hintText: 'VIP, Regular, Vegan',
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    value: enrolled,
                    onChanged: (v) => setModalState(() => enrolled = v),
                    title: const Text('Enroll in Loyalty Program'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () {
                      if (nameCtrl.text.trim().isEmpty) return;
                      Navigator.pop(mCtx, true);
                    },
                    child: Text(existing == null ? 'Create Customer' : 'Save Changes'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (saved == true && rid.isNotEmpty) {
      final tags = tagsCtrl.text
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      final payload = <String, dynamic>{
        'id': existing?.id ?? _uuid.v4(),
        'restaurant_id': rid,
        'name': nameCtrl.text.trim(),
        'phone': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
        'email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
        'address': addressCtrl.text.trim().isEmpty ? null : addressCtrl.text.trim(),
        'tags': tags,
        'loyalty_enrolled': enrolled,
        if (existing == null) 'created_at': DateTime.now().toUtc().toIso8601String(),
      };

      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          if (existing == null) {
            await SupabaseConfig.client.from('customers').insert(payload);
          } else {
            final fields = Map<String, dynamic>.from(payload)..remove('id');
            await SupabaseConfig.client
                .from('customers')
                .update(fields)
                .eq('id', existing.id);
          }
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[CustomersScreen] save error -> queue: $e');
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }

      await OfflineSyncManager().upsertLocalMirror('customers', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'customer',
          operation: existing == null ? 'upsert' : 'update',
          payload: payload,
        );
      }

      if (mounted) {
        final model = CustomerModel.fromJson({
          ...?existing?.toJson(),
          ...payload,
        });
        setState(() {
          final idx = _customers.indexWhere((c) => c.id == model.id);
          if (idx >= 0) {
            _customers[idx] = model;
          } else {
            _customers.insert(0, model);
          }
          _selectedCustomer = model;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queued
                  ? 'Customer saved locally & queued for sync'
                  : 'Customer saved',
            ),
            backgroundColor: queued ? AppColors.warning : AppColors.success,
          ),
        );
      }
    }

    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    addressCtrl.dispose();
    tagsCtrl.dispose();
  }

  Future<void> _openAdjustPointsDialog(CustomerModel customer) async {
    final rid = AccessController().restaurantId ?? '';
    final ptsCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var isAdd = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: Text('Loyalty Points • ${customer.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('+ Add Points')),
                  ButtonSegment(value: false, label: Text('- Redeem')),
                ],
                selected: {isAdd},
                onSelectionChanged: (s) => setModalState(() => isAdd = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ptsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Points'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'e.g. Birthday bonus, Bill discount',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if ((int.tryParse(ptsCtrl.text.trim()) ?? 0) <= 0) return;
                Navigator.pop(dCtx, true);
              },
              child: const Text('Update Points'),
            ),
          ],
        ),
      ),
    );

    final pts = int.tryParse(ptsCtrl.text.trim()) ?? 0;
    final note = noteCtrl.text.trim();
    ptsCtrl.dispose();
    noteCtrl.dispose();

    if (confirmed != true || pts <= 0 || rid.isEmpty) return;

    final delta = isAdd ? pts : -pts;
    final newBalance = (customer.loyaltyPoints + delta).clamp(0, 1000000);
    final txPayload = <String, dynamic>{
      'id': _uuid.v4(),
      'customer_id': customer.id,
      'restaurant_id': rid,
      'points': delta,
      'transaction_type': isAdd ? 'earned' : 'redeemed',
      'source': 'manual',
      if (note.isNotEmpty) 'notes': note,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

    final custUpdate = <String, dynamic>{
      'id': customer.id,
      'restaurant_id': rid,
      'loyalty_points': newBalance,
      'loyalty_enrolled': true,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('customers')
            .update({'loyalty_points': newBalance, 'loyalty_enrolled': true})
            .eq('id', customer.id);
        await SupabaseConfig.client
            .from('loyalty_transactions')
            .insert(txPayload);
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[CustomersScreen] loyalty adjust error -> queue: $e');
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager().upsertLocalMirror('customers', rid, custUpdate);
    await OfflineSyncManager().upsertLocalMirror(
      'loyalty_transactions',
      rid,
      txPayload,
    );
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'customer',
        operation: 'update',
        payload: custUpdate,
      );
      await OfflineSyncManager().enqueueWrite(
        type: 'loyalty_transaction',
        operation: 'upsert',
        payload: txPayload,
      );
    }

    if (!mounted) return;
    final updated = customer.copyWith(
      loyaltyPoints: newBalance,
      loyaltyEnrolled: true,
    );
    setState(() {
      final idx = _customers.indexWhere((c) => c.id == updated.id);
      if (idx >= 0) _customers[idx] = updated;
      _selectedCustomer = updated;
      _transactions.insert(0, LoyaltyTransactionModel.fromJson(txPayload));
    });
  }

  void _openMobileCustomerDetail(CustomerModel customer) {
    setState(() => _selectedCustomer = customer);
    _loadCustomerTransactions(customer);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.88,
        child: Container(
          decoration: BoxDecoration(
            color: context.bgColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _CustomerDetailPanel(
              customer: customer,
              currency: _currency,
              transactions: _transactions,
              loadingTx: _loadingTx,
              onEdit: () {
                Navigator.pop(context);
                _openCustomerEditor(existing: customer);
              },
              onAdjustPoints: () {
                Navigator.pop(context);
                _openAdjustPointsDialog(customer);
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = ResponsiveBreakpoints.isWidePos(MediaQuery.sizeOf(context).width);
    final filtered = _filteredCustomers;
    final totalLoyaltyPts =
        _customers.fold<int>(0, (sum, c) => sum + c.loyaltyPoints);
    final enrolledCount = _customers.where((c) => c.loyaltyEnrolled).length;

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Text(
          'Customers & CRM',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadCustomers,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ElevatedButton.icon(
              onPressed: () => _openCustomerEditor(),
              icon: const Icon(LucideIcons.userPlus, size: 16),
              label: const Text('Add'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                _MiniStatCard(
                  label: 'Customers',
                  value: '${_customers.length}',
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                _MiniStatCard(
                  label: 'Loyalty Enrolled',
                  value: '$enrolledCount',
                  color: AppColors.info,
                ),
                const SizedBox(width: 8),
                _MiniStatCard(
                  label: 'Active Points',
                  value: '$totalLoyaltyPts',
                  color: AppColors.success,
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                        child: Column(
                          children: [
                            TextField(
                              controller: _searchController,
                              onChanged: (v) => setState(() => _searchQuery = v),
                              decoration: InputDecoration(
                                hintText: 'Search name, phone or tag...',
                                prefixIcon: const Icon(LucideIcons.search, size: 17),
                                isDense: true,
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(LucideIcons.x, size: 16),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() => _searchQuery = '');
                                        },
                                      )
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 32,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: ['All', 'Loyalty', 'VIP', 'High Value']
                                    .map((seg) {
                                  final sel = _segment == seg;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(seg),
                                      selected: sel,
                                      onSelected: (_) =>
                                          setState(() => _segment = seg),
                                      selectedColor: AppColors.primary,
                                      labelStyle: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: sel ? Colors.white : context.textColor,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: _loading
                            ? const Center(child: CircularProgressIndicator())
                            : filtered.isEmpty
                                ? Center(
                                    child: Text(
                                      'No customers found.',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        color: context.mutedTextColor,
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                                    itemCount: filtered.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, idx) {
                                      final c = filtered[idx];
                                      final selected = _selectedCustomer?.id == c.id;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () {
                                          if (isWide) {
                                            setState(() => _selectedCustomer = c);
                                            _loadCustomerTransactions(c);
                                          } else {
                                            _openMobileCustomerDetail(c);
                                          }
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: selected && isWide
                                                ? AppColors.primary.withValues(alpha: 0.08)
                                                : context.cardColor,
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(
                                              color: selected && isWide
                                                  ? AppColors.primary
                                                  : context.borderColor,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              CircleAvatar(
                                                backgroundColor:
                                                    AppColors.primary.withValues(alpha: 0.14),
                                                child: Text(
                                                  c.name.isNotEmpty
                                                      ? c.name[0].toUpperCase()
                                                      : 'C',
                                                  style: GoogleFonts.poppins(
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      c.name,
                                                      style: GoogleFonts.poppins(
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.w600,
                                                        color: context.textColor,
                                                      ),
                                                    ),
                                                    Text(
                                                      '${c.phone ?? 'No phone'} • ${c.visitCount} visits',
                                                      style: GoogleFonts.inter(
                                                        fontSize: 12,
                                                        color: context.mutedTextColor,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: [
                                                  Text(
                                                    _currency.format(c.totalSpent),
                                                    style: GoogleFonts.inter(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w700,
                                                      color: context.textColor,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${c.loyaltyPoints} pts',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: AppColors.success,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                      ),
                    ],
                  ),
                ),
                if (isWide)
                  Expanded(
                    flex: 3,
                    child: Container(
                      height: double.infinity,
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: context.borderColor)),
                      ),
                      child: _selectedCustomer == null
                          ? Center(
                              child: Text(
                                'Select a customer to view CRM profile',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: _CustomerDetailPanel(
                                customer: _selectedCustomer!,
                                currency: _currency,
                                transactions: _transactions,
                                loadingTx: _loadingTx,
                                onEdit: () => _openCustomerEditor(
                                  existing: _selectedCustomer,
                                ),
                                onAdjustPoints: () =>
                                    _openAdjustPointsDialog(_selectedCustomer!),
                              ),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MiniStatCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11,
                color: context.mutedTextColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerDetailPanel extends StatelessWidget {
  final CustomerModel customer;
  final NumberFormat currency;
  final List<LoyaltyTransactionModel> transactions;
  final bool loadingTx;
  final VoidCallback onEdit;
  final VoidCallback onAdjustPoints;

  const _CustomerDetailPanel({
    required this.customer,
    required this.currency,
    required this.transactions,
    required this.loadingTx,
    required this.onEdit,
    required this.onAdjustPoints,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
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
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                    child: Text(
                      customer.name.isNotEmpty ? customer.name[0].toUpperCase() : 'C',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customer.name,
                          style: GoogleFonts.poppins(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        if (customer.phone != null)
                          Text(
                            customer.phone!,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: context.mutedTextColor,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit',
                    onPressed: onEdit,
                    icon: const Icon(LucideIcons.edit3, size: 18),
                  ),
                ],
              ),
              if (customer.tags.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: customer.tags
                      .map(
                        (t) => Chip(
                          label: Text(t),
                          visualDensity: VisualDensity.compact,
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  _MiniStatCard(
                    label: 'Total Spent',
                    value: currency.format(customer.totalSpent),
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  _MiniStatCard(
                    label: 'Visits',
                    value: '${customer.visitCount}',
                    color: AppColors.info,
                  ),
                  const SizedBox(width: 8),
                  _MiniStatCard(
                    label: 'Loyalty Pts',
                    value: '${customer.loyaltyPoints}',
                    color: AppColors.success,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: onAdjustPoints,
                  icon: const Icon(LucideIcons.award, size: 17),
                  label: const Text('Adjust Loyalty Points'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Loyalty Activity',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              if (loadingTx)
                const Center(child: CircularProgressIndicator())
              else if (transactions.isEmpty)
                Text(
                  'No loyalty transactions recorded yet.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: context.mutedTextColor,
                  ),
                )
              else
                ...transactions.map((tx) {
                  final positive = tx.points >= 0;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: (positive ? AppColors.success : AppColors.warning)
                          .withValues(alpha: 0.14),
                      child: Icon(
                        positive ? LucideIcons.arrowUpRight : LucideIcons.arrowDownLeft,
                        size: 15,
                        color: positive ? AppColors.success : AppColors.warning,
                      ),
                    ),
                    title: Text(
                      tx.notes?.isNotEmpty == true
                          ? tx.notes!
                          : tx.transactionType.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    subtitle: Text(
                      DateFormat('dd MMM yyyy, hh:mm a').format(tx.createdAt.toLocal()),
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                    trailing: Text(
                      '${positive ? '+' : ''}${tx.points} pts',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: positive ? AppColors.success : AppColors.warning,
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}
