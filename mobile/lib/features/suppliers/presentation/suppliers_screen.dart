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
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';

class SuppliersScreen extends StatefulWidget {
  final int initialTab;
  final List<Map<String, dynamic>>? initialSuppliers;
  final List<Map<String, dynamic>>? initialOrders;

  const SuppliersScreen({
    super.key,
    this.initialTab = 0,
    this.initialSuppliers,
    this.initialOrders,
  });

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _orders = [];
  String _searchQuery = '';
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    if (widget.initialSuppliers != null || widget.initialOrders != null) {
      _suppliers = widget.initialSuppliers ?? [];
      _orders = widget.initialOrders ?? [];
    } else {
      _loadAll();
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
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleRealtimeReload() {
    // Non-resetting coalescing timer so continuous supplier events never starve refreshes.
    if (_rtDebounce?.isActive ?? false) return;
    _rtDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_loadAll(silent: true));
    });
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('suppliers_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'suppliers',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'supplier_orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[SuppliersScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> supRows = [];
    List<Map<String, dynamic>> poRows = [];

    var sOk = false;
    var pOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final sRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('suppliers')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('name'),
            );
            supRows = List<Map<String, dynamic>>.from(sRes);
            sOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('suppliers', rid, supRows)
                  .catchError((Object e) {
                debugPrint('[SuppliersScreen] suppliers cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[SuppliersScreen] suppliers load error: $e');
          }
        }(),
        () async {
          try {
            final pRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('supplier_orders')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('order_date', ascending: false),
            );
            poRows = List<Map<String, dynamic>>.from(pRes);
            pOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('supplier_orders', rid, poRows)
                  .catchError((Object e) {
                debugPrint('[SuppliersScreen] supplier_orders cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[SuppliersScreen] supplier_orders load error: $e');
          }
        }(),
      ]);
      if (sOk || pOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!sOk) {
      supRows = await OfflineSyncManager().loadSnapshot('suppliers', rid);
    }
    if (!pOk) {
      poRows = await OfflineSyncManager().loadSnapshot('supplier_orders', rid);
    }

    supRows =
        await OfflineSyncManager().mergeWithMirrors('suppliers', rid, supRows);
    poRows = await OfflineSyncManager()
        .mergeWithMirrors('supplier_orders', rid, poRows);

    if (!mounted) return;
    setState(() {
      _suppliers = supRows;
      _orders = poRows;
      _loading = false;
    });
  }

  Future<void> _openAddSupplierDialog() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final contactCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final termsCtrl = TextEditingController(text: 'Net 15');

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Add Supplier / Vendor'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Vendor Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: contactCtrl,
                decoration: const InputDecoration(labelText: 'Contact Person'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: termsCtrl,
                decoration: const InputDecoration(labelText: 'Payment Terms'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(dCtx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'name': nameCtrl.text.trim(),
        if (contactCtrl.text.trim().isNotEmpty)
          'contact_person': contactCtrl.text.trim(),
        if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
        if (termsCtrl.text.trim().isNotEmpty)
          'payment_terms': termsCtrl.text.trim(),
        'is_active': true,
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('suppliers').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('suppliers', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'supplier',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _suppliers.insert(0, payload));
    }

    nameCtrl.dispose();
    contactCtrl.dispose();
    phoneCtrl.dispose();
    termsCtrl.dispose();
  }

  Future<void> _openCreatePoDialog() async {
    if (_suppliers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a supplier first.')),
      );
      return;
    }
    final rid = AccessController().restaurantId ?? '';
    String? supplierId = _suppliers.first['id'].toString();
    final amtCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: const Text('Create Purchase Order'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: supplierId,
                decoration: const InputDecoration(labelText: 'Supplier *'),
                items: _suppliers
                    .map((s) => DropdownMenuItem(
                          value: s['id'].toString(),
                          child: Text(s['name'].toString()),
                        ))
                    .toList(),
                onChanged: (v) => setModalState(() => supplierId = v),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Estimated Amount (₹) *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Items / Notes'),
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
                if ((double.tryParse(amtCtrl.text.trim()) ?? 0) <= 0) return;
                Navigator.pop(dCtx, true);
              },
              child: const Text('Place PO'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty && supplierId != null) {
      final now = DateTime.now();
      final nowIso = now.toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'supplier_id': supplierId,
        'order_date': DateFormat('yyyy-MM-dd').format(now),
        'total_amount': double.parse(amtCtrl.text.trim()),
        'status': 'ordered',
        if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('supplier_orders').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('supplier_orders', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'supplier_order',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _orders.insert(0, payload));
    }

    amtCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _markPoReceived(Map<String, dynamic> po) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = po['id'].toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'status': 'received',
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('supplier_orders')
            .update({'status': 'received', 'updated_at': nowIso})
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager()
        .upsertLocalMirror('supplier_orders', rid, {...po, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'supplier_order',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) setState(() => po['status'] = 'received');
  }

  @override
  Widget build(BuildContext context) {
    final supById = {
      for (final s in _suppliers) s['id'].toString(): s['name'].toString()
    };
    final filteredSuppliers = _suppliers.where((s) {
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return (s['name'] ?? '').toString().toLowerCase().contains(q) ||
          (s['contact_person'] ?? '').toString().toLowerCase().contains(q) ||
          (s['phone'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Suppliers & POs',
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
            onPressed: _loadAll,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          PopupMenuButton<String>(
            icon: const Icon(LucideIcons.plus, size: 20),
            onSelected: (v) {
              if (v == 'vendor') _openAddSupplierDialog();
              if (v == 'po') _openCreatePoDialog();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'vendor', child: Text('Add Vendor')),
              PopupMenuItem(value: 'po', child: Text('New Purchase Order')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Vendors (${_suppliers.length})'),
            Tab(text: 'Purchase Orders (${_orders.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildVendorsTab(context, filteredSuppliers),
                      _buildPosTab(context, supById),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildVendorsTab(
    BuildContext context,
    List<Map<String, dynamic>> items,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: const InputDecoration(
              hintText: 'Search vendor name, contact, phone...',
              prefixIcon: Icon(LucideIcons.search, size: 17),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: ElevatedButton.icon(
                    onPressed: _openAddSupplierDialog,
                    icon: const Icon(LucideIcons.truck, size: 16),
                    label: const Text('Add First Supplier'),
                  ),
                )
              : ResponsiveMasonryList<Map<String, dynamic>>(
                  items: items,
                  minTileWidth: 320,
                  maxColumns: 3,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemBuilder: (ctx, sup) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: ctx.cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: ctx.borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sup['name']?.toString() ?? 'Supplier',
                            style: GoogleFonts.poppins(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ctx.textColor,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${sup['contact_person'] ?? 'No contact'} • ${sup['phone'] ?? 'No phone'}',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: ctx.mutedTextColor,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Terms: ${sup['payment_terms'] ?? 'Standard'}',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPosTab(
    BuildContext context,
    Map<String, String> supById,
  ) {
    if (_orders.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreatePoDialog,
          icon: const Icon(LucideIcons.plus, size: 16),
          label: const Text('Create Purchase Order'),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _orders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final po = _orders[idx];
        final st = (po['status'] ?? 'pending').toString();
        final supName = supById[po['supplier_id']?.toString() ?? ''] ?? 'Vendor';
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
                      '$supName • ${_currency.format(po['total_amount'] ?? 0)}',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${po['order_date'] ?? ''} • ${st.toUpperCase()}'
                      '${po['notes'] != null ? ' • ${po['notes']}' : ''}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (st != 'received')
                ElevatedButton(
                  onPressed: () => _markPoReceived(po),
                  child: const Text('Mark Received'),
                )
              else
                const Icon(LucideIcons.checkCircle2, color: AppColors.success),
            ],
          ),
        );
      },
    );
  }
}
