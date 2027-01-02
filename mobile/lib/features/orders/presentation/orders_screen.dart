import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/theme/app_theme.dart';
import '../../security/presentation/widgets/bill_cancellation_logs_sheet.dart';
import '../data/orders_bill_actions.dart';
import 'widgets/edit_order_modal.dart';
import 'widgets/manager_pin_cancel_dialog.dart';
import 'widgets/order_card.dart';
import 'widgets/orders_filter_bar.dart';
import 'widgets/owner_toast_overlay.dart';
import 'widgets/qr_approval_queue_banner.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final TextEditingController _searchController = TextEditingController();
  final OwnerToastController _ownerToastController = OwnerToastController();

  List<Map<String, dynamic>> _orders = [];
  bool _isLoading = true;
  bool _isChannelHealthy = false;
  bool _isOnline = true;

  String _selectedStatus = 'all';
  String _dateFilter = 'today';
  String _sourceFilter = 'all';
  String _sortBy = 'newest';

  final Set<String> _busyQrOrderIds = <String>{};
  final Set<String> _seenNotificationIds = <String>{};
  final Map<String, int> _recentToastSignatures = <String, int>{};

  RealtimeChannel? _realtimeChannel;
  Timer? _resubscribeTimer;
  Timer? _reloadDebounceTimer;
  int _resubscribeAttempt = 0;

  @override
  void initState() {
    super.initState();
    _isOnline = ConnectivityService().isOnline.value;
    ConnectivityService().isOnline.addListener(_onConnectivityChanged);
    ConnectivityService().wakeRevision.addListener(_onWake);
    _loadOrders();
    _setupRealtime();
  }

  @override
  void dispose() {
    ConnectivityService().isOnline.removeListener(_onConnectivityChanged);
    ConnectivityService().wakeRevision.removeListener(_onWake);
    _resubscribeTimer?.cancel();
    _reloadDebounceTimer?.cancel();
    _disposeChannel();
    _ownerToastController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String get _restaurantId => AccessController().restaurantId?.trim() ?? '';

  String get _restaurantName {
    final name = AccessController().restaurantName?.trim() ?? '';
    return name.isNotEmpty ? name : 'SwadeshiPOS';
  }

  bool get _canViewRevenue {
    final a = AccessController();
    return a.isAdmin ||
        a.isSuperAdmin ||
        a.hasPermission('reports.view') ||
        a.hasPermission('analytics.view') ||
        a.hasPermission('orders.revenue');
  }

  bool get _canExport {
    final a = AccessController();
    return a.isAdmin ||
        a.isSuperAdmin ||
        a.hasPermission('orders.export') ||
        a.hasPermission('reports.export') ||
        a.hasPermission('reports.view');
  }

  bool get _canViewCancelLogs {
    final a = AccessController();
    return a.isAdmin ||
        a.isSuperAdmin ||
        a.hasPermission('security.view') ||
        a.hasPermission('bill_cancellations.view') ||
        a.hasPermission('orders.cancel');
  }

  bool get _canManagePriority {
    final a = AccessController();
    return a.isAdmin ||
        a.isSuperAdmin ||
        a.hasPermission('orders.manage') ||
        a.hasPermission('orders.update');
  }

  String get _dateRangeLabel {
    for (final entry in OrdersFilterBar.dateOptions) {
      if (entry.key == _dateFilter) return entry.value;
    }
    return _dateFilter;
  }

  // ─── Connectivity, Realtime & Wake Recovery ───────────────────────────────

  void _onConnectivityChanged() {
    if (!mounted) return;
    final online = ConnectivityService().isOnline.value;
    setState(() => _isOnline = online);
    if (online) {
      _resubscribeAttempt = 0;
      _setupRealtime();
      _loadOrders(silent: true);
    }
  }

  void _onWake() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (!_isChannelHealthy || _realtimeChannel == null) {
      _resubscribeTimer?.cancel();
      _resubscribeAttempt = 0;
      _setupRealtime();
    }
    _loadOrders(silent: true);
  }

  void _disposeChannel() {
    final ch = _realtimeChannel;
    _realtimeChannel = null;
    _isChannelHealthy = false;
    if (ch != null) {
      try {
        SupabaseConfig.client.removeChannel(ch);
      } catch (_) {
        try {
          ch.unsubscribe();
        } catch (_) {}
      }
    }
  }

  void _scheduleResubscribe() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (_resubscribeTimer?.isActive ?? false) return;
    const delays = [2, 5, 15];
    final delaySec = delays[_resubscribeAttempt.clamp(0, delays.length - 1)];
    _resubscribeAttempt++;
    _resubscribeTimer = Timer(Duration(seconds: delaySec), () {
      if (!mounted || !ConnectivityService().isOnline.value) return;
      _setupRealtime();
    });
  }

  void _scheduleReload() {
    _reloadDebounceTimer?.cancel();
    _reloadDebounceTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _loadOrders(silent: true);
    });
  }

  void _setupRealtime() {
    final rid = _restaurantId;
    if (rid.isEmpty) return;
    _resubscribeTimer?.cancel();
    _disposeChannel();

    try {
      late final RealtimeChannel thisChannel;
      thisChannel = SupabaseConfig.client
          .channel('orders:live:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (payload) {
              if (!mounted || !identical(thisChannel, _realtimeChannel)) return;
              _applyRealtimeOrderEvent(payload);
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'kitchen_orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (payload) {
              if (!mounted || !identical(thisChannel, _realtimeChannel)) return;
              // DB trigger mirrors orders updates; only fallback-refetch on terminal/ready transitions
              final nextStatus = (payload.newRecord['status'] ?? '')
                  .toString()
                  .toLowerCase()
                  .trim();
              if (payload.eventType == PostgresChangeEvent.delete ||
                  nextStatus == 'ready' ||
                  nextStatus == 'completed' ||
                  nextStatus == 'cancelled') {
                _scheduleReload();
              }
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'owner_notifications',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (payload) {
              if (!mounted || !identical(thisChannel, _realtimeChannel)) return;
              _handleOwnerNotification(payload.newRecord);
            },
          );

      _realtimeChannel = thisChannel;
      thisChannel.subscribe((status, error) {
        if (!mounted || !identical(thisChannel, _realtimeChannel)) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          setState(() => _isChannelHealthy = true);
          _resubscribeAttempt = 0;
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          setState(() => _isChannelHealthy = false);
          debugPrint('[OrdersScreen] Realtime $status: $error');
          _scheduleResubscribe();
        }
      });
    } catch (e) {
      debugPrint('[OrdersScreen] Realtime setup error: $e');
      if (mounted) setState(() => _isChannelHealthy = false);
      _scheduleResubscribe();
    }
  }

  void _handleOwnerNotification(Map<String, dynamic> record) {
    final id = record['id']?.toString().trim() ?? '';
    final type = (record['type'] ?? '').toString().toLowerCase().trim();
    if (type != 'bill_cancel_denied' &&
        type != 'bill_cancelled' &&
        type != 'bill_cancel_approved') {
      return;
    }
    if (id.isNotEmpty && !_seenNotificationIds.add(id)) return;
    if (_seenNotificationIds.length > 200) {
      _seenNotificationIds.remove(_seenNotificationIds.first);
    }

    final title = (record['title'] ?? '').toString().trim();
    final message = (record['message'] ?? '').toString().trim();
    if (title.isEmpty && message.isEmpty) return;

    _showOwnerToast(
      title.isNotEmpty ? title : 'Security Alert',
      message,
      type == 'bill_cancel_denied',
    );
  }

  void _showOwnerToast(String title, String message, bool isError) {
    if (!mounted) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _recentToastSignatures.removeWhere((_, ts) => nowMs - ts > 15000);
    final sig = '${title.trim().toLowerCase()}|${message.trim().toLowerCase()}';
    final lastTs = _recentToastSignatures[sig];
    if (lastTs != null && nowMs - lastTs < 8000) return;
    _recentToastSignatures[sig] = nowMs;

    OwnerToastOverlay.show(
      context,
      title: title,
      message: message,
      isError: isError,
      controller: _ownerToastController,
    );
  }

  // ─── Data Loading & Filtering ─────────────────────────────────────────────

  ({DateTime? startUtc, DateTime? endUtc}) _dateBounds() {
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day).toUtc();
    return switch (_dateFilter) {
      'today' => (startUtc: startOfToday, endUtc: null),
      'yesterday' => (
          startUtc: DateTime(now.year, now.month, now.day - 1).toUtc(),
          endUtc: startOfToday,
        ),
      'last7days' => (
          startUtc: DateTime(now.year, now.month, now.day - 6).toUtc(),
          endUtc: null,
        ),
      'last30days' => (
          startUtc: DateTime(now.year, now.month, now.day - 29).toUtc(),
          endUtc: null,
        ),
      'lastMonth' => (
          startUtc: DateTime(now.year, now.month - 1, 1).toUtc(),
          endUtc: DateTime(now.year, now.month, 1).toUtc(),
        ),
      _ => (startUtc: null, endUtc: null),
    };
  }

  bool _matchesOrderFilters(Map<String, dynamic> row) {
    if (_sourceFilter != 'all' &&
        (row['source'] ?? '').toString().toLowerCase() !=
            _sourceFilter.toLowerCase()) {
      return false;
    }
    final bounds = _dateBounds();
    if (bounds.startUtc == null && bounds.endUtc == null) return true;
    final created = DateTime.tryParse(row['created_at']?.toString() ?? '');
    if (created == null) return true;
    final utc = created.toUtc();
    if (bounds.startUtc != null && utc.isBefore(bounds.startUtc!)) return false;
    if (bounds.endUtc != null && !utc.isBefore(bounds.endUtc!)) return false;
    return true;
  }

  void _applyRealtimeOrderEvent(PostgresChangePayload payload) {
    if (!mounted) return;
    final eventType = payload.eventType;
    if (eventType == PostgresChangeEvent.delete) {
      final id = payload.oldRecord['id']?.toString();
      if (id == null || id.isEmpty) {
        _scheduleReload();
        return;
      }
      setState(() {
        _orders = _orders.where((o) => o['id']?.toString() != id).toList();
      });
      return;
    }

    final newRec = Map<String, dynamic>.from(payload.newRecord);
    final id = newRec['id']?.toString();
    if (id == null || id.isEmpty) {
      _scheduleReload();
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
    } else if (matches) {
      updated.insert(0, newRec);
    } else {
      return;
    }

    setState(() => _orders = updated);
  }

  void _patchLocalOrder(String orderId, Map<String, dynamic> patch) {
    if (!mounted || orderId.isEmpty) return;
    final idx = _orders.indexWhere((o) => o['id']?.toString() == orderId);
    if (idx == -1) return;
    final next = List<Map<String, dynamic>>.from(_orders);
    next[idx] = {...next[idx], ...patch};
    setState(() => _orders = next);
  }

  Future<void> _loadOrders({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
    final rid = _restaurantId;
    if (rid.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    List<Map<String, dynamic>> serverOrders = [];
    var loadedFromServer = false;
    if (ConnectivityService().isOnline.value) {
      try {
        final bounds = _dateBounds();
        var query = SupabaseConfig.client
            .from('orders')
            .select('*')
            .eq('restaurant_id', rid);
        if (bounds.startUtc != null) {
          query = query.gte('created_at', bounds.startUtc!.toIso8601String());
        }
        if (bounds.endUtc != null) {
          query = query.lt('created_at', bounds.endUtc!.toIso8601String());
        }
        if (_sourceFilter != 'all') {
          query = query.eq('source', _sourceFilter);
        }

        final limit = _dateFilter == 'today' ? 200 : 300;
        final res = await SupabaseConfig.runRead(
          () => query.order('created_at', ascending: false).limit(limit),
        );
        serverOrders = List<Map<String, dynamic>>.from(res);
        loadedFromServer = true;
        if (_dateFilter == 'today' && _sourceFilter == 'all') {
          unawaited(
            OfflineSyncManager()
                .saveSnapshot('orders', rid, serverOrders)
                .catchError((Object e) {
              debugPrint('[OrdersScreen] Snapshot save note: $e');
            }),
          );
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[OrdersScreen] Load error: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!loadedFromServer) {
      serverOrders = await OfflineSyncManager().loadSnapshot('orders', rid);
    }
    final merged =
        await OfflineSyncManager().mergeWithMirrors('orders', rid, serverOrders);
    final filteredRange = merged.where(_matchesOrderFilters).toList();

    if (!mounted) return;
    setState(() {
      _orders = filteredRange;
      _isLoading = false;
    });
  }

  // ─── Derived Metrics & Lists ──────────────────────────────────────────────

  // Memoized derived order aggregates to avoid 5 full scans + sort per build().
  List<Map<String, dynamic>>? _memoOrdersRef;
  String? _memoStatusFilter;
  String? _memoSortBy;
  String? _memoQuery;
  Map<String, int> _memoStatusCounts = const {};
  int _memoPendingApprovalCount = 0;
  int _memoActiveCount = 0;
  int _memoCompletedCount = 0;
  double _memoRevenue = 0;
  List<Map<String, dynamic>> _memoFilteredOrders = const [];

  void _ensureOrdersMemo() {
    final q = _searchController.text.trim().toLowerCase();
    if (identical(_memoOrdersRef, _orders) &&
        _memoStatusFilter == _selectedStatus &&
        _memoSortBy == _sortBy &&
        _memoQuery == q) {
      return;
    }
    final ordersChanged = !identical(_memoOrdersRef, _orders);
    _memoOrdersRef = _orders;
    _memoStatusFilter = _selectedStatus;
    _memoSortBy = _sortBy;
    _memoQuery = q;

    if (ordersChanged) {
      final counts = <String, int>{
        'all': _orders.length,
        'pending': 0,
        'preparing': 0,
        'ready': 0,
        'completed': 0,
        'held': 0,
        'cancelled': 0,
        'pay_later': 0,
        'pending_approval': 0,
      };
      var pendingApproval = 0;
      var active = 0;
      var completed = 0;
      var revenue = 0.0;
      for (final o in _orders) {
        final s = (o['status'] ?? '').toString().toLowerCase().trim();
        final pm = (o['payment_method'] ?? '').toString().toLowerCase().trim();
        final type = (o['order_type'] ?? '').toString().toLowerCase();
        if (s == 'new' || s == 'pending' || s == 'confirmed') {
          counts['pending'] = (counts['pending'] ?? 0) + 1;
          active++;
        } else if (s == 'cooking' || s == 'preparing') {
          counts['preparing'] = (counts['preparing'] ?? 0) + 1;
          active++;
        } else {
          if (counts.containsKey(s)) {
            counts[s] = (counts[s] ?? 0) + 1;
          }
          if (s == 'ready' || s == 'held' || s == 'pending_approval') {
            active++;
          }
        }
        if (s == 'pending_approval') pendingApproval++;
        if (s == 'completed') {
          completed++;
          if (type != 'nc' && type != 'non-chargeable') {
            final v = o['total'] ?? o['total_amount'];
            revenue += v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0;
          }
        }
        if (pm == 'pay_later' && s != 'cancelled') {
          counts['pay_later'] = (counts['pay_later'] ?? 0) + 1;
        }
      }
      _memoStatusCounts = counts;
      _memoPendingApprovalCount = pendingApproval;
      _memoActiveCount = active;
      _memoCompletedCount = completed;
      _memoRevenue = revenue;
    }

    final list = _orders.where((o) {
      final status = (o['status'] ?? '').toString().toLowerCase().trim();
      final pm = (o['payment_method'] ?? '').toString().toLowerCase().trim();
      if (_selectedStatus == 'pay_later') {
        if (pm != 'pay_later' || status == 'cancelled') return false;
      } else if (_selectedStatus == 'pending') {
        if (status != 'pending' && status != 'new' && status != 'confirmed') {
          return false;
        }
      } else if (_selectedStatus == 'preparing') {
        if (status != 'preparing' && status != 'cooking') return false;
      } else if (_selectedStatus != 'all' && status != _selectedStatus) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay = [
          o['id'],
          o['order_number'],
          o['customer_name'],
          o['entity_name'],
          o['table_name'],
          o['customer_phone'],
          o['Customer_MobileNumber'],
          o['source'],
        ].map((v) => (v ?? '').toString().toLowerCase()).join(' ');
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      if (_sortBy == 'oldest') {
        return (a['created_at'] ?? '')
            .toString()
            .compareTo((b['created_at'] ?? '').toString());
      }
      if (_sortBy == 'highest') {
        final ta = (a['total'] is num) ? (a['total'] as num).toDouble() : 0.0;
        final tb = (b['total'] is num) ? (b['total'] as num).toDouble() : 0.0;
        return tb.compareTo(ta);
      }
      return (b['created_at'] ?? '')
          .toString()
          .compareTo((a['created_at'] ?? '').toString());
    });
    _memoFilteredOrders = list;
  }

  Map<String, int> get _statusCounts {
    _ensureOrdersMemo();
    return _memoStatusCounts;
  }

  int get _pendingApprovalCount {
    _ensureOrdersMemo();
    return _memoPendingApprovalCount;
  }

  int get _activeCount {
    _ensureOrdersMemo();
    return _memoActiveCount;
  }

  int get _completedCount {
    _ensureOrdersMemo();
    return _memoCompletedCount;
  }

  double get _revenue {
    _ensureOrdersMemo();
    return _memoRevenue;
  }

  List<Map<String, dynamic>> get _filteredOrders {
    _ensureOrdersMemo();
    return _memoFilteredOrders;
  }

  void _clearFilters() {
    final reloadNeeded = _sourceFilter != 'all' || _dateFilter != 'today';
    setState(() {
      _searchController.clear();
      _sourceFilter = 'all';
      _dateFilter = 'today';
      _selectedStatus = 'all';
    });
    if (reloadNeeded) _loadOrders();
  }

  // ─── Actions ──────────────────────────────────────────────────────────────

  void _showSnack(String msg, {Color bg = AppColors.available}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: bg,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _manageQrOrder(
    String orderId,
    String action, {
    String? rejectedReason,
  }) async {
    if (!ConnectivityService().isOnline.value) {
      _showSnack(
        'QR order actions require an internet connection.',
        bg: AppColors.warning,
      );
      return;
    }

    setState(() => _busyQrOrderIds.add(orderId));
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
      // Optimistic patch matching manage-qr-order server state + silent reconcile
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final qrPatch = switch (action) {
        'accept' => <String, dynamic>{
            'status': 'confirmed',
            'kitchen_status': 'new',
            'updated_at': nowIso,
          },
        'reject' || 'cancel' => <String, dynamic>{
            'status': 'cancelled',
            'kitchen_status': 'cancelled',
            'updated_at': nowIso,
          },
        'mark_served' => <String, dynamic>{
            'status': 'completed',
            'kitchen_status': 'served',
            'updated_at': nowIso,
          },
        _ => null,
      };
      if (qrPatch != null) {
        _patchLocalOrder(orderId, qrPatch);
      }
      unawaited(_loadOrders(silent: true));
      final msg = switch (action) {
        'accept' => 'QR order approved & sent to kitchen',
        'reject' => 'QR order rejected',
        'mark_served' => 'QR order marked served',
        _ => 'QR order updated',
      };
      _showSnack(
        msg,
        bg: action == 'reject' ? AppColors.destructive : AppColors.available,
      );
    } catch (e) {
      _showSnack('QR order action failed: $e', bg: AppColors.destructive);
    } finally {
      if (mounted) setState(() => _busyQrOrderIds.remove(orderId));
    }
  }

  Future<void> _promptRejectQrOrder(Map<String, dynamic> order) async {
    final orderId = order['id']?.toString() ?? '';
    if (orderId.isEmpty) return;
    var preset = QrApprovalQueueBanner.rejectReasons.first;
    final otherCtrl = TextEditingController();
    String? errorText;

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            'Reject QR Order',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: preset,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Reason'),
                items: QrApprovalQueueBanner.rejectReasons
                    .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => preset = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: otherCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: preset == 'Other'
                      ? 'Specify reason *'
                      : 'Additional note (optional)',
                  errorText: errorText,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.destructive,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final custom = otherCtrl.text.trim();
                if (preset == 'Other' && custom.isEmpty) {
                  setDlg(() => errorText = 'Please enter a rejection reason');
                  return;
                }
                final finalReason = preset == 'Other'
                    ? custom
                    : (custom.isNotEmpty ? '$preset: $custom' : preset);
                Navigator.pop(ctx, finalReason);
              },
              child: const Text('Reject Order'),
            ),
          ],
        ),
      ),
    );
    otherCtrl.dispose();
    if (reason != null && reason.isNotEmpty) {
      await _manageQrOrder(orderId, 'reject', rejectedReason: reason);
    }
  }

  Future<void> _updateOrderStatus(String orderId, String newStatus) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rid = _restaurantId;
    var onlineOk = false;

    // Optimistic <50ms UI update before network round-trip
    _patchLocalOrder(orderId, {'status': newStatus, 'updated_at': nowIso});

    if (ConnectivityService().isOnline.value) {
      try {
        final koUpdate = <String, dynamic>{'status': newStatus};
        if (newStatus == 'completed' || newStatus == 'cancelled') {
          koUpdate['bumped_at'] = nowIso;
        } else if (newStatus == 'pending' || newStatus == 'new') {
          koUpdate['bumped_at'] = null;
        }
        // Update parent order first to avoid lock-order deadlocks with bidirectional triggers
        await SupabaseConfig.client
            .from('orders')
            .update({'status': newStatus, 'updated_at': nowIso})
            .eq('id', orderId);
        await SupabaseConfig.client
            .from('kitchen_orders')
            .update(koUpdate)
            .eq('order_id', orderId);
        ConnectivityService().reportNetworkSuccess();
        onlineOk = true;
      } catch (e) {
        debugPrint('[OrdersScreen] Status update fallback: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!onlineOk) {
      await Future.wait<void>([
        OfflineSyncManager().enqueueWrite(
          type: 'order',
          operation: 'update',
          payload: {'id': orderId, 'status': newStatus, 'updated_at': nowIso},
        ),
        OfflineSyncManager().enqueueWrite(
          type: 'kitchen_order',
          operation: 'update',
          payload: {
            '_updateByOrderId': orderId,
            'status': newStatus,
            if (newStatus == 'completed' || newStatus == 'cancelled')
              'bumped_at': nowIso
            else if (newStatus == 'pending' || newStatus == 'new')
              'bumped_at': null,
          },
        ),
        if (rid.isNotEmpty)
          OfflineSyncManager().upsertLocalMirror(
            'orders',
            rid,
            {'id': orderId, 'status': newStatus, 'updated_at': nowIso},
          ),
      ]);
    }

    unawaited(_loadOrders(silent: true));
    _showSnack(
      onlineOk
          ? 'Order updated to ${orderStatusLabel(newStatus)}'
          : '${orderStatusLabel(newStatus)} queued offline',
      bg: onlineOk ? AppColors.available : AppColors.warning,
    );
  }

  Future<void> _updateOrderPriority(String orderId, String priority) async {
    if (!_canManagePriority) {
      _showSnack(
        'Access denied: orders manage permission required',
        bg: AppColors.destructive,
      );
      return;
    }
    final rid = _restaurantId;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    var onlineOk = false;

    // Optimistic <50ms UI update before network round-trip
    _patchLocalOrder(orderId, {'priority': priority, 'updated_at': nowIso});

    if (ConnectivityService().isOnline.value) {
      try {
        // Update parent order first to avoid lock-order deadlocks with bidirectional triggers
        await SupabaseConfig.client
            .from('orders')
            .update({'priority': priority, 'updated_at': nowIso})
            .eq('id', orderId);
        await SupabaseConfig.client
            .from('kitchen_orders')
            .update({'priority': priority})
            .eq('order_id', orderId);
        ConnectivityService().reportNetworkSuccess();
        onlineOk = true;
      } catch (e) {
        debugPrint('[OrdersScreen] Priority update error: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!onlineOk) {
      await Future.wait<void>([
        OfflineSyncManager().enqueueWrite(
          type: 'order',
          operation: 'update',
          payload: {'id': orderId, 'priority': priority, 'updated_at': nowIso},
        ),
        OfflineSyncManager().enqueueWrite(
          type: 'kitchen_order',
          operation: 'update',
          payload: {'_updateByOrderId': orderId, 'priority': priority},
        ),
        if (rid.isNotEmpty)
          OfflineSyncManager().upsertLocalMirror(
            'orders',
            rid,
            {'id': orderId, 'priority': priority, 'updated_at': nowIso},
          ),
      ]);
    }

    unawaited(_loadOrders(silent: true));
    _showSnack(
      onlineOk
          ? 'Priority set to ${priority.toUpperCase()}'
          : 'Priority change queued offline',
      bg: onlineOk ? AppColors.available : AppColors.warning,
    );
  }

  void _openEditModal(Map<String, dynamic> order) {
    final rid = (order['restaurant_id']?.toString().trim().isNotEmpty == true)
        ? order['restaurant_id'].toString().trim()
        : _restaurantId;
    EditOrderModal.show(
      context,
      order: order,
      restaurantId: rid,
      onRequestCancelOrder: () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openCancelDialog(order);
        });
      },
      onSaved: () => unawaited(_loadOrders(silent: true)),
    );
  }

  void _openCancelDialog(Map<String, dynamic> order) {
    final rid = (order['restaurant_id']?.toString().trim().isNotEmpty == true)
        ? order['restaurant_id'].toString().trim()
        : _restaurantId;
    final orderId = order['id']?.toString() ?? '';
    final itemsSummary = parseOrderItems(order).map((item) {
      final qty = item.quantity == item.quantity.roundToDouble()
          ? item.quantity.toInt().toString()
          : item.quantity.toString();
      return '${qty}x ${item.name}';
    }).toList();

    ManagerPinCancelDialog.show(
      context,
      order: order,
      restaurantId: rid,
      itemsSummary: itemsSummary,
      onNotifyToast: _showOwnerToast,
      onCancelled: () {
        if (orderId.isNotEmpty) {
          _patchLocalOrder(orderId, {
            'status': 'cancelled',
            'cancelled_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
        unawaited(_loadOrders(silent: true));
      },
    );
  }

  void _openBillPreview(Map<String, dynamic> order) {
    openBillPreviewAndSettle(
      context,
      order: order,
      restaurantName: _restaurantName,
      onSettled: () => unawaited(_loadOrders(silent: true)),
      onEditRequested: () => _openEditModal(order),
    );
  }

  void _handleCompleteOrder(Map<String, dynamic> order) {
    final id = order['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final payStatus = (order['payment_status'] ?? '').toString().toLowerCase().trim();
    final payMethod = (order['payment_method'] ?? '').toString().toLowerCase().trim();
    if (payStatus != 'paid' && payMethod.isEmpty) {
      _openBillPreview(order);
      return;
    }
    _updateOrderStatus(id, 'completed');
  }

  Future<void> _handleRemindOrder(Map<String, dynamic> order) async {
    final ok = await sendPayLaterReminder(order);
    _showSnack(
      ok
          ? 'Payment reminder sent via WhatsApp'
          : 'Could not send reminder. Check customer phone & connection.',
      bg: ok ? AppColors.available : AppColors.destructive,
    );
  }

  // ─── UI Builders ──────────────────────────────────────────────────────────

  Widget _buildHeader(BuildContext context, List<Map<String, dynamic>> filtered) {
    final dotColor = !_isOnline
        ? const Color(0xFFEF4444)
        : (_isChannelHealthy ? const Color(0xFF22C55E) : const Color(0xFFF59E0B));
    final dotLabel = !_isOnline
        ? 'Offline'
        : (_isChannelHealthy ? 'Live' : 'Syncing');

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF1D4ED8),
            Color(0xFF4F46E5),
            Color(0xFFEA580C),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  LucideIcons.sparkles,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Orders Management',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: dotColor.withValues(alpha: 0.65),
                                blurRadius: 5,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$dotLabel • $_restaurantName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_canViewCancelLogs)
                IconButton(
                  tooltip: 'Bill Cancellation Logs',
                  onPressed: () => BillCancellationLogsSheet.show(context),
                  icon: const Icon(
                    LucideIcons.shieldAlert,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              IconButton(
                tooltip: 'Refresh Orders',
                onPressed: () => _loadOrders(),
                icon: const Icon(
                  LucideIcons.refreshCw,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              if (_canExport)
                IconButton(
                  tooltip: 'Export CSV',
                  onPressed: () => copyOrdersExportToClipboard(
                    context,
                    filtered,
                    dateRangeLabel: _dateRangeLabel,
                  ),
                  icon: const Icon(
                    LucideIcons.download,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order) {
    final id = order['id']?.toString() ?? '';
    final status = (order['status'] ?? '').toString().toLowerCase().trim();
    return OrderCard(
      order: order,
      canManagePriority: _canManagePriority,
      onTap: (status == 'pending_approval' || status == 'cancelled')
          ? null
          : () => _openBillPreview(order),
      onEdit: () => _openEditModal(order),
      onPrint: () => _openBillPreview(order),
      onComplete: () => _handleCompleteOrder(order),
      onRevert: () => _updateOrderStatus(id, 'pending'),
      onRemind: () => _handleRemindOrder(order),
      onApprove: () => _manageQrOrder(id, 'accept'),
      onReject: () => _promptRejectQrOrder(order),
      onCancelOrDelete: () => _openCancelDialog(order),
      onPriorityChanged: (p) => _updateOrderPriority(id, p),
    );
  }

  Widget _buildEmptyState() {
    final hasFilters = _searchController.text.trim().isNotEmpty ||
        _sourceFilter != 'all' ||
        _dateFilter != 'today' ||
        _selectedStatus != 'all';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            LucideIcons.clipboardList,
            size: 40,
            color: context.mutedTextColor.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 12),
          Text(
            'No orders found',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'No orders matching current filters.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: context.mutedTextColor,
            ),
          ),
          if (hasFilters) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(LucideIcons.rotateCcw, size: 14),
              label: const Text('Clear Filters'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredOrders;
    final screenW = MediaQuery.sizeOf(context).width;
    final isTwoCol = screenW >= 700;

    return Scaffold(
      backgroundColor: context.bgColor,
      body: Column(
        children: [
          _buildHeader(context, filtered),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadOrders,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                      child: QrApprovalQueueBanner(
                        orders: _orders,
                        busyOrderIds: _busyQrOrderIds,
                        onAccept: (id) => _manageQrOrder(id, 'accept'),
                        onReject: (id, reason) => _manageQrOrder(
                          id,
                          'reject',
                          rejectedReason: reason,
                        ),
                        onMarkServed: (id) => _manageQrOrder(id, 'mark_served'),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: OrdersFilterBar(
                        activeCount: _activeCount,
                        completedCount: _completedCount,
                        totalCount: _orders.length,
                        revenue: _revenue,
                        showRevenue: _canViewRevenue,
                        searchController: _searchController,
                        onSearchChanged: (_) => setState(() {}),
                        sourceFilter: _sourceFilter,
                        onSourceChanged: (v) {
                          setState(() => _sourceFilter = v);
                          _loadOrders();
                        },
                        dateFilter: _dateFilter,
                        onDateChanged: (v) {
                          setState(() => _dateFilter = v);
                          _loadOrders();
                        },
                        selectedStatus: _selectedStatus,
                        statusCounts: _statusCounts,
                        onStatusChanged: (v) =>
                            setState(() => _selectedStatus = v),
                        sortBy: _sortBy,
                        onSortChanged: (v) => setState(() => _sortBy = v),
                        showingCount: filtered.length,
                        onClearFilters: _clearFilters,
                        pendingApprovalCount: _pendingApprovalCount,
                        onExport: _canExport
                            ? () => copyOrdersExportToClipboard(
                                  context,
                                  filtered,
                                  dateRangeLabel: _dateRangeLabel,
                                )
                            : null,
                      ),
                    ),
                  ),
                  if (_isLoading && _orders.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (filtered.isEmpty)
                    SliverToBoxAdapter(child: _buildEmptyState())
                  else if (isTwoCol)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                      sliver: SliverList.separated(
                        itemCount: (filtered.length / 2).ceil(),
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, rowIdx) {
                          final left = filtered[rowIdx * 2];
                          final rightIdx = rowIdx * 2 + 1;
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _buildOrderCard(left)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: rightIdx < filtered.length
                                    ? _buildOrderCard(filtered[rightIdx])
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          );
                        },
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                      sliver: SliverList.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) => _buildOrderCard(filtered[idx]),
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
