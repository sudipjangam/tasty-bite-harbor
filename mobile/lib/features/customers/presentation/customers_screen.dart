import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../models/customer_model.dart';
import 'widgets/customer_crm_sheets.dart';

class CustomersScreen extends StatefulWidget {
  final List<CustomerModel>? initialCustomers;
  final LoyaltyProgramModel? initialLoyaltyProgram;
  final List<LoyaltyTierModel>? initialTiers;

  const CustomersScreen({
    super.key,
    this.initialCustomers,
    this.initialLoyaltyProgram,
    this.initialTiers,
  });

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  static const _uuid = Uuid();
  static const int _pageSize = 25;
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  final _searchCtrl = TextEditingController();

  List<CustomerModel> _customers = [];
  List<LoyaltyTransactionModel> _transactions = [];
  List<Map<String, dynamic>> _customerOrders = [];
  List<LoyaltyTierModel> _tiers = [];
  LoyaltyProgramModel? _loyaltyProgram;
  String _restaurantSlug = '';

  CustomerModel? _selectedCustomer;
  bool _mobileDetailOpen = false;
  int _profileTab = 0; // 0=Overview, 1=Orders, 2=Points
  String _searchQuery = '';
  CustomerSortOption _sortBy = CustomerSortOption.lastVisit;
  String _tierFilter = 'All';
  String _tagFilter = kAllTagsFilterSentinel;
  double? _minSpend;
  bool _onlyPhone = false;
  bool _onlyEmail = false;
  bool _showFilters = false;
  bool _expandStats = false;
  bool _bulkMode = false;
  final Set<String> _selectedIds = {};
  int _visibleCount = _pageSize;

  bool _loading = false;
  bool _loadingTx = false;
  bool _loadingOrders = false;
  int _loadGen = 0;
  int _detailGen = 0;
  RealtimeChannel? _channel;

  bool get _hasInjected =>
      widget.initialCustomers != null ||
      widget.initialLoyaltyProgram != null ||
      widget.initialTiers != null;

  @override
  void initState() {
    super.initState();
    if (_hasInjected) {
      _customers = List<CustomerModel>.from(widget.initialCustomers ?? const []);
      _loyaltyProgram = widget.initialLoyaltyProgram;
      _tiers = List<LoyaltyTierModel>.from(widget.initialTiers ?? const []);
      if (_customers.isNotEmpty) {
        _selectedCustomer = _customers.first;
      }
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;
  bool _pendingReloadDetails = false;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  void _scheduleRealtimeReload({bool reloadDetails = false}) {
    // OR-accumulate so a trailing tier-only event never drops a pending customer detail reload.
    _pendingReloadDetails = _pendingReloadDetails || reloadDetails;
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 600), () {
      final shouldReloadDetails = _pendingReloadDetails;
      _pendingReloadDetails = false;
      if (mounted) {
        unawaited(_loadAll(silent: true, reloadDetails: shouldReloadDetails));
      }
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
          .channel('customers_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'customers',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(reloadDetails: true),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'loyalty_tiers',
            filter: filter,
            callback: (_) => _scheduleRealtimeReload(reloadDetails: false),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[CustomersScreen] realtime note: $e');
    }
  }

  Future<void> _loadAll({bool silent = false, bool reloadDetails = true}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    final gen = ++_loadGen;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> customerRows = [];
    List<Map<String, dynamic>> tierRows = [];
    LoyaltyProgramModel? program = _loyaltyProgram;
    String slug = _restaurantSlug;

    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            const pageSize = 1000;
            final all = <Map<String, dynamic>>[];
            final seenIds = <String>{};
            String? lastCreatedAt;
            String? lastId;
            while (true) {
              final res = await SupabaseConfig.runRead(() {
                var q = SupabaseConfig.client
                    .from('customers')
                    .select()
                    .eq('restaurant_id', rid);
                if (lastCreatedAt != null && lastId != null) {
                  q = q.or(
                    'created_at.lt.$lastCreatedAt,and(created_at.eq.$lastCreatedAt,id.gt.$lastId)',
                  );
                }
                return q
                    .order('created_at', ascending: false)
                    .order('id', ascending: true)
                    .limit(pageSize);
              });
              final batch = List<Map<String, dynamic>>.from(res);
              for (final row in batch) {
                final id = row['id']?.toString() ?? '';
                if (id.isNotEmpty && !seenIds.add(id)) continue;
                all.add(row);
              }
              if (batch.length < pageSize) break;
              lastCreatedAt = batch.last['created_at']?.toString();
              lastId = batch.last['id']?.toString();
              if (lastCreatedAt == null || lastId == null) break;
            }
            customerRows = all;
            unawaited(OfflineSyncManager().saveSnapshot('customers', rid, customerRows));
            ConnectivityService().reportNetworkSuccess();
          } catch (e) {
            debugPrint('[CustomersScreen] load error: $e');
            ConnectivityService().reportNetworkFailure();
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('loyalty_tiers')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('display_order'),
            );
            tierRows = List<Map<String, dynamic>>.from(res);
            unawaited(OfflineSyncManager().saveSnapshot('loyalty_tiers', rid, tierRows));
          } catch (_) {}
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('loyalty_programs')
                  .select()
                  .eq('restaurant_id', rid)
                  .maybeSingle(),
            );
            if (res != null) {
              program = LoyaltyProgramModel.fromJson(res);
            }
          } catch (_) {}
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('restaurants')
                  .select('slug')
                  .eq('id', rid)
                  .maybeSingle(),
            );
            if (res != null && res['slug'] != null) {
              slug = res['slug'].toString();
            }
          } catch (_) {}
        }(),
      ]);
    }

    if (customerRows.isEmpty) {
      customerRows = await OfflineSyncManager().loadSnapshot('customers', rid);
    }
    customerRows = await OfflineSyncManager().mergeWithMirrors('customers', rid, customerRows);
    if (tierRows.isEmpty) {
      tierRows = await OfflineSyncManager().loadSnapshot('loyalty_tiers', rid);
    }

    if (!mounted || gen != _loadGen) return;
    final parsed = customerRows.map(CustomerModel.fromJson).toList();
    final parsedTiers = tierRows.map(LoyaltyTierModel.fromJson).toList();

    final prevSelectedId = _selectedCustomer?.id;
    setState(() {
      _memoCustomersForTags = null;
      _customers = parsed;
      _tiers = parsedTiers;
      _loyaltyProgram = program ?? LoyaltyProgramModel(restaurantId: rid);
      _restaurantSlug = slug;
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

    final selectionChanged = prevSelectedId != _selectedCustomer?.id;
    if ((reloadDetails || selectionChanged) && _selectedCustomer != null) {
      unawaited(_loadCustomerDetails(_selectedCustomer!));
    }
  }

  Future<void> _loadCustomerDetails(CustomerModel customer) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty || _hasInjected) return;
    final dGen = ++_detailGen;
    setState(() {
      _loadingTx = true;
      _loadingOrders = true;
    });

    await Future.wait<void>([
      () async {
        List<Map<String, dynamic>> rows = [];
        if (ConnectivityService().isOnline.value) {
          try {
            final res = await SupabaseConfig.client
                .from('loyalty_transactions')
                .select()
                .eq('restaurant_id', rid)
                .eq('customer_id', customer.id)
                .order('created_at', ascending: false)
                .limit(30);
            rows = List<Map<String, dynamic>>.from(res);
            unawaited(OfflineSyncManager().saveSnapshot('loyalty_tx_${customer.id}', rid, rows));
          } catch (_) {}
        }
        if (rows.isEmpty) {
          rows = await OfflineSyncManager().loadSnapshot('loyalty_tx_${customer.id}', rid);
        }
        final mirrors = await OfflineSyncManager().loadLocalMirrors('loyalty_transactions', rid);
        final combined = <String, Map<String, dynamic>>{};
        for (final r in rows) {
          combined[r['id']?.toString() ?? _uuid.v4()] = r;
        }
        for (final m in mirrors.where((e) => e['customer_id']?.toString() == customer.id)) {
          combined[m['id']?.toString() ?? _uuid.v4()] = m;
        }
        final txList = combined.values.map(LoyaltyTransactionModel.fromJson).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        if (!mounted || _selectedCustomer?.id != customer.id || dGen != _detailGen) return;
        setState(() {
          _transactions = txList;
          _loadingTx = false;
        });
      }(),
      () async {
        List<Map<String, dynamic>> orders = [];
        if (ConnectivityService().isOnline.value && !customer.isWalkIn) {
          try {
            final phone = customer.phone?.trim() ?? '';
            final base = SupabaseConfig.client
                .from('orders')
                .select('id, total, status, payment_method, items, created_at')
                .eq('restaurant_id', rid);
            final filteredQuery = phone.isNotEmpty
                ? base.eq('customer_phone', phone)
                : base.eq('customer_name', customer.name);
            final res = await filteredQuery
                .order('created_at', ascending: false)
                .limit(20);
            orders = List<Map<String, dynamic>>.from(res);
          } catch (_) {}
        }
        if (!mounted || _selectedCustomer?.id != customer.id || dGen != _detailGen) return;
        setState(() {
          _customerOrders = orders;
          _loadingOrders = false;
        });
      }(),
    ]);
  }

  String _fmtShortInr(double n) {
    final v = n.abs();
    final sign = n < 0 ? '−' : '';
    if (v >= 100000) return '$sign₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '$sign₹${(v / 1000).toStringAsFixed(1)}k';
    return '$sign₹${v.round()}';
  }

  List<CustomerModel>? _memoCustomersForTags;
  List<String> _memoAllTags = const [kAllTagsFilterSentinel];

  List<String> get _allTags {
    if (!identical(_memoCustomersForTags, _customers)) {
      _memoCustomersForTags = _customers;
      final s = <String>{};
      for (final c in _customers) {
        s.addAll(c.tags);
      }
      _memoAllTags = [kAllTagsFilterSentinel, ...(s.toList()..sort())];
    }
    return _memoAllTags;
  }

  int get _activeFilterCount =>
      (_tierFilter != 'All' ? 1 : 0) +
      (_tagFilter != kAllTagsFilterSentinel ? 1 : 0) +
      (_minSpend != null ? 1 : 0) +
      (_onlyPhone ? 1 : 0) +
      (_onlyEmail ? 1 : 0);

  List<CustomerModel> get _filteredCustomers => filterAndSortCustomers(
        customers: _customers,
        query: _searchQuery,
        sortBy: _sortBy,
        tierFilter: _tierFilter,
        tagFilter: _tagFilter,
        minSpend: _minSpend,
        onlyPhone: _onlyPhone,
        onlyEmail: _onlyEmail,
      );

  Future<void> _openCustomerEditor({CustomerModel? existing}) async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final tagsCtrl = TextEditingController(text: existing?.tags.join(', ') ?? '');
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
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null ? 'Add Customer' : 'Edit Customer',
                    style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700, color: mCtx.textColor),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name *')),
                  const SizedBox(height: 10),
                  TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone Number')),
                  const SizedBox(height: 10),
                  TextField(controller: emailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
                  const SizedBox(height: 10),
                  TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Address')),
                  const SizedBox(height: 10),
                  TextField(controller: tagsCtrl, decoration: const InputDecoration(labelText: 'Tags (comma separated)', hintText: 'VIP, Regular')),
                  const SizedBox(height: 4),
                  SwitchListTile(
                    value: enrolled,
                    onChanged: (v) => setModalState(() => enrolled = v),
                    title: const Text('Enroll in Loyalty Program'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () {
                      if (nameCtrl.text.trim().isEmpty) return;
                      Navigator.pop(mCtx, true);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CustomerPalette.orangeDeep,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    child: Text(existing == null ? 'Create Customer' : 'Save Changes'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty && rid.isNotEmpty) {
      final tags = tagsCtrl.text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
      final id = existing?.id ?? _uuid.v4();
      final payload = <String, dynamic>{
        'id': id,
        'restaurant_id': rid,
        'name': nameCtrl.text.trim(),
        'phone': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
        'email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
        'address': addressCtrl.text.trim().isEmpty ? null : addressCtrl.text.trim(),
        'tags': tags,
        'loyalty_enrolled': enrolled,
        if (existing == null) 'loyalty_points': 0,
        if (existing == null) 'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          if (existing == null) {
            await SupabaseConfig.client.from('customers').insert(payload);
          } else {
            await SupabaseConfig.client.from('customers').update(payload).eq('id', existing.id);
          }
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[CustomersScreen] save note: $e');
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }

      final fullRow = <String, dynamic>{...?existing?.toJson(), ...payload};
      if (queued) {
        await Future.wait([
          OfflineSyncManager().upsertLocalMirror('customers', rid, fullRow),
          OfflineSyncManager().enqueueWrite(
            type: 'customer',
            operation: existing == null ? 'upsert' : 'update',
            payload: payload,
          ),
        ]);
      } else {
        await Future.wait([
          OfflineSyncManager().upsertSnapshotRow('customers', rid, fullRow),
          OfflineSyncManager().removeLocalMirror('customers', rid, id),
        ]);
      }

      if (mounted) {
        final model = CustomerModel.fromJson(fullRow);
        setState(() {
          _memoCustomersForTags = null;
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
            content: Text(queued ? 'Customer saved offline & queued' : 'Customer saved'),
            backgroundColor: queued ? AppColors.warning : CustomerPalette.emerald,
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
          title: Text('Loyalty Points · ${customer.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('+ Add')),
                  ButtonSegment(value: false, label: Text('− Redeem')),
                ],
                selected: {isAdd},
                onSelectionChanged: (s) => setModalState(() => isAdd = s.first),
              ),
              const SizedBox(height: 12),
              TextField(controller: ptsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Points')),
              const SizedBox(height: 10),
              TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Note', hintText: 'e.g. Birthday bonus')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if ((int.tryParse(ptsCtrl.text.trim()) ?? 0) <= 0) return;
                Navigator.pop(dCtx, true);
              },
              style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.orangeDeep, foregroundColor: Colors.white),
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
    final newBalance = (customer.loyaltyPoints + delta).clamp(0, 9999999);
    final txPayload = <String, dynamic>{
      'id': _uuid.v4(),
      'restaurant_id': rid,
      'customer_id': customer.id,
      'points': delta,
      'transaction_type': isAdd ? 'earn' : 'redeem',
      'source': 'manual',
      'notes': note.isEmpty ? (isAdd ? 'Manual bonus' : 'Manual redemption') : note,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    final custPatch = {'id': customer.id, 'restaurant_id': rid, 'loyalty_points': newBalance};

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await Future.wait([
          SupabaseConfig.client.from('customers').update({'loyalty_points': newBalance}).eq('id', customer.id),
          SupabaseConfig.client.from('loyalty_transactions').insert(txPayload),
        ]);
      } catch (_) {
        queued = true;
      }
    } else {
      queued = true;
    }

    final mergedCustRow = <String, dynamic>{...customer.toJson(), ...custPatch};
    if (queued) {
      await Future.wait([
        OfflineSyncManager().upsertLocalMirror('customers', rid, mergedCustRow),
        OfflineSyncManager().upsertLocalMirror('loyalty_transactions', rid, txPayload),
        OfflineSyncManager().enqueueWrite(type: 'customer', operation: 'update', payload: custPatch),
        OfflineSyncManager().enqueueWrite(type: 'loyalty_transaction', operation: 'insert', payload: txPayload),
      ]);
    } else {
      await Future.wait([
        OfflineSyncManager().upsertSnapshotRow('customers', rid, mergedCustRow),
        OfflineSyncManager().removeLocalMirror('customers', rid, customer.id),
        OfflineSyncManager().upsertSnapshotRow('loyalty_tx_${customer.id}', rid, txPayload),
        OfflineSyncManager().removeLocalMirror('loyalty_transactions', rid, txPayload['id'].toString()),
      ]);
    }

    if (!mounted) return;
    final updated = customer.copyWith(loyaltyPoints: newBalance);
    setState(() {
      _memoCustomersForTags = null;
      final idx = _customers.indexWhere((c) => c.id == updated.id);
      if (idx >= 0) _customers[idx] = updated;
      _selectedCustomer = updated;
      _transactions.insert(0, LoyaltyTransactionModel.fromJson(txPayload));
    });
  }

  Future<String?> _ensureRestaurantSlug() async {
    if (_restaurantSlug.trim().isNotEmpty) return _restaurantSlug.trim();
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return null;
    try {
      final res = await SupabaseConfig.client
          .from('restaurants')
          .select('slug, name')
          .eq('id', rid)
          .single();
      final existing = res['slug']?.toString().trim() ?? '';
      if (existing.isNotEmpty) {
        if (mounted) setState(() => _restaurantSlug = existing);
        return existing;
      }
      final name = res['name']?.toString().trim() ?? '';
      final generated = name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '-');
      if (generated.isEmpty) return null;
      await SupabaseConfig.client
          .from('restaurants')
          .update({'slug': generated})
          .eq('id', rid);
      if (mounted) setState(() => _restaurantSlug = generated);
      return generated;
    } catch (e) {
      debugPrint('[CustomersScreen] ensureSlug error: $e');
      return null;
    }
  }

  Future<bool> _saveLoyaltyProgram(LoyaltyProgramModel updated) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return false;
    try {
      Map<String, dynamic> row;
      if (updated.id != null && updated.id!.isNotEmpty) {
        row = await SupabaseConfig.client
            .from('loyalty_programs')
            .update(updated.toPayload())
            .eq('id', updated.id!)
            .select()
            .single();
      } else {
        row = await SupabaseConfig.client
            .from('loyalty_programs')
            .insert(updated.toPayload())
            .select()
            .single();
      }
      final persisted = LoyaltyProgramModel.fromJson(row);
      if (!mounted) return true;
      setState(() => _loyaltyProgram = persisted);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Loyalty settings saved!'), backgroundColor: CustomerPalette.emerald),
      );
      unawaited(_loadAll(silent: true));
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save settings: $e'), backgroundColor: CustomerPalette.rose),
      );
      return false;
    }
  }

  Future<LoyaltyTierModel?> _saveTier(LoyaltyTierModel tier) async {
    try {
      final Map<String, dynamic> row;
      if (tier.id.isNotEmpty) {
        row = await SupabaseConfig.client
            .from('loyalty_tiers')
            .update(tier.toPayload())
            .eq('id', tier.id)
            .select()
            .single();
      } else {
        row = await SupabaseConfig.client
            .from('loyalty_tiers')
            .insert(tier.toPayload())
            .select()
            .single();
      }
      final persisted = LoyaltyTierModel.fromJson(row);
      if (mounted) {
        setState(() {
          final idx = _tiers.indexWhere((t) => t.id == persisted.id);
          if (idx >= 0) {
            _tiers[idx] = persisted;
          } else {
            _tiers.add(persisted);
          }
          _tiers.sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tier saved!'), backgroundColor: CustomerPalette.emerald),
        );
        unawaited(_loadAll(silent: true));
      }
      return persisted;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save tier: $e'), backgroundColor: CustomerPalette.rose),
        );
      }
      return null;
    }
  }

  Future<bool> _deleteTier(String tierId) async {
    if (tierId.isEmpty) return false;
    final rid = AccessController().restaurantId ?? '';
    try {
      await SupabaseConfig.client.from('loyalty_tiers').delete().eq('id', tierId);
      if (rid.isNotEmpty) {
        await OfflineSyncManager().removeSnapshotRow('loyalty_tiers', rid, tierId);
      }
      if (mounted) {
        setState(() => _tiers.removeWhere((t) => t.id == tierId));
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tier deleted')));
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e'), backgroundColor: CustomerPalette.rose),
        );
      }
      return false;
    }
  }

  Future<bool> _mergePair(CustomerModel primary, CustomerModel duplicate) async {
    final rid = AccessController().restaurantId ?? '';
    final hasPending = await OfflineSyncManager().hasPendingWritesForRecords(
      const {'customer', 'loyalty_transaction'},
      {primary.id, duplicate.id},
    );
    if (hasPending) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sync pending offline changes for these customers before merging.'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
      return false;
    }

    try {
      final result = await SupabaseConfig.client.rpc(
        'merge_customers_atomic',
        params: {
          'p_primary_id': primary.id,
          'p_duplicate_id': duplicate.id,
        },
      );
      final map = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
      final rawServerCustomer = map['customer'];
      final serverCustomer = rawServerCustomer is Map
          ? Map<String, dynamic>.from(rawServerCustomer)
          : null;
      final mergedPts = (map['loyalty_points'] as num?)?.toInt() ??
          (primary.loyaltyPoints + duplicate.loyaltyPoints);
      final mergedSpend = (map['total_spent'] as num?)?.toDouble() ??
          (primary.totalSpent + duplicate.totalSpent);
      final mergedVisits = (map['visit_count'] as num?)?.toInt() ??
          (primary.visitCount + duplicate.visitCount);
      final mergedLastVisit = map['last_visit_date']?.toString() ??
          (primary.lastVisitDate == null
              ? duplicate.lastVisitDate?.toIso8601String()
              : (duplicate.lastVisitDate == null
                  ? primary.lastVisitDate?.toIso8601String()
                  : (primary.lastVisitDate!.isAfter(duplicate.lastVisitDate!)
                      ? primary.lastVisitDate!.toIso8601String()
                      : duplicate.lastVisitDate!.toIso8601String())));

      final mergedJson = serverCustomer != null
          ? <String, dynamic>{...primary.toJson(), ...serverCustomer}
          : <String, dynamic>{
              ...primary.toJson(),
              'loyalty_points': mergedPts,
              'total_spent': mergedSpend,
              'visit_count': mergedVisits,
              'last_visit_date': ?mergedLastVisit,
            };
      if (rid.isNotEmpty) {
        await Future.wait([
          OfflineSyncManager().removeSnapshotRow('customers', rid, duplicate.id),
          OfflineSyncManager().upsertSnapshotRow('customers', rid, mergedJson),
          OfflineSyncManager().removeLocalMirror('customers', rid, duplicate.id),
          OfflineSyncManager().removeLocalMirror('customers', rid, primary.id),
        ]);
      }

      if (mounted) {
        final mergedModel = CustomerModel.fromJson(mergedJson);
        setState(() {
          _memoCustomersForTags = null;
          _customers.removeWhere((c) => c.id == duplicate.id);
          final idx = _customers.indexWhere((c) => c.id == primary.id);
          if (idx >= 0) _customers[idx] = mergedModel;
          if (_selectedCustomer?.id == duplicate.id || _selectedCustomer?.id == primary.id) {
            _selectedCustomer = mergedModel;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Merged ${duplicate.name} into ${primary.name}'), backgroundColor: CustomerPalette.emerald),
        );
        unawaited(_loadAll(silent: true));
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Merge failed: $e'), backgroundColor: CustomerPalette.rose),
        );
      }
      return false;
    }
  }

  void _openSheet(Widget sheet) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => sheet,
    );
  }

  Future<void> _copyPhone(String? phone, {String prefix = ''}) async {
    if (phone == null || phone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No phone number saved for this customer')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: phone.trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$prefix${phone.trim()} copied to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    final registered = _customers.where((c) => !c.isWalkIn).toList();
    final hasWalkIn = _customers.any((c) => c.isWalkIn);
    final totalRev = _customers.fold<double>(0, (s, c) => s + c.totalSpent);
    final regRev = registered.fold<double>(0, (s, c) => s + c.totalSpent);
    final totalOrders = _customers.fold<int>(0, (s, c) => s + c.visitCount);
    final avgBill = totalOrders > 0 ? totalRev / totalOrders : 0.0;
    final loyalCount = registered.where((c) {
      final t = (c.loyaltyTier ?? '').toLowerCase();
      return t == 'gold' || t == 'platinum' || t == 'diamond' || c.loyaltyPoints >= 500;
    }).length;
    final dupCount = findDuplicatePhoneGroups(_customers).length;

    final filtered = _filteredCustomers;
    final paged = filtered.take(_visibleCount).toList();

    return PopScope(
      canPop: isWide || !_mobileDetailOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _mobileDetailOpen) {
          setState(() => _mobileDetailOpen = false);
        }
      },
      child: Scaffold(
        backgroundColor: context.bgColor,
        appBar: (!isWide && _mobileDetailOpen)
            ? null
            : AppBar(
                title: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        gradient: CustomerPalette.orangeGradient,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(LucideIcons.users, size: 16, color: Colors.white),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        'Customers & CRM',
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
                  if (!isWide)
                    TextButton(
                      onPressed: () => setState(() => _expandStats = !_expandStats),
                      style: TextButton.styleFrom(
                        foregroundColor: CustomerPalette.navy,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(_expandStats ? 'Hide' : 'Stats', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ElevatedButton.icon(
                      onPressed: () => _openCustomerEditor(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: CustomerPalette.orangeDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      ),
                      icon: const Icon(LucideIcons.plus, size: 14),
                      label: const Text('Add', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
        body: SafeArea(
          top: !isWide && _mobileDetailOpen,
          child: Column(
            children: [
              const OfflineStatusBanner(),
              if (!isWide && _mobileDetailOpen && _selectedCustomer != null)
                Expanded(child: _buildProfilePane(_selectedCustomer!, isMobileFull: true))
              else ...[
                if (isWide)
                  _buildDesktopTopBar(registered.length, hasWalkIn, totalRev, avgBill, loyalCount, dupCount)
                else
                  _buildMobileCompactTop(registered.length, hasWalkIn, regRev, totalRev, avgBill, loyalCount, dupCount),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : isWide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(flex: 5, child: _buildDirectoryPane(filtered, paged, registered.length)),
                                const VerticalDivider(width: 1),
                                Expanded(
                                  flex: 7,
                                  child: _selectedCustomer == null
                                      ? Center(child: Text('Select a customer', style: GoogleFonts.inter(color: context.mutedTextColor)))
                                      : _buildProfilePane(_selectedCustomer!, isMobileFull: false),
                                ),
                              ],
                            )
                          : _buildDirectoryPane(filtered, paged, registered.length),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileCompactTop(
    int regCount,
    bool hasWalkIn,
    double regRev,
    double totalRev,
    double avgBill,
    int loyalCount,
    int dupCount,
  ) {
    final rid = AccessController().restaurantId ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(
        children: [
          // 1 compact saturated KPI ribbon (~44px tall)
          Row(
            children: [
              _MiniKpi(label: 'Reg', value: '$regCount', gradient: CustomerPalette.heroGradient),
              const SizedBox(width: 5),
              _MiniKpi(label: 'Rev', value: _fmtShortInr(regRev), gradient: CustomerPalette.emeraldGradient),
              const SizedBox(width: 5),
              _MiniKpi(label: 'Avg', value: _fmtShortInr(avgBill), gradient: CustomerPalette.orangeGradient),
              const SizedBox(width: 5),
              _MiniKpi(label: 'Loyal', value: '$loyalCount', gradient: CustomerPalette.amberGradient),
            ],
          ),
          if (_expandStats) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(gradient: CustomerPalette.heroGradient, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      '$regCount registered${hasWalkIn ? ' · +1 walk-in' : ''}',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(gradient: CustomerPalette.emeraldGradient, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'Total ${_fmtShortInr(totalRev)}',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          // 1 compact 5-button tool bar (zero clipping on 390px)
          Row(
            children: [
              _ToolPill(
                label: 'QR',
                color: CustomerPalette.navy,
                onTap: () => _openSheet(EnrollmentQrSheet(
                  restaurantSlug: _restaurantSlug,
                  restaurantName: AccessController().restaurantName ?? 'swadeshi',
                  onEnsureSlug: _ensureRestaurantSlug,
                )),
              ),
              const SizedBox(width: 4),
              _ToolPill(
                label: 'Segments',
                color: CustomerPalette.orangeDeep,
                onTap: () => _openSheet(SmartSegmentsSheet(customers: _customers)),
              ),
              const SizedBox(width: 4),
              _ToolPill(
                label: 'Loyalty',
                color: CustomerPalette.emerald,
                onTap: () => _openSheet(LoyaltySettingsSheet(
                  initial: _loyaltyProgram ?? LoyaltyProgramModel(restaurantId: rid),
                  onSave: _saveLoyaltyProgram,
                )),
              ),
              const SizedBox(width: 4),
              _ToolPill(
                label: 'Tiers (${_tiers.length})',
                color: CustomerPalette.violet,
                onTap: () => _openSheet(ManageTiersSheet(
                  restaurantId: rid,
                  initialTiers: _tiers,
                  onSaveTier: _saveTier,
                  onDeleteTier: _deleteTier,
                )),
              ),
              const SizedBox(width: 4),
              _ToolPill(
                label: dupCount > 0 ? 'Merge ($dupCount)' : 'Merge',
                color: CustomerPalette.amber,
                onTap: () => _openSheet(MergeDuplicatesSheet(
                  customers: _customers,
                  onMerge: _mergePair,
                )),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopTopBar(
    int regCount,
    bool hasWalkIn,
    double totalRev,
    double avgBill,
    int loyalCount,
    int dupCount,
  ) {
    final rid = AccessController().restaurantId ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              _DesktopKpi(label: 'Registered', value: '$regCount', sub: hasWalkIn ? '+1 walk-in' : 'All verified', gradient: CustomerPalette.heroGradient),
              const SizedBox(width: 10),
              _DesktopKpi(label: 'Total Revenue', value: _currency.format(totalRev), sub: 'Completed bills', gradient: CustomerPalette.emeraldGradient),
              const SizedBox(width: 10),
              _DesktopKpi(label: 'Avg Order Val', value: _currency.format(avgBill), sub: 'Per visit', gradient: CustomerPalette.orangeGradient),
              const SizedBox(width: 10),
              _DesktopKpi(label: 'Loyal Users', value: '$loyalCount', sub: 'Gold+ / 500+ pts', gradient: CustomerPalette.amberGradient),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                onPressed: () => _openSheet(EnrollmentQrSheet(
                  restaurantSlug: _restaurantSlug,
                  restaurantName: AccessController().restaurantName ?? 'swadeshi',
                  onEnsureSlug: _ensureRestaurantSlug,
                )),
                style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.navy, foregroundColor: Colors.white),
                icon: const Icon(LucideIcons.qrCode, size: 14),
                label: const Text('QR Enroll', style: TextStyle(fontSize: 12)),
              ),
              ElevatedButton.icon(
                onPressed: () => _openSheet(SmartSegmentsSheet(customers: _customers)),
                style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.orangeDeep, foregroundColor: Colors.white),
                icon: const Icon(LucideIcons.layers, size: 14),
                label: const Text('Segments', style: TextStyle(fontSize: 12)),
              ),
              ElevatedButton.icon(
                onPressed: () => _openSheet(LoyaltySettingsSheet(
                  initial: _loyaltyProgram ?? LoyaltyProgramModel(restaurantId: rid),
                  onSave: _saveLoyaltyProgram,
                )),
                style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.emerald, foregroundColor: Colors.white),
                icon: const Icon(LucideIcons.settings, size: 14),
                label: const Text('Loyalty Settings', style: TextStyle(fontSize: 12)),
              ),
              ElevatedButton.icon(
                onPressed: () => _openSheet(ManageTiersSheet(
                  restaurantId: rid,
                  initialTiers: _tiers,
                  onSaveTier: _saveTier,
                  onDeleteTier: _deleteTier,
                )),
                style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.violet, foregroundColor: Colors.white),
                icon: const Icon(LucideIcons.crown, size: 14),
                label: Text('Manage Tiers (${_tiers.length})', style: const TextStyle(fontSize: 12)),
              ),
              OutlinedButton.icon(
                onPressed: () => _openSheet(MergeDuplicatesSheet(
                  customers: _customers,
                  onMerge: _mergePair,
                )),
                icon: const Icon(LucideIcons.gitMerge, size: 14),
                label: Text(dupCount > 0 ? 'Merge ($dupCount)' : 'Merge Duplicates', style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDirectoryPane(
    List<CustomerModel> filtered,
    List<CustomerModel> paged,
    int totalRegistered,
  ) {
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    return Column(
      children: [
        // Tight Search + Filter + Sort + Select bar
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            border: Border(
              top: BorderSide(color: context.borderColor),
              bottom: BorderSide(color: context.borderColor),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() {
                          _searchQuery = v;
                          _visibleCount = _pageSize;
                        }),
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          hintText: 'Search $totalRegistered customers by name / phone...',
                          prefixIcon: const Icon(LucideIcons.search, size: 15),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                          fillColor: context.cardColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 36,
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _showFilters = !_showFilters),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: (_showFilters || _activeFilterCount > 0)
                            ? CustomerPalette.navy
                            : context.cardColor,
                        foregroundColor: (_showFilters || _activeFilterCount > 0)
                            ? Colors.white
                            : context.textColor,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(LucideIcons.slidersHorizontal, size: 14),
                      label: Text(
                        _activeFilterCount > 0 ? 'Filter ($_activeFilterCount)' : 'Filter',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('SORT:', style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w800, color: context.mutedTextColor)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<CustomerSortOption>(
                        value: _sortBy,
                        isDense: true,
                        isExpanded: true,
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: context.textColor),
                        items: CustomerSortOption.values
                            .map((opt) => DropdownMenuItem(
                                  value: opt,
                                  child: Text(opt.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _sortBy = v);
                        },
                      ),
                    ),
                  ),
                  Text(
                    '${filtered.length} of ${_customers.length}',
                    style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: context.mutedTextColor),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() {
                      _bulkMode = !_bulkMode;
                      if (!_bulkMode) _selectedIds.clear();
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _bulkMode ? CustomerPalette.orangeDeep : context.cardColor,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _bulkMode ? CustomerPalette.orangeDeep : context.borderColor),
                      ),
                      child: Text(
                        _bulkMode ? 'Done (${_selectedIds.length})' : 'Select',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: _bulkMode ? Colors.white : context.textColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_showFilters) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.cardColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _tierFilter,
                              isDense: true,
                              decoration: const InputDecoration(labelText: 'Tier', isDense: true),
                              items: const ['All', 'Diamond', 'Platinum', 'Gold', 'Silver', 'Bronze', 'None']
                                  .map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontSize: 12))))
                                  .toList(),
                              onChanged: (v) => setState(() => _tierFilter = v ?? 'All'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _allTags.contains(_tagFilter) ? _tagFilter : kAllTagsFilterSentinel,
                              isDense: true,
                              decoration: const InputDecoration(labelText: 'Tag', isDense: true),
                              items: _allTags
                                  .map((t) => DropdownMenuItem(
                                        value: t,
                                        child: Text(
                                          t == kAllTagsFilterSentinel ? 'All Tags' : t,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (v) => setState(() => _tagFilter = v ?? kAllTagsFilterSentinel),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: [
                          FilterChip(
                            label: const Text('Has Phone', style: TextStyle(fontSize: 11)),
                            selected: _onlyPhone,
                            onSelected: (v) => setState(() => _onlyPhone = v),
                          ),
                          FilterChip(
                            label: const Text('Has Email', style: TextStyle(fontSize: 11)),
                            selected: _onlyEmail,
                            onSelected: (v) => setState(() => _onlyEmail = v),
                          ),
                          if (_activeFilterCount > 0)
                            ActionChip(
                              label: const Text('Clear', style: TextStyle(fontSize: 11)),
                              onPressed: () => setState(() {
                                _tierFilter = 'All';
                                _tagFilter = kAllTagsFilterSentinel;
                                _minSpend = null;
                                _onlyPhone = false;
                                _onlyEmail = false;
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        // Dense Customer Rows (6+ visible on phone)
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _loadAll(),
            child: filtered.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 60),
                      Icon(LucideIcons.users, size: 36, color: context.mutedTextColor),
                      const SizedBox(height: 10),
                      Text(
                        'No customers match',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: context.textColor),
                      ),
                    ],
                  )
                : ListView.separated(
                    itemCount: paged.length + (paged.length < filtered.length ? 1 : 0),
                    separatorBuilder: (_, _) => Divider(height: 1, color: context.borderColor),
                    itemBuilder: (context, idx) {
                      if (idx == paged.length) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: OutlinedButton(
                            onPressed: () => setState(() => _visibleCount += _pageSize),
                            child: Text('Load more (${filtered.length - paged.length} left)'),
                          ),
                        );
                      }
                      final c = paged[idx];
                      final selected = isWide && _selectedCustomer?.id == c.id;
                      final checked = _selectedIds.contains(c.id);
                      return InkWell(
                        onTap: () {
                          if (_bulkMode) {
                            setState(() {
                              if (checked) {
                                _selectedIds.remove(c.id);
                              } else {
                                _selectedIds.add(c.id);
                              }
                            });
                            return;
                          }
                          setState(() {
                            _selectedCustomer = c;
                            _profileTab = 0;
                            if (!isWide) _mobileDetailOpen = true;
                          });
                          unawaited(_loadCustomerDetails(c));
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: selected
                                ? CustomerPalette.navy.withValues(alpha: context.isDark ? 0.25 : 0.08)
                                : context.cardColor,
                            border: Border(
                              left: BorderSide(
                                width: 3.5,
                                color: selected ? CustomerPalette.orange : Colors.transparent,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              if (_bulkMode) ...[
                                Checkbox(
                                  value: checked,
                                  onChanged: (_) => setState(() {
                                    if (checked) {
                                      _selectedIds.remove(c.id);
                                    } else {
                                      _selectedIds.add(c.id);
                                    }
                                  }),
                                  visualDensity: VisualDensity.compact,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: CustomerPalette.avatarGradientFor(c.name, isWalkIn: c.isWalkIn),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  c.initials,
                                  style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            c.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.poppins(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: context.textColor,
                                            ),
                                          ),
                                        ),
                                        if (c.loyaltyTier != null && c.loyaltyTier!.isNotEmpty && c.loyaltyTier != 'None') ...[
                                          const SizedBox(width: 5),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: CustomerPalette.tierBadgeColor(c.loyaltyTier),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              c.loyaltyTier!,
                                              style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      '${c.phone?.isNotEmpty == true ? c.phone : 'Walk-in'} · ${c.loyaltyPoints} pts',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _currency.format(c.totalSpent),
                                    style: GoogleFonts.poppins(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: CustomerPalette.emerald,
                                    ),
                                  ),
                                  Text(
                                    '${c.visitCount} ${c.visitCount == 1 ? 'order' : 'orders'}',
                                    style: GoogleFonts.inter(fontSize: 10, color: context.mutedTextColor),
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
        ),
      ],
    );
  }

  Widget _buildProfilePane(CustomerModel c, {required bool isMobileFull}) {
    final avg = c.visitCount > 0 ? c.totalSpent / c.visitCount : 0.0;
    final lastVisitStr = c.lastVisitDate != null
        ? DateFormat('dd MMM yyyy').format(c.lastVisitDate!)
        : '—';

    return Column(
      children: [
        // Single unified Navy hero header (Back + Edit INSIDE on mobile!)
        Container(
          decoration: const BoxDecoration(gradient: CustomerPalette.heroGradient),
          child: Column(
            children: [
              Container(height: 4, decoration: const BoxDecoration(gradient: CustomerPalette.orangeGradient)),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (isMobileFull) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(() => _mobileDetailOpen = false),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(8)),
                              child: const Icon(LucideIcons.chevronLeft, size: 18, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: CustomerPalette.avatarGradientFor(c.name, isWalkIn: c.isWalkIn),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white38, width: 2),
                          ),
                          alignment: Alignment.center,
                          child: Text(c.initials, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                              Text(
                                '${c.phone ?? 'Walk-in'} · ${c.loyaltyPoints} pts',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(fontSize: 11, color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        if (!c.isWalkIn)
                          ElevatedButton(
                            onPressed: () => _openCustomerEditor(existing: c),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white24,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Edit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.only(top: 10),
                      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Colors.white24))),
                      child: Row(
                        children: [
                          _HeroVal(label: 'Lifetime Spend', value: _currency.format(c.totalSpent), color: Colors.white),
                          _HeroVal(label: 'Orders', value: '${c.visitCount}', color: const Color(0xFFFDBA74)),
                          _HeroVal(label: 'Avg Bill', value: _currency.format(avg), color: const Color(0xFF6EE7B7)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 3 Wrapped Profile Tabs
        Container(
          padding: const EdgeInsets.all(6),
          color: context.surfaceMutedColor,
          child: Row(
            children: [
              for (final entry in const [(0, 'Overview'), (1, 'Orders'), (2, 'Points')])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _profileTab = entry.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _profileTab == entry.$1 ? CustomerPalette.navy : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        entry.$2,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _profileTab == entry.$1 ? Colors.white : context.textColor,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Tab Body
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_profileTab == 0) ...[
                // Rich full-color gradient 2x2 stat cards
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 1.75,
                  children: [
                    _ColorStatTile(label: 'POS ORDERS', value: '${c.visitCount}', gradient: CustomerPalette.heroGradient),
                    _ColorStatTile(label: 'REWARD PTS', value: '${c.loyaltyPoints}', gradient: CustomerPalette.orangeGradient),
                    _ColorStatTile(label: 'LAST VISIT', value: lastVisitStr, gradient: CustomerPalette.emeraldGradient),
                    _ColorStatTile(label: 'TAGS', value: '${c.tags.length}', gradient: CustomerPalette.amberGradient),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: CustomerPalette.navy.withValues(alpha: context.isDark ? 0.2 : 0.07),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: CustomerPalette.navy.withValues(alpha: 0.25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Contact Information', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: context.isDark ? Colors.white : CustomerPalette.navy)),
                      const SizedBox(height: 6),
                      Text('Phone: ${c.phone ?? 'Not provided'}', style: GoogleFonts.inter(fontSize: 12, color: context.textColor)),
                      Text('Email: ${c.email ?? 'Not provided'}', style: GoogleFonts.inter(fontSize: 12, color: context.textColor)),
                      if (c.address != null && c.address!.isNotEmpty)
                        Text('Address: ${c.address}', style: GoogleFonts.inter(fontSize: 12, color: context.textColor)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: CustomerPalette.orange.withValues(alpha: context.isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: CustomerPalette.orange.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tags', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: CustomerPalette.orangeDeep)),
                      const SizedBox(height: 6),
                      c.tags.isEmpty
                          ? Text('No tags added yet', style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor))
                          : Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: c.tags
                                  .map((t) => Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                        decoration: BoxDecoration(color: CustomerPalette.orangeDeep, borderRadius: BorderRadius.circular(99)),
                                        child: Text(t, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                                      ))
                                  .toList(),
                            ),
                    ],
                  ),
                ),
              ] else if (_profileTab == 1) ...[
                if (_loadingOrders)
                  const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                else if (_customerOrders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No POS orders fetched yet.', textAlign: TextAlign.center, style: GoogleFonts.inter(color: context.mutedTextColor)),
                  )
                else
                  ..._customerOrders.map((o) {
                    final oid = (o['id']?.toString() ?? '').toUpperCase();
                    final shortId = oid.length > 8 ? oid.substring(0, 8) : oid;
                    final dt = DateTime.tryParse(o['created_at']?.toString() ?? '');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Order #$shortId', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: context.textColor)),
                                Text(
                                  dt != null ? DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal()) : '-',
                                  style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            _currency.format((o['total'] as num?)?.toDouble() ?? 0),
                            style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: CustomerPalette.emerald),
                          ),
                        ],
                      ),
                    );
                  }),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(gradient: CustomerPalette.orangeGradient, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('REWARD BALANCE', style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white70)),
                          Text('${c.loyaltyPoints} pts', style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white)),
                        ],
                      ),
                      ElevatedButton(
                        onPressed: c.isWalkIn ? null : () => _openAdjustPointsDialog(c),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: CustomerPalette.orangeDeep),
                        child: const Text('± Adjust'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_loadingTx)
                  const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator()))
                else if (_transactions.isEmpty)
                  Text('No loyalty transactions yet.', textAlign: TextAlign.center, style: GoogleFonts.inter(color: context.mutedTextColor))
                else
                  ..._transactions.map((tx) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.cardColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.borderColor),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(tx.notes ?? tx.transactionType, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: context.textColor)),
                                  Text(DateFormat('dd MMM yyyy').format(tx.createdAt.toLocal()), style: GoogleFonts.inter(fontSize: 10, color: context.mutedTextColor)),
                                ],
                              ),
                            ),
                            Text(
                              '${tx.points >= 0 ? '+' : ''}${tx.points} pts',
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: tx.points >= 0 ? CustomerPalette.emerald : CustomerPalette.rose,
                              ),
                            ),
                          ],
                        ),
                      )),
              ],
            ],
          ),
        ),

        // Sticky Mobile Action Footer
        if (isMobileFull && !c.isWalkIn)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.cardColor,
              border: Border(top: BorderSide(color: context.borderColor)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _copyPhone(c.phone, prefix: 'Phone '),
                    style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.navy, foregroundColor: Colors.white),
                    icon: const Icon(LucideIcons.copy, size: 15),
                    label: const Text('Copy #', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _copyPhone(c.phone, prefix: 'WhatsApp '),
                    style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.emerald, foregroundColor: Colors.white),
                    icon: const Icon(LucideIcons.messageCircle, size: 15),
                    label: const Text('Copy WA #', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _openAdjustPointsDialog(c),
                    style: ElevatedButton.styleFrom(backgroundColor: CustomerPalette.orangeDeep, foregroundColor: Colors.white),
                    icon: const Icon(LucideIcons.gift, size: 15),
                    label: const Text('± Pts', style: TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MiniKpi extends StatelessWidget {
  final String label;
  final String value;
  final LinearGradient gradient;

  const _MiniKpi({required this.label, required this.value, required this.gradient});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(11)),
        child: Column(
          children: [
            Text(label.toUpperCase(), maxLines: 1, style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white70)),
            const SizedBox(height: 2),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

class _DesktopKpi extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final LinearGradient gradient;

  const _DesktopKpi({required this.label, required this.value, required this.sub, required this.gradient});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(15)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
            const SizedBox(height: 4),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 21, fontWeight: FontWeight.w700, color: Colors.white)),
            Text(sub, style: GoogleFonts.inter(fontSize: 10, color: Colors.white70)),
          ],
        ),
      ),
    );
  }
}

class _ToolPill extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ToolPill({required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _HeroVal extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _HeroVal({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 10, color: Colors.white70)),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}

class _ColorStatTile extends StatelessWidget {
  final String label;
  final String value;
  final LinearGradient gradient;

  const _ColorStatTile({required this.label, required this.value, required this.gradient});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white70)),
          const SizedBox(height: 2),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
        ],
      ),
    );
  }
}
