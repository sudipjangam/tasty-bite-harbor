import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../pos/models/pos_models.dart';
import '../../pos/presentation/payment_dialog.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final currencyFormatter = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final timeFormatter = DateFormat('hh:mm a');
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _orders = [];
  bool _isLoading = true;
  String _selectedStatus = 'all'; // all, pending, preparing, ready, completed, held, cancelled, pay_later
  String _dateFilter = 'today';   // today, yesterday, 7days, all
  final String _sourceFilter = 'all';   // all, pos, qsr, table, swiggy, zomato
  String _sortBy = 'newest';      // newest, oldest, highest

  RealtimeChannel? _ordersSubscription;

  @override
  void initState() {
    super.initState();
    _loadOrders();
    _setupRealtimeSubscription();
  }

  @override
  void dispose() {
    _ordersSubscription?.unsubscribe();
    _searchController.dispose();
    super.dispose();
  }

  void _setupRealtimeSubscription() {
    final restaurantId = AccessController().restaurantId;
    if (restaurantId == null || restaurantId.isEmpty) return;

    try {
      _ordersSubscription = SupabaseConfig.client
          .channel('public:orders:$restaurantId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: _applyRealtimeOrderEvent,
          )
          .subscribe();
    } catch (e) {
      debugPrint('[OrdersScreen] Realtime error: $e');
    }
  }

  bool _matchesOrderFilters(Map<String, dynamic> row) {
    if (_sourceFilter != 'all' &&
        (row['source'] ?? '').toString() != _sourceFilter) {
      return false;
    }
    if (_dateFilter == 'all') return true;
    final created = DateTime.tryParse(row['created_at']?.toString() ?? '');
    if (created == null) return true;
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day).toUtc();
    if (_dateFilter == 'today') {
      return !created.toUtc().isBefore(startOfToday);
    }
    if (_dateFilter == 'yesterday') {
      final yday = now.subtract(const Duration(days: 1));
      final startYday = DateTime(yday.year, yday.month, yday.day).toUtc();
      return !created.toUtc().isBefore(startYday) &&
          created.toUtc().isBefore(startOfToday);
    }
    if (_dateFilter == '7days') {
      final cutoff = now.subtract(const Duration(days: 7)).toUtc();
      return !created.toUtc().isBefore(cutoff);
    }
    return true;
  }

  double _computeRevenueRange(List<Map<String, dynamic>> orders) {
    return orders.where((o) {
      final s = (o['status'] ?? '').toString().toLowerCase();
      final type = (o['order_type'] ?? '').toString().toLowerCase();
      return s == 'completed' && type != 'nc' && type != 'non-chargeable';
    }).fold(
      0.0,
      (sum, o) =>
          sum + ((o['total'] is num) ? (o['total'] as num).toDouble() : 0.0),
    );
  }

  void _applyRealtimeOrderEvent(PostgresChangePayload payload) {
    if (!mounted) return;
    final eventType = payload.eventType;
    final newRec = Map<String, dynamic>.from(payload.newRecord);
    final oldRec = Map<String, dynamic>.from(payload.oldRecord);

    if (eventType == PostgresChangeEvent.delete) {
      final id = oldRec['id']?.toString();
      if (id == null || id.isEmpty) {
        _loadOrders(silent: true);
        return;
      }
      setState(() {
        _orders = _orders.where((o) => o['id']?.toString() != id).toList();
        _totalRevenueRange = _computeRevenueRange(_orders);
      });
      return;
    }

    final id = newRec['id']?.toString();
    if (id == null || id.isEmpty) {
      _loadOrders(silent: true);
      return;
    }

    final updated = List<Map<String, dynamic>>.from(_orders);
    final idx = updated.indexWhere((o) => o['id']?.toString() == id);
    final matches = _matchesOrderFilters(newRec);

    if (idx != -1) {
      if (matches) {
        updated[idx] = {...updated[idx], ...newRec};
      } else {
        updated.removeAt(idx);
      }
    } else if (matches && eventType == PostgresChangeEvent.insert) {
      updated.insert(0, newRec);
    } else if (matches && eventType == PostgresChangeEvent.update) {
      updated.insert(0, newRec);
    } else {
      return;
    }

    setState(() {
      _orders = updated;
      _totalRevenueRange = _computeRevenueRange(updated);
    });
  }

  Future<void> _loadOrders({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final restaurantId = AccessController().restaurantId;
    if (restaurantId != null && restaurantId.isNotEmpty) {
      List<Map<String, dynamic>> serverOrders = [];

      if (ConnectivityService().isOnline.value) {
        try {
          var query = SupabaseConfig.client
              .from('orders')
              .select('*')
              .eq('restaurant_id', restaurantId);

          final now = DateTime.now();
          final startOfTodayUtc =
              DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
          if (_dateFilter == 'today') {
            query = query.gte('created_at', startOfTodayUtc);
          } else if (_dateFilter == 'yesterday') {
            final yday = now.subtract(const Duration(days: 1));
            final startYdayUtc =
                DateTime(yday.year, yday.month, yday.day).toUtc().toIso8601String();
            query = query
                .gte('created_at', startYdayUtc)
                .lt('created_at', startOfTodayUtc);
          } else if (_dateFilter == '7days') {
            final sevenDaysAgoUtc =
                now.subtract(const Duration(days: 7)).toUtc().toIso8601String();
            query = query.gte('created_at', sevenDaysAgoUtc);
          }

          if (_sourceFilter != 'all') {
            query = query.eq('source', _sourceFilter);
          }

          final res = await query.order('created_at', ascending: false).limit(150);
          serverOrders = List<Map<String, dynamic>>.from(res);

          if (_dateFilter == 'today') {
            await OfflineSyncManager().saveSnapshot(
              'orders',
              restaurantId,
              serverOrders,
            );
          }
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[OrdersScreen] Load orders error: $e');
          ConnectivityService().reportNetworkFailure();
        }
      }

      if (serverOrders.isEmpty) {
        serverOrders =
            await OfflineSyncManager().loadSnapshot('orders', restaurantId);
      }

      final merged = await OfflineSyncManager().mergeWithMirrors(
        'orders',
        restaurantId,
        serverOrders,
      );

      final rangeRevenue = merged.where((o) {
        final s = (o['status'] ?? '').toString().toLowerCase();
        final type = (o['order_type'] ?? '').toString().toLowerCase();
        return s == 'completed' && type != 'nc' && type != 'non-chargeable';
      }).fold(
        0.0,
        (sum, o) =>
            sum + ((o['total'] is num) ? (o['total'] as num).toDouble() : 0.0),
      );

      if (mounted) {
        setState(() {
          _orders = merged;
          _totalRevenueRange = rangeRevenue;
          _isLoading = false;
        });
        return;
      }
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  // ─── Filter & Sort Calculations ────────────────────────────────────────────

  int get _pendingApprovalCount => _orders
      .where((o) =>
          (o['status'] ?? '').toString().toLowerCase() == 'pending_approval')
      .length;

  Future<void> _manageQrOrder(
    String orderId,
    String action, {
    String? rejectedReason,
  }) async {
    if (!ConnectivityService().isOnline.value) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('QR order approval requires an internet connection.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    try {
      final res = await SupabaseConfig.client.functions.invoke(
        'manage-qr-order',
        body: {
          'action': action,
          'orderId': orderId,
          if (rejectedReason != null && rejectedReason.trim().isNotEmpty)
            'rejectedReason': rejectedReason.trim(),
        },
      );
      final data = res.data;
      if (data is Map && data['error'] != null) {
        throw Exception(data['error'].toString());
      }
      await _loadOrders(silent: true);
      if (!mounted) return;
      final label = switch (action) {
        'accept' => 'QR order approved & sent to kitchen ✓',
        'reject' => 'QR order rejected',
        'mark_served' => 'QR order marked served ✓',
        _ => 'QR order updated',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(label),
          backgroundColor:
              action == 'reject' ? AppColors.destructive : AppColors.available,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('QR order action failed: $e'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
  }

  Future<void> _promptRejectQrOrder(Map<String, dynamic> order) async {
    final rawId = order['id']?.toString() ?? '';
    if (rawId.isEmpty) return;
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Reject QR Order',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Rejection Reason (optional)',
            hintText: 'e.g. Item out of stock, invalid table',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
              foregroundColor: Colors.white,
            ),
            child: const Text('Reject Order'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed == true) {
      await _manageQrOrder(rawId, 'reject', rejectedReason: reason);
    }
  }

  List<Map<String, dynamic>> get _filteredOrders {
    final query = _searchController.text.trim().toLowerCase();
    var list = _orders.where((o) {
      final status = (o['status'] ?? '').toString().toLowerCase();
      final paymentMethod = (o['payment_method'] ?? '').toString().toLowerCase();

      // Status filter
      if (_selectedStatus == 'pay_later') {
        if (paymentMethod != 'pay_later') return false;
      } else if (_selectedStatus != 'all') {
        if (status != _selectedStatus) return false;
      }

      // Search query
      if (query.isNotEmpty) {
        final id = (o['id'] ?? '').toString().toLowerCase();
        final num = (o['order_number'] ?? '').toString().toLowerCase();
        final cust = (o['customer_name'] ?? '').toString().toLowerCase();
        final tbl = (o['table_name'] ?? '').toString().toLowerCase();
        final phone = (o['customer_phone'] ?? '').toString().toLowerCase();
        if (!id.contains(query) &&
            !num.contains(query) &&
            !cust.contains(query) &&
            !tbl.contains(query) &&
            !phone.contains(query)) {
          return false;
        }
      }
      return true;
    }).toList();

    // Sort
    if (_sortBy == 'oldest') {
      list.sort((a, b) => (a['created_at'] ?? '').compareTo(b['created_at'] ?? ''));
    } else if (_sortBy == 'highest') {
      list.sort((a, b) {
        final totalA = (a['total'] is num) ? (a['total'] as num).toDouble() : 0.0;
        final totalB = (b['total'] is num) ? (b['total'] as num).toDouble() : 0.0;
        return totalB.compareTo(totalA);
      });
    }

    return list;
  }

  // ─── KPI Stats ─────────────────────────────────────────────────────────────

  int get _activeCount => _orders.where((o) {
        final s = (o['status'] ?? '').toString().toLowerCase();
        return s == 'pending' || s == 'preparing' || s == 'ready' || s == 'held';
      }).length;

  double _totalRevenueRange = 0.0;

  int get _completedCount => _orders.where((o) => (o['status'] ?? '').toString().toLowerCase() == 'completed').length;

  double get _totalRevenue => _totalRevenueRange;

  // ─── Order Actions ─────────────────────────────────────────────────────────

  Future<void> _updateOrderStatus(String orderId, String newStatus) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rid = AccessController().restaurantId;
    var updatedOnline = false;

    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('orders')
            .update({'status': newStatus, 'updated_at': nowIso})
            .eq('id', orderId);

        final updateData = <String, dynamic>{'status': newStatus};
        if (newStatus == 'completed' || newStatus == 'cancelled') {
          updateData['bumped_at'] = nowIso;
        } else if (newStatus == 'pending' || newStatus == 'new') {
          updateData['bumped_at'] = null;
        }
        await SupabaseConfig.client
            .from('kitchen_orders')
            .update(updateData)
            .eq('order_id', orderId);
        ConnectivityService().reportNetworkSuccess();
        updatedOnline = true;
      } catch (e) {
        debugPrint('[OrdersScreen] Online status update fallback: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!updatedOnline) {
      await OfflineSyncManager().enqueueWrite(
        type: 'order',
        operation: 'update',
        payload: {'id': orderId, 'status': newStatus, 'updated_at': nowIso},
      );
      await OfflineSyncManager().enqueueWrite(
        type: 'kitchen_order',
        operation: 'update',
        payload: {
          '_updateByOrderId': orderId,
          'status': newStatus,
          if (newStatus == 'completed' || newStatus == 'cancelled')
            'bumped_at': nowIso,
        },
      );
      if (rid != null && rid.isNotEmpty) {
        await OfflineSyncManager().upsertLocalMirror(
          'orders',
          rid,
          {'id': orderId, 'status': newStatus, 'updated_at': nowIso},
        );
      }
    }

    _loadOrders(silent: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updatedOnline
              ? 'Order status updated to ${newStatus.toUpperCase()}'
              : 'Status ${newStatus.toUpperCase()} queued offline',
        ),
        backgroundColor: AppColors.available,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _updateOrderPriority(String orderId, String newPriority) async {
    final access = AccessController();
    final hasManage = access.hasPermission('orders.manage') ||
        access.hasPermission('orders.update') ||
        access.isAdmin;
    if (!hasManage) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access denied: orders manage permission required'),
          backgroundColor: AppColors.destructive,
        ),
      );
      return;
    }

    try {
      await SupabaseConfig.client.from('orders').update({'priority': newPriority}).eq('id', orderId);
      await SupabaseConfig.client.from('kitchen_orders').update({'priority': newPriority}).eq('order_id', orderId);
      _loadOrders(silent: true);
    } catch (e) {
      debugPrint('[OrdersScreen] Priority update error: $e');
    }
  }

  Future<void> _printReceipt(Map<String, dynamic> order) async {
    try {
      final service = ThermalPrinterService();
      final items = OrderPayloadHelper.parseOrderItems(order);
      final total = (order['total'] is num) ? (order['total'] as num).toDouble() : 0.0;
      final subtotal = (order['subtotal'] is num) ? (order['subtotal'] as num).toDouble() : total;
      final rawId = order['id']?.toString() ?? '';
      final shortId = (order['order_number'] != null && order['order_number'].toString().isNotEmpty)
          ? order['order_number'].toString()
          : (rawId.length > 8 ? rawId.substring(0, 8) : rawId);

      final access = AccessController();
      final bytes = service.buildReceiptBytes(
        restaurantName: access.restaurantName ?? 'Kiwi',
        restaurantAddress: access.restaurantAddress,
        restaurantPhone: access.restaurantPhone,
        restaurantGstin: access.restaurantGstin,
        orderNumber: shortId,
        tableName: OrderPayloadHelper.resolveOrderLocation(order),
        customerName: order['customer_name']?.toString(),
        serverName: access.serverName ?? 'Staff',
        orderDate: DateTime.tryParse(order['created_at']?.toString() ?? ''),
        items: items.map((i) => {
          'name': i['name'] ?? i['item_name'] ?? 'Item',
          'qty': i['quantity'] ?? 1,
          'rate': (i['price'] as num?)?.toDouble() ?? 0.0,
          'price': (i['price'] as num?)?.toDouble() ?? 0.0,
          'amount': (i['total'] as num?)?.toDouble() ?? ((i['price'] as num?)?.toDouble() ?? 0.0) * (i['quantity'] ?? 1),
        }).toList(),
        subtotal: subtotal,
        discount: (order['discount_amount'] as num?)?.toDouble() ?? (order['discount'] as num?)?.toDouble() ?? 0.0,
        tax: (order['tax_amount'] as num?)?.toDouble() ?? (order['tax'] as num?)?.toDouble() ?? 0.0,
        total: total,
        upiId: access.restaurantUpiVpa,
      );

      final ok = await service.printBuffer(bytes: bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'Receipt sent to printer! ✓' : 'Printer unreachable. Check Bluetooth or LAN.'),
          backgroundColor: ok ? AppColors.available : AppColors.destructive,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Print error: $e'), backgroundColor: AppColors.destructive),
      );
    }
  }

  void _showOrderDetails(Map<String, dynamic> order) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _buildOrderDetailsSheet(order),
    );
  }

  // ─── UI Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredOrders;
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = !ResponsiveBreakpoints.isMobile(context) && screenW >= 720;

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Text(
          'Orders Hub',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w800,
            fontSize: 19,
            color: context.textColor,
          ),
        ),
        backgroundColor: context.cardColor,
        elevation: 0,
        actions: [
          // Sort Dropdown
          PopupMenuButton<String>(
            icon: Icon(LucideIcons.arrowUpDown, size: 18, color: context.mutedTextColor),
            tooltip: 'Sort Orders',
            onSelected: (val) => setState(() => _sortBy = val),
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'newest', child: Text('Newest first')),
              const PopupMenuItem(value: 'oldest', child: Text('Oldest first')),
              const PopupMenuItem(value: 'highest', child: Text('Highest amount')),
            ],
          ),
          // Refresh Button
          IconButton(
            icon: Icon(LucideIcons.refreshCw, size: 18, color: context.mutedTextColor),
            onPressed: () => _loadOrders(),
          ),
        ],
      ),
      body: Column(
        children: [
          // ── 1. KPI Micro-Stats Header ───────────────────────────────────────
          Container(
            color: context.cardColor,
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: Row(
              children: [
                _buildKpiCard('Active', '$_activeCount', const Color(0xFFF97316), const Color(0xFFFB923C)),
                const SizedBox(width: 8),
                _buildKpiCard('Done', '$_completedCount', const Color(0xFF16A34A), const Color(0xFF22C55E)),
                const SizedBox(width: 8),
                if (AccessController().isAdmin)
                  _buildKpiCard('Revenue', currencyFormatter.format(_totalRevenue), const Color(0xFF8B5CF6), const Color(0xFFA855F7))
                else
                  _buildKpiCard('Latest (≤100)', '${_orders.length}', const Color(0xFF2563EB), const Color(0xFF3B82F6)),
              ],
            ),
          ),

          // ── 2. Search & Date Bar ───────────────────────────────────────────
          Container(
            color: context.cardColor,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search order #, table, customer...',
                      prefixIcon: const Icon(LucideIcons.search, size: 16),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: context.borderColor)),
                      filled: true,
                      fillColor: context.surfaceMutedColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Date Filter Pill
                DropdownButtonHideUnderline(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: DropdownButton<String>(
                      value: _dateFilter,
                      dropdownColor: context.cardColor,
                      icon: Icon(LucideIcons.calendar, size: 14, color: context.mutedTextColor),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: context.textColor),
                      items: const [
                        DropdownMenuItem(value: 'today', child: Text('Today')),
                        DropdownMenuItem(value: 'yesterday', child: Text('Yesterday')),
                        DropdownMenuItem(value: '7days', child: Text('Last 7D')),
                        DropdownMenuItem(value: 'all', child: Text('All Time')),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _dateFilter = val);
                          _loadOrders();
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── 3. Status Tabs (8 Web Tabs) ────────────────────────────────────
          Container(
            color: context.cardColor,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildTab('All', 'all', _orders.length),
                  _buildTab('QR Pending', 'pending_approval', _pendingApprovalCount),
                  _buildTab('New', 'pending', _orders.where((o) => o['status'] == 'pending').length),
                  _buildTab('Preparing', 'preparing', _orders.where((o) => o['status'] == 'preparing').length),
                  _buildTab('Ready', 'ready', _orders.where((o) => o['status'] == 'ready').length),
                  _buildTab('Completed', 'completed', _orders.where((o) => o['status'] == 'completed').length),
                  _buildTab('Held', 'held', _orders.where((o) => o['status'] == 'held').length),
                  _buildTab('Cancelled', 'cancelled', _orders.where((o) => o['status'] == 'cancelled').length),
                  _buildTab('💰 Pay Later', 'pay_later', _orders.where((o) => o['payment_method'] == 'pay_later').length),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: context.borderColor),

          // ── 4. Orders List / Responsive Grid ───────────────────────────────
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(LucideIcons.receipt, size: 48, color: context.mutedTextColor),
                            const SizedBox(height: 12),
                            Text('No orders found', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: context.mutedTextColor)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _loadOrders(),
                        child: isWide
                            ? GridView.builder(
                                padding: const EdgeInsets.all(14),
                                itemCount: filtered.length,
                                gridDelegate:
                                    const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 460,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  mainAxisExtent: 205,
                                ),
                                itemBuilder: (context, index) =>
                                    _buildOrderCard(filtered[index], inGrid: true),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.all(14),
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  return _buildOrderCard(filtered[index]);
                                },
                              ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCard(String title, String value, Color col1, Color col2) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [col1, col2]),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(color: col1.withOpacity(0.25), blurRadius: 4, offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          children: [
            Text(title.toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 9.5, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTab(String label, String key, int count) {
    final isSel = _selectedStatus == key;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text('$label ($count)'),
        selected: isSel,
        selectedColor: const Color(0xFF1E3A8A),
        backgroundColor: context.surfaceMutedColor,
        labelStyle: TextStyle(
          color: isSel ? Colors.white : context.textColor,
          fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
          fontSize: 11.5,
        ),
        onSelected: (val) {
          if (val) setState(() => _selectedStatus = key);
        },
      ),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order, {bool inGrid = false}) {
    final rawId = order['id']?.toString() ?? '';
    final shortId = (order['order_number'] != null && order['order_number'].toString().isNotEmpty)
        ? '#${order['order_number']}'
        : (rawId.length > 8 ? '#${rawId.substring(0, 8)}' : '#$rawId');

    final status = (order['status'] ?? 'pending').toString().toLowerCase();
    final priority = (order['priority'] ?? 'normal').toString().toLowerCase();
    final orderType = (order['order_type'] ?? 'dine_in').toString().replaceAll('_', ' ').toUpperCase();
    final tableName = OrderPayloadHelper.resolveOrderLocation(order);
    final customer = order['customer_name']?.toString() ?? 'Guest';
    final total = (order['total'] is num) ? (order['total'] as num).toDouble() : double.tryParse(order['total']?.toString() ?? '0') ?? 0.0;
    final createdAt = DateTime.tryParse(order['created_at']?.toString() ?? '');
    final items = OrderPayloadHelper.parseOrderItems(order);
    final paymentMethod = (order['payment_method'] ?? '').toString().toUpperCase();

    Color statusColor;
    switch (status) {
      case 'completed':
        statusColor = const Color(0xFF16A34A);
        break;
      case 'preparing':
        statusColor = const Color(0xFFF97316);
        break;
      case 'ready':
        statusColor = const Color(0xFF0284C7);
        break;
      case 'cancelled':
        statusColor = const Color(0xFFDC2626);
        break;
      case 'held':
        statusColor = const Color(0xFF8B5CF6);
        break;
      default:
        statusColor = const Color(0xFFEAB308);
    }

    return GestureDetector(
      onTap: () => _showOrderDetails(order),
      child: Container(
        margin: EdgeInsets.only(bottom: inGrid ? 0 : 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.borderColor),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 6, offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: ID, Priority, Type & Status
            Row(
              children: [
                Text(
                  shortId,
                  style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w800, color: context.textColor),
                ),
                const SizedBox(width: 6),
                // Priority Tag
                if (priority == 'rush' || priority == 'vip')
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: priority == 'rush' ? Colors.red.shade100 : Colors.amber.shade100,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      priority == 'rush' ? '⚡ RUSH' : '★ VIP',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: priority == 'rush' ? Colors.red.shade700 : Colors.amber.shade800,
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    orderType,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF4338CA)),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: statusColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Row 2: Customer, Table, Time
            Row(
              children: [
                Icon(LucideIcons.user, size: 13, color: context.mutedTextColor),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    customer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.textColor),
                  ),
                ),
                const SizedBox(width: 10),
                Icon(LucideIcons.grid, size: 13, color: context.mutedTextColor),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    tableName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.textColor),
                  ),
                ),
                const Spacer(),
                if (createdAt != null)
                  Text(timeFormatter.format(createdAt.toLocal()), style: TextStyle(fontSize: 11.5, color: context.mutedTextColor)),
              ],
            ),

            if (items.isNotEmpty) ...[
              const Divider(height: 16),
              Text(
                items.map((it) => '${it['quantity']}x ${it['name'] ?? it['item_name']}').take(3).join(', ') +
                    (items.length > 3 ? ' +${items.length - 3} more' : ''),
                style: TextStyle(fontSize: 12, color: context.mutedTextColor),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],

            const Divider(height: 16),

            // Row 3: Total + Action Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      currencyFormatter.format(total),
                      style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w800, color: context.textColor),
                    ),
                    if (paymentMethod.isNotEmpty)
                      Text(paymentMethod, style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold)),
                  ],
                ),
                Row(
                  children: [
                    // Quick Print Bill Button
                    IconButton(
                      icon: const Icon(LucideIcons.printer, size: 18, color: Color(0xFF2563EB)),
                      tooltip: 'Print Receipt',
                      onPressed: () => _printReceipt(order),
                    ),
                    const SizedBox(width: 4),

                    // Quick Advance Status or Settle
                    if (status == 'pending_approval') ...[
                      ElevatedButton(
                        onPressed: () => _manageQrOrder(rawId, 'accept'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.available,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Approve', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: () => _promptRejectQrOrder(order),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.destructive,
                          side: const BorderSide(color: AppColors.destructive),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Reject', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ] else if (status == 'pending')
                      ElevatedButton(
                        onPressed: () => _updateOrderStatus(rawId, 'preparing'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF97316),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Start Prep', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                      )
                    else if (status == 'preparing')
                      ElevatedButton(
                        onPressed: () => _updateOrderStatus(rawId, 'ready'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Mark Ready', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                      )
                    else if (status == 'ready' || status == 'held')
                      ElevatedButton.icon(
                        onPressed: () {
                          PaymentDialog.show(
                            context,
                            total: total,
                            subtotal: total,
                            tax: 0.0,
                            discount: 0.0,
                            items: items.map((it) => CartItem(
                              id: it['id']?.toString() ?? '',
                              menuItemId: it['item_id']?.toString() ?? '',
                              name: it['name'] ?? it['item_name'] ?? 'Item',
                              price: (it['price'] as num?)?.toDouble() ?? 0.0,
                              quantity: (it['quantity'] as num?)?.toInt() ?? 1,
                            )).toList(),
                            customerOrTable: '$tableName - $customer',
                            onPaymentSuccess: (method, details) async {
                              _updateOrderStatus(rawId, 'completed');
                            },
                          );
                        },
                        icon: const Icon(LucideIcons.creditCard, size: 13),
                        label: const Text('Settle', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─── Order Details Sheet ───────────────────────────────────────────────────

  Widget _buildOrderDetailsSheet(Map<String, dynamic> order) {
    final rawId = order['id']?.toString() ?? '';
    final shortId = (order['order_number'] != null && order['order_number'].toString().isNotEmpty)
        ? '#${order['order_number']}'
        : (rawId.length > 8 ? '#${rawId.substring(0, 8)}' : '#$rawId');

    final status = (order['status'] ?? 'pending').toString().toLowerCase();
    final items = OrderPayloadHelper.parseOrderItems(order);
    final total = (order['total'] is num) ? (order['total'] as num).toDouble() : 0.0;
    final subtotal = (order['subtotal'] is num) ? (order['subtotal'] as num).toDouble() : total;
    final discount = (order['discount_amount'] is num) ? (order['discount_amount'] as num).toDouble() : 0.0;
    final currentPriority = (order['priority'] ?? 'normal').toString().toLowerCase();
    final hasManage = AccessController().hasPermission('orders.manage') ||
        AccessController().hasPermission('orders.update') ||
        AccessController().isAdmin;

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Sheet Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Order $shortId', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold)),
                    Text('${OrderPayloadHelper.resolveOrderLocation(order)} • ${order['customer_name'] ?? "Guest"}',
                        style: const TextStyle(color: Colors.grey, fontSize: 13)),
                  ],
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const Divider(height: 24),

            // Priority Switcher
            Row(
              children: [
                const Text('Priority:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(width: 10),
                Wrap(
                  spacing: 6,
                  children: ['normal', 'rush', 'vip'].map((p) {
                    final isSel = currentPriority == p;
                    return ChoiceChip(
                      label: Text(p.toUpperCase()),
                      selected: isSel,
                      onSelected: hasManage
                          ? (val) {
                              if (val) {
                                Navigator.pop(context);
                                _updateOrderPriority(rawId, p);
                              }
                            }
                          : null,
                    );
                  }).toList(),
                ),
              ],
            ),
            const Divider(height: 24),

            // Item List
            const Text('Order Items', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 12),
                itemBuilder: (ctx, i) {
                  final it = items[i];
                  final name = it['name'] ?? it['item_name'] ?? 'Item';
                  final qty = it['quantity'] ?? 1;
                  final price = (it['price'] as num?)?.toDouble() ?? 0.0;
                  final notes = it['notes']?.toString();

                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$qty x $name', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                            if (notes != null && notes.isNotEmpty)
                              Text('Note: $notes', style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                      Text(currencyFormatter.format(price * qty), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    ],
                  );
                },
              ),
            ),

            const Divider(height: 16),
            // Totals
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Subtotal:'),
                Text(currencyFormatter.format(subtotal)),
              ],
            ),
            if (discount > 0)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Discount:', style: TextStyle(color: Colors.green)),
                  Text('-${currencyFormatter.format(discount)}', style: const TextStyle(color: Colors.green)),
                ],
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Grand Total:', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold)),
                Text(currencyFormatter.format(total), style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primary)),
              ],
            ),
            const SizedBox(height: 16),

            // Bottom Actions in Sheet
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _printReceipt(order);
                    },
                    icon: const Icon(LucideIcons.printer, size: 16),
                    label: const Text('Print Receipt'),
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                ),
                const SizedBox(width: 10),
                if (status == 'pending_approval' && hasManage) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        _promptRejectQrOrder(order);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.destructive,
                        side: const BorderSide(color: AppColors.destructive),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Reject QR'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        _manageQrOrder(rawId, 'accept');
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.available,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Approve QR'),
                    ),
                  ),
                ] else if (status != 'completed' && hasManage)
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        _updateOrderStatus(rawId, 'completed');
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Mark Completed'),
                    ),
                  )
                else if (status == 'completed' && hasManage)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _updateOrderStatus(rawId, 'pending');
                      },
                      icon: const Icon(LucideIcons.rotateCcw, size: 16),
                      label: const Text('Revert to Pending'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF59E0B),
                        side: const BorderSide(color: Color(0xFFF59E0B)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
              ],
            ),
            if (status != 'cancelled' && hasManage) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _confirmCancelOrder(order);
                  },
                  icon: const Icon(LucideIcons.xCircle, size: 15, color: AppColors.destructive),
                  label: const Text('Cancel / Void Order', style: TextStyle(color: AppColors.destructive, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const FlutterSecureStorage _pinStorage = FlutterSecureStorage();
  static const Uuid _cancelUuid = Uuid();

  static bool _isNetworkError(Object err) {
    if (err is PostgrestException) return false;
    if (err is TimeoutException) return true;
    final msg = err.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('clientexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection') ||
        msg.contains('network') ||
        msg.contains('timed out');
  }

  static String _hashPin(String restaurantId, String pin) {
    final input = utf8.encode('$restaurantId:${pin.trim()}');
    var s0 = 0x6a09e667;
    var s1 = 0xbb67ae85;
    var s2 = 0x3c6ef372;
    var s3 = 0xa54ff53a;
    for (var round = 0; round < 5000; round++) {
      for (final b in input) {
        s0 = ((s0 ^ b) * 0x9e3779b9) & 0xFFFFFFFF;
        s1 = (((s1 << 5) | (s1 >> 27)) ^ s0) & 0xFFFFFFFF;
        s2 = ((s2 + s1 + round) * 0x85ebca6b) & 0xFFFFFFFF;
        s3 = (((s3 << 7) | (s3 >> 25)) ^ s2) & 0xFFFFFFFF;
      }
      s0 = (s0 ^ s3) & 0xFFFFFFFF;
    }
    return [s0, s1, s2, s3]
        .map((v) => v.toRadixString(16).padLeft(8, '0'))
        .join();
  }

  Future<({bool hasPin, bool requirePin})> _loadManagerCancelSettings(
    String rid,
  ) async {
    final reqKey = 'mgr_pin_require_$rid';
    final digestKey = 'mgr_pin_digest_$rid';

    if (ConnectivityService().isOnline.value) {
      try {
        final hasPinRes = await SupabaseConfig.client.rpc(
          'check_manager_pin_exists',
          params: {'p_restaurant_id': rid},
        );
        final settingsRow = await SupabaseConfig.client
            .from('restaurant_settings')
            .select('require_manager_pin_for_cancel')
            .eq('restaurant_id', rid)
            .maybeSingle();

        final hasPin = hasPinRes == true;
        final requirePin =
            (settingsRow?['require_manager_pin_for_cancel'] as bool?) ?? true;
        await _pinStorage.write(key: reqKey, value: requirePin.toString());
        ConnectivityService().reportNetworkSuccess();
        return (hasPin: hasPin, requirePin: requirePin);
      } catch (e) {
        if (_isNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    final cachedReq = await _pinStorage.read(key: reqKey);
    final cachedDigest = await _pinStorage.read(key: digestKey);
    return (
      hasPin: cachedDigest != null && cachedDigest.isNotEmpty,
      requirePin: cachedReq != 'false',
    );
  }

  Future<
      ({
        bool valid,
        bool lockedOut,
        bool offlineUnavailable,
        String? errorMessage,
      })> _verifyManagerCancelPin(String rid, String pin) async {
    final cleanPin = pin.trim();
    if (cleanPin.isEmpty) {
      return (
        valid: false,
        lockedOut: false,
        offlineUnavailable: false,
        errorMessage: 'Manager PIN is required to cancel a bill.',
      );
    }

    final digestKey = 'mgr_pin_digest_$rid';
    final attemptsKey = 'mgr_pin_offline_attempts_$rid';
    final lockoutKey = 'mgr_pin_offline_lockout_$rid';

    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.client.rpc(
          'verify_manager_pin',
          params: {'p_restaurant_id': rid, 'p_pin': cleanPin},
        );
        ConnectivityService().reportNetworkSuccess();
        final valid = res == true;
        if (valid) {
          await _pinStorage.write(key: digestKey, value: _hashPin(rid, cleanPin));
          await _pinStorage.delete(key: attemptsKey);
          await _pinStorage.delete(key: lockoutKey);
        }
        return (
          valid: valid,
          lockedOut: false,
          offlineUnavailable: false,
          errorMessage: null,
        );
      } catch (e) {
        final msg = e.toString();
        if (msg.contains('LOCKED_OUT')) {
          return (
            valid: false,
            lockedOut: true,
            offlineUnavailable: false,
            errorMessage: null,
          );
        }
        if (!_isNetworkError(e)) {
          return (
            valid: false,
            lockedOut: false,
            offlineUnavailable: false,
            errorMessage: e is PostgrestException ? e.message : msg,
          );
        }
        ConnectivityService().reportNetworkFailure();
      }
    }

    // Offline verification with persistent 5-attempt / 5-minute lockout
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lockoutRaw = await _pinStorage.read(key: lockoutKey);
    final lockoutMs = int.tryParse(lockoutRaw ?? '') ?? 0;
    if (lockoutMs > nowMs) {
      return (
        valid: false,
        lockedOut: true,
        offlineUnavailable: false,
        errorMessage: null,
      );
    }

    final cachedDigest = await _pinStorage.read(key: digestKey);
    if (cachedDigest == null || cachedDigest.isEmpty) {
      return (
        valid: false,
        lockedOut: false,
        offlineUnavailable: true,
        errorMessage: null,
      );
    }

    if (_hashPin(rid, cleanPin) == cachedDigest) {
      await _pinStorage.delete(key: attemptsKey);
      await _pinStorage.delete(key: lockoutKey);
      return (
        valid: true,
        lockedOut: false,
        offlineUnavailable: false,
        errorMessage: null,
      );
    }

    final attempts = (int.tryParse((await _pinStorage.read(key: attemptsKey)) ?? '') ?? 0) + 1;
    await _pinStorage.write(key: attemptsKey, value: attempts.toString());
    if (attempts >= 5) {
      await _pinStorage.write(
        key: lockoutKey,
        value: (nowMs + const Duration(minutes: 5).inMilliseconds).toString(),
      );
      return (
        valid: false,
        lockedOut: true,
        offlineUnavailable: false,
        errorMessage: null,
      );
    }

    return (
      valid: false,
      lockedOut: false,
      offlineUnavailable: false,
      errorMessage: null,
    );
  }

  Future<void> _logBillCancellation({
    required String rid,
    required String? orderId,
    required String billNumber,
    required String? customerName,
    required double billAmount,
    required String? paymentMethod,
    required String? orderStatusBefore,
    required String attemptStatus,
    required String? staffId,
    required String staffName,
    String? approvedByRole,
    required String reason,
    required bool isOffline,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final logRow = <String, dynamic>{
      'id': _cancelUuid.v4(),
      'restaurant_id': rid,
      'order_id': orderId,
      'bill_number': billNumber,
      'customer_name': customerName,
      'bill_amount': billAmount,
      'payment_method': paymentMethod,
      'order_status_before': orderStatusBefore,
      'attempt_status': attemptStatus,
      if (staffId != null && staffId.isNotEmpty) 'attempted_by': staffId,
      'attempted_by_name': staffName,
      'approved_by_role': attemptStatus == 'approved' ? approvedByRole : null,
      'reason': reason,
      'source': 'orders',
      'created_at': nowIso,
    };

    if (isOffline || !ConnectivityService().isOnline.value) {
      await OfflineSyncManager().enqueueWrite(
        type: 'bill_cancellation_log',
        operation: 'insert',
        payload: logRow,
      );
      return;
    }

    try {
      await SupabaseConfig.client.from('bill_cancellation_logs').insert(logRow);
      ConnectivityService().reportNetworkSuccess();
    } on PostgrestException catch (e) {
      if (e.code == '23503' && logRow['order_id'] != null) {
        final fallbackRow = Map<String, dynamic>.from(logRow)..['order_id'] = null;
        try {
          await SupabaseConfig.client
              .from('bill_cancellation_logs')
              .insert(fallbackRow);
          return;
        } catch (_) {}
      }
      debugPrint('[OrdersScreen] Log insert PostgrestException, queueing: $e');
      await OfflineSyncManager().enqueueWrite(
        type: 'bill_cancellation_log',
        operation: 'insert',
        payload: logRow,
      );
    } catch (e) {
      debugPrint('[OrdersScreen] Log insert network error, queueing: $e');
      if (_isNetworkError(e)) {
        ConnectivityService().reportNetworkFailure();
      }
      await OfflineSyncManager().enqueueWrite(
        type: 'bill_cancellation_log',
        operation: 'insert',
        payload: logRow,
      );
    }

    try {
      await SupabaseConfig.client.functions.invoke(
        'notify-bill-cancel',
        body: {
          'restaurantId': rid,
          'eventType': 'bill_cancel_attempt',
          'attemptStatus': attemptStatus,
          'staffName': staffName,
          'billNumber': billNumber,
          if (customerName != null && customerName.isNotEmpty)
            'customerName': customerName,
          'billAmount': billAmount,
          if (paymentMethod != null && paymentMethod.isNotEmpty)
            'paymentMethod': paymentMethod,
          'reason': reason,
          'timestamp': nowIso,
        },
      );
    } catch (e) {
      debugPrint('[OrdersScreen] WhatsApp edge alert skipped: $e');
    }
  }

  Future<void> _confirmCancelOrder(Map<String, dynamic> order) async {
    final orderId = order['id']?.toString() ?? '';
    final rid = AccessController().restaurantId;
    if (orderId.isEmpty || rid == null || rid.isEmpty) return;

    final shortBillNum = (order['order_number'] != null &&
            order['order_number'].toString().trim().isNotEmpty)
        ? '#${order['order_number']}'
        : (orderId.length > 8 ? '#${orderId.substring(0, 8)}' : '#$orderId');
    final customerName = order['customer_name']?.toString();
    final billAmount = (order['total'] is num)
        ? (order['total'] as num).toDouble()
        : double.tryParse(order['total']?.toString() ?? '0') ?? 0.0;
    final paymentMethod = order['payment_method']?.toString();
    final statusBefore = order['status']?.toString();
    final isLocalOnlyOrder = order['_offline'] == true;
    final staffId = AccessController().userId;
    final staffName = AccessController().serverName ?? 'Staff';

    final reasonController = TextEditingController();
    final pinController = TextEditingController();
    var initStarted = false;
    var loadingSettings = true;
    var hasPin = true;
    var requirePin = true;
    var submitting = false;
    String? accessDeniedMsg;
    var cancelledOnlineResult = false;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (!initStarted) {
            initStarted = true;
            _loadManagerCancelSettings(rid).then((settings) {
              if (!ctx.mounted) return;
              setDialogState(() {
                hasPin = settings.hasPin;
                requirePin = settings.requirePin;
                loadingSettings = false;
              });
            });
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(LucideIcons.shieldAlert, color: AppColors.destructive, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cancel / Void Order',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.grey.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$shortBillNum • ${customerName ?? 'Guest'} • ${currencyFormatter.format(billAmount)}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Cancellation reason (mandatory for audit):',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: reasonController,
                    enabled: !submitting,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Guest changed mind, Entered by mistake',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (loadingSettings)
                    const Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 8),
                        Text('Checking Manager PIN policy...', style: TextStyle(fontSize: 12)),
                      ],
                    )
                  else if (requirePin) ...[
                    TextField(
                      controller: pinController,
                      enabled: !submitting && hasPin,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Manager PIN (4–6 digits)',
                        hintText: 'Enter Manager PIN',
                        prefixIcon: Icon(LucideIcons.lock, size: 18),
                        border: OutlineInputBorder(),
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                    if (!hasPin)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'ACCESS DENIED: Manager Cancel PIN is not configured yet. Ask Owner/Admin to set it.',
                          style: TextStyle(
                            color: AppColors.destructive,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ] else
                    const Text(
                      'Manager PIN not required by current restaurant policy.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  if (accessDeniedMsg != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.destructive.withOpacity(0.1),
                        border: Border.all(color: AppColors.destructive.withOpacity(0.5)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        accessDeniedMsg!,
                        style: const TextStyle(
                          color: AppColors.destructive,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.pop(ctx, false),
                child: const Text('Back'),
              ),
              ElevatedButton(
                onPressed: (loadingSettings || submitting || (requirePin && !hasPin))
                    ? null
                    : () async {
                        final reason = reasonController.text.trim();
                        if (reason.isEmpty) {
                          setDialogState(() {
                            accessDeniedMsg = 'Please enter a cancellation reason.';
                          });
                          return;
                        }

                        if (requirePin && pinController.text.trim().isEmpty) {
                          setDialogState(() {
                            accessDeniedMsg =
                                'ACCESS DENIED: Manager PIN is required to cancel a bill.';
                          });
                          return;
                        }

                        setDialogState(() {
                          submitting = true;
                          accessDeniedMsg = null;
                        });

                        if (requirePin) {
                          final verifyRes = await _verifyManagerCancelPin(
                            rid,
                            pinController.text,
                          );

                          if (verifyRes.lockedOut) {
                            await _logBillCancellation(
                              rid: rid,
                              orderId: isLocalOnlyOrder ? null : orderId,
                              billNumber: shortBillNum,
                              customerName: customerName,
                              billAmount: billAmount,
                              paymentMethod: paymentMethod,
                              orderStatusBefore: statusBefore,
                              attemptStatus: 'denied',
                              staffId: staffId,
                              staffName: staffName,
                              reason: '$reason (PIN locked out)',
                              isOffline: !ConnectivityService().isOnline.value,
                            );
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              submitting = false;
                              pinController.clear();
                              accessDeniedMsg =
                                  'ACCESS DENIED: Too many wrong PIN attempts. Locked for 5 minutes. Owner has been alerted.';
                            });
                            return;
                          }

                          if (verifyRes.offlineUnavailable) {
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              submitting = false;
                              accessDeniedMsg =
                                  'ACCESS DENIED: Connect to the internet or verify Manager PIN once online before cancelling offline.';
                            });
                            return;
                          }

                          if (verifyRes.errorMessage != null) {
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              submitting = false;
                              accessDeniedMsg =
                                  'ACCESS DENIED: ${verifyRes.errorMessage}';
                            });
                            return;
                          }

                          if (!verifyRes.valid) {
                            await _logBillCancellation(
                              rid: rid,
                              orderId: isLocalOnlyOrder ? null : orderId,
                              billNumber: shortBillNum,
                              customerName: customerName,
                              billAmount: billAmount,
                              paymentMethod: paymentMethod,
                              orderStatusBefore: statusBefore,
                              attemptStatus: 'denied',
                              staffId: staffId,
                              staffName: staffName,
                              reason: reason,
                              isOffline: !ConnectivityService().isOnline.value,
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'ACCESS DENIED: Invalid Manager PIN. Attempt logged.',
                                  ),
                                  backgroundColor: AppColors.destructive,
                                ),
                              );
                            }
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              submitting = false;
                              pinController.clear();
                              accessDeniedMsg =
                                  'ACCESS DENIED: Invalid Manager PIN. This attempt has been logged and sent to the owner.';
                            });
                            return;
                          }
                        }

                        // PIN verified (or PIN policy disabled): execute soft-cancel
                        final nowIso = DateTime.now().toUtc().toIso8601String();
                        final approvedByRole =
                            requirePin ? 'manager_pin' : 'no_pin_policy';
                        var cancelledOnline = false;
                        String? dbErrorMsg;

                        if (!isLocalOnlyOrder && ConnectivityService().isOnline.value) {
                          try {
                            await SupabaseConfig.client.from('orders').update({
                              'status': 'cancelled',
                              'nc_reason': reason,
                              'cancellation_reason': reason,
                              'cancelled_at': nowIso,
                              if (staffId != null && staffId.isNotEmpty)
                                'cancelled_by': staffId,
                              'cancelled_by_name': staffName,
                              'cancel_approved_by': approvedByRole,
                              'updated_at': nowIso,
                            }).eq('id', orderId);

                            await SupabaseConfig.client
                                .from('kitchen_orders')
                                .update({
                              'status': 'cancelled',
                              'bumped_at': nowIso,
                              'updated_at': nowIso,
                            }).eq('order_id', orderId);

                            await SupabaseConfig.client
                                .from('pos_transactions')
                                .update({
                              'status': 'cancelled',
                            }).eq('order_id', orderId);

                            ConnectivityService().reportNetworkSuccess();
                            cancelledOnline = true;
                          } catch (e) {
                            debugPrint('[OrdersScreen] Cancel error: $e');
                            if (_isNetworkError(e)) {
                              ConnectivityService().reportNetworkFailure();
                            } else {
                              dbErrorMsg = e is PostgrestException
                                  ? e.message
                                  : e.toString();
                            }
                          }
                        }

                        if (dbErrorMsg != null) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            submitting = false;
                            accessDeniedMsg = 'Cancellation failed: $dbErrorMsg';
                          });
                          return;
                        }

                        if (!cancelledOnline) {
                          await OfflineSyncManager().enqueueWrite(
                            type: 'order',
                            operation: 'update',
                            payload: {
                              'id': orderId,
                              'status': 'cancelled',
                              'nc_reason': reason,
                              'cancellation_reason': reason,
                              'cancelled_at': nowIso,
                              if (staffId != null && staffId.isNotEmpty)
                                'cancelled_by': staffId,
                              'cancelled_by_name': staffName,
                              'cancel_approved_by': approvedByRole,
                              'updated_at': nowIso,
                            },
                          );
                          await OfflineSyncManager().enqueueWrite(
                            type: 'kitchen_order',
                            operation: 'update',
                            payload: {
                              '_updateByOrderId': orderId,
                              'status': 'cancelled',
                              'bumped_at': nowIso,
                              'updated_at': nowIso,
                            },
                          );
                          await OfflineSyncManager().enqueueWrite(
                            type: 'pos_transaction',
                            operation: 'update',
                            payload: {
                              '_updateByOrderId': orderId,
                              'status': 'cancelled',
                            },
                          );
                          await OfflineSyncManager().upsertLocalMirror(
                            'orders',
                            rid,
                            {
                              'id': orderId,
                              'status': 'cancelled',
                              'nc_reason': reason,
                              'cancellation_reason': reason,
                              'cancelled_at': nowIso,
                              'cancel_approved_by': approvedByRole,
                              'updated_at': nowIso,
                            },
                          );
                        }

                        await _logBillCancellation(
                          rid: rid,
                          orderId: orderId,
                          billNumber: shortBillNum,
                          customerName: customerName,
                          billAmount: billAmount,
                          paymentMethod: paymentMethod,
                          orderStatusBefore: statusBefore,
                          attemptStatus: 'approved',
                          staffId: staffId,
                          staffName: staffName,
                          approvedByRole: approvedByRole,
                          reason: reason,
                          isOffline: !cancelledOnline,
                        );

                        cancelledOnlineResult = cancelledOnline;
                        if (ctx.mounted) {
                          Navigator.pop(ctx, true);
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.destructive),
                child: submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Void Order', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );

    reasonController.dispose();
    pinController.dispose();

    if (confirmed == true) {
      _loadOrders(silent: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cancelledOnlineResult
                ? 'Order has been cancelled / voided'
                : 'Cancellation queued offline',
          ),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
  }
}
