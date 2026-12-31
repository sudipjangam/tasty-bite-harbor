import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/offline/offline_sync_manager.dart';
import '../../../../core/security/manager_pin_helper.dart';
import '../../../../core/theme/app_theme.dart';

typedef ManagerCancelToastCallback = void Function(
  String title,
  String message,
  bool isError,
);

/// Modal dialog enforcing Manager PIN authorization, audit logging, and
/// real-time owner alerts for ALL bill cancellations (matching web
/// `ManagerPinCancelModal.tsx`).
class ManagerPinCancelDialog extends StatefulWidget {
  final Map<String, dynamic> order;
  final String restaurantId;
  final List<String> itemsSummary;
  final VoidCallback? onCancelled;
  final ManagerCancelToastCallback? onNotifyToast;

  const ManagerPinCancelDialog({
    super.key,
    required this.order,
    required this.restaurantId,
    this.itemsSummary = const [],
    this.onCancelled,
    this.onNotifyToast,
  });

  static Future<bool> show(
    BuildContext context, {
    required Map<String, dynamic> order,
    required String restaurantId,
    List<String> itemsSummary = const [],
    VoidCallback? onCancelled,
    ManagerCancelToastCallback? onNotifyToast,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManagerPinCancelDialog(
        order: order,
        restaurantId: restaurantId,
        itemsSummary: itemsSummary,
        onCancelled: onCancelled,
        onNotifyToast: onNotifyToast,
      ),
    );
    return res == true;
  }

  @override
  State<ManagerPinCancelDialog> createState() => _ManagerPinCancelDialogState();
}

class _ManagerPinCancelDialogState extends State<ManagerPinCancelDialog> {
  static const _uuid = Uuid();
  static const _dedupeWindowMs = 3000;
  static final Map<String, int> _recentLogTimestamps = {};

  final _customReasonController = TextEditingController();
  final _pinController = TextEditingController();
  final _newPinSetupController = TextEditingController();

  String _reasonPreset = 'Wrong items punched';
  bool _loadingSettings = true;
  bool _hasPin = true;
  bool _requirePin = true;
  bool _submitting = false;
  bool _settingPin = false;
  bool _obscurePin = true;
  bool _obscureNewPin = true;
  String? _accessDeniedMsg;

  String get _orderId => widget.order['id']?.toString() ?? '';
  String? get _kitchenOrderId {
    final v = widget.order['kitchen_order_id']?.toString().trim();
    return (v != null && v.isNotEmpty) ? v : null;
  }

  bool get _isLocalOnlyOrder => widget.order['_offline'] == true;

  bool get _isOwnerOrAdmin {
    final access = AccessController();
    return access.isAdmin || access.isSuperAdmin;
  }

  String get _staffName {
    final s = AccessController().serverName?.trim();
    return (s != null && s.isNotEmpty) ? s : 'Cashier';
  }

  String? get _staffId {
    final id = AccessController().userId?.trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  String get _billNumber {
    final ordNum = widget.order['order_number']?.toString().trim() ?? '';
    if (ordNum.isNotEmpty) return '#$ordNum';
    if (_orderId.length > 8) return '#${_orderId.substring(0, 8)}';
    return _orderId.isNotEmpty ? '#$_orderId' : 'Bill';
  }

  String? get _tableName {
    final raw = (widget.order['table_name'] ?? widget.order['entity_name'])
        ?.toString()
        .trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  String? get _customerName {
    final raw = widget.order['customer_name']?.toString().trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  String get _resolvedBillLabel {
    final tbl = _tableName;
    final numLabel = _billNumber;
    if (tbl != null && !numLabel.toLowerCase().contains(tbl.toLowerCase())) {
      return '$tbl · $numLabel';
    }
    return tbl ?? _customerName ?? numLabel;
  }

  String get _resolvedLogBillNumber {
    final tbl = _tableName;
    final numLabel = _billNumber;
    if (tbl != null && !numLabel.toLowerCase().contains(tbl.toLowerCase())) {
      return '$tbl ($numLabel)';
    }
    return numLabel.isNotEmpty ? numLabel : (tbl ?? 'Bill');
  }

  double get _billAmount {
    final raw = widget.order['total'];
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '0') ?? 0.0;
  }

  String? get _paymentMethod {
    final raw = widget.order['payment_method']?.toString().trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  String? get _orderStatus {
    final raw = widget.order['status']?.toString().trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  String get _itemsSummaryText {
    if (widget.itemsSummary.isNotEmpty) {
      return widget.itemsSummary
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .join(', ');
    }
    final rawItems = widget.order['items'];
    if (rawItems is List) {
      return rawItems
          .map((e) {
            if (e is Map) {
              final qty = e['quantity'] ?? 1;
              final name = e['name'] ?? e['item_name'] ?? '';
              return name.toString().isNotEmpty ? '${qty}x $name' : '';
            }
            return e.toString().trim();
          })
          .where((e) => e.isNotEmpty)
          .join(', ');
    }
    return '';
  }

  String get _effectiveReason {
    final custom = _customReasonController.text.trim();
    if (_reasonPreset == 'Other') {
      return custom.isNotEmpty ? custom : 'Other';
    }
    return custom.isNotEmpty ? '$_reasonPreset — $custom' : _reasonPreset;
  }

  @override
  void initState() {
    super.initState();
    _loadCancelSettings();
  }

  @override
  void dispose() {
    _customReasonController.dispose();
    _pinController.dispose();
    _newPinSetupController.dispose();
    super.dispose();
  }

  static bool _isNetworkError(Object err) {
    if (err is PostgrestException) return false;
    if (err is TimeoutException) return true;
    final msg = err.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('clientexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection') ||
        msg.contains('network') ||
        msg.contains('timed out') ||
        msg.contains('failed to fetch');
  }

  static String? _capStr(String? value, int max) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length > max ? trimmed.substring(0, max) : trimmed;
  }

  Future<void> _loadCancelSettings() async {
    final rid = widget.restaurantId;
    if (ConnectivityService().isOnline.value) {
      try {
        final results = await Future.wait<dynamic>([
          SupabaseConfig.client.rpc(
            'check_manager_pin_exists',
            params: {'p_restaurant_id': rid},
          ),
          SupabaseConfig.client
              .from('restaurant_settings')
              .select('require_manager_pin_for_cancel')
              .eq('restaurant_id', rid)
              .maybeSingle(),
        ]);

        final hasPin = results[0] == true;
        final settingsRow = results[1] as Map<String, dynamic>?;
        final requirePin =
            (settingsRow?['require_manager_pin_for_cancel'] as bool?) ?? true;
        await ManagerPinHelper.storage.write(
          key: ManagerPinHelper.reqKey(rid),
          value: requirePin.toString(),
        );
        ConnectivityService().reportNetworkSuccess();
        if (!mounted) return;
        setState(() {
          _hasPin = hasPin;
          _requirePin = requirePin;
          _loadingSettings = false;
        });
        return;
      } catch (e) {
        if (_isNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    final cachedReq =
        await ManagerPinHelper.storage.read(key: ManagerPinHelper.reqKey(rid));
    final cachedDigest = await ManagerPinHelper.storage
        .read(key: ManagerPinHelper.digestKey(rid));
    if (!mounted) return;
    setState(() {
      _hasPin = cachedDigest != null && cachedDigest.isNotEmpty;
      _requirePin = cachedReq != 'false';
      _loadingSettings = false;
    });
  }

  Future<void> _setupPinInline() async {
    final pin = _newPinSetupController.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      setState(() {
        _accessDeniedMsg = 'Manager PIN must be 4 to 6 digits.';
      });
      return;
    }

    setState(() {
      _settingPin = true;
      _accessDeniedMsg = null;
    });

    try {
      await SupabaseConfig.client.rpc(
        'set_manager_pin_by_owner',
        params: {'p_restaurant_id': widget.restaurantId, 'p_pin': pin},
      );
      await ManagerPinHelper.cachePin(
        restaurantId: widget.restaurantId,
        pin: pin,
        requirePin: _requirePin,
      );
      ConnectivityService().reportNetworkSuccess();
      if (!mounted) return;
      setState(() {
        _hasPin = true;
        _pinController.text = pin;
        _newPinSetupController.clear();
      });
      widget.onNotifyToast?.call(
        'Manager PIN Configured',
        'All future bill cancellations will require this PIN.',
        false,
      );
    } catch (e) {
      if (_isNetworkError(e)) ConnectivityService().reportNetworkFailure();
      if (!mounted) return;
      setState(() {
        _accessDeniedMsg =
            e is PostgrestException ? e.message : 'Could not save Manager PIN.';
      });
    } finally {
      if (mounted) setState(() => _settingPin = false);
    }
  }

  Future<
      ({
        bool valid,
        bool lockedOut,
        bool offlineUnavailable,
        String? errorMessage,
      })> _verifyPin(String rawPin) async {
    final rid = widget.restaurantId;
    final cleanPin = rawPin.trim();
    if (cleanPin.isEmpty) {
      return (
        valid: false,
        lockedOut: false,
        offlineUnavailable: false,
        errorMessage: 'Manager PIN is required to cancel a bill.',
      );
    }

    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.client.rpc(
          'verify_manager_pin',
          params: {'p_restaurant_id': rid, 'p_pin': cleanPin},
        );
        ConnectivityService().reportNetworkSuccess();
        final valid = res == true;
        if (valid) {
          await ManagerPinHelper.cachePin(restaurantId: rid, pin: cleanPin);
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

    // Offline verification with 5-attempt / 5-minute persistent lockout.
    if (await ManagerPinHelper.isLockedOut(rid)) {
      return (
        valid: false,
        lockedOut: true,
        offlineUnavailable: false,
        errorMessage: null,
      );
    }

    final cachedDigest = await ManagerPinHelper.storage
        .read(key: ManagerPinHelper.digestKey(rid));
    if (cachedDigest == null || cachedDigest.isEmpty) {
      return (
        valid: false,
        lockedOut: false,
        offlineUnavailable: true,
        errorMessage: null,
      );
    }

    final candidate = ManagerPinHelper.hashPin(rid, cleanPin);
    if (ManagerPinHelper.timingSafeEqual(candidate, cachedDigest)) {
      await ManagerPinHelper.resetAttempts(rid);
      return (
        valid: true,
        lockedOut: false,
        offlineUnavailable: false,
        errorMessage: null,
      );
    }

    final failed = await ManagerPinHelper.recordFailedAttempt(rid);
    return (
      valid: false,
      lockedOut: failed.lockedOut,
      offlineUnavailable: false,
      errorMessage: null,
    );
  }

  Future<void> _logBillCancellationAndNotify({
    required String attemptStatus,
    required String reason,
    required bool isOffline,
    String? approvedByRole,
  }) async {
    final rid = widget.restaurantId;
    final billNum = _resolvedLogBillNumber;
    final dedupeKey =
        '$rid:${_orderId.isNotEmpty ? _orderId : billNum}:$attemptStatus:$reason';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lastMs = _recentLogTimestamps[dedupeKey] ?? 0;
    if (nowMs - lastMs < _dedupeWindowMs) return;

    _recentLogTimestamps[dedupeKey] = nowMs;
    if (_recentLogTimestamps.length > 50) {
      _recentLogTimestamps.remove(_recentLogTimestamps.keys.first);
    }

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final staffId = _staffId;
    final staffName = _staffName;
    final itemsStr = _itemsSummaryText;
    final sourceRaw = widget.order['source']?.toString().trim();

    final logRow = <String, dynamic>{
      'id': _uuid.v4(),
      'restaurant_id': rid,
      'restaurant_name': _capStr(AccessController().restaurantName, 80),
      'order_id': _isLocalOnlyOrder || _orderId.isEmpty ? null : _orderId,
      'kitchen_order_id': _kitchenOrderId,
      'bill_number': _capStr(billNum, 60),
      'customer_name': _capStr(_customerName, 80),
      'bill_amount': _billAmount,
      'payment_method': _capStr(_paymentMethod, 30),
      'order_status_before': _capStr(_orderStatus, 30),
      'attempt_status': attemptStatus,
      'attempted_by': ?staffId,
      'attempted_by_name': _capStr(staffName, 80) ?? 'Staff',
      'approved_by_role': attemptStatus == 'approved'
          ? (_capStr(approvedByRole, 30) ?? 'manager_pin')
          : null,
      'reason': _capStr(reason, 240),
      'items_summary': _capStr(itemsStr.isEmpty ? null : itemsStr, 160),
      'source': _capStr(sourceRaw, 30) ?? 'orders',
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
        final fallbackRow = Map<String, dynamic>.from(logRow)
          ..['order_id'] = null;
        try {
          await SupabaseConfig.client
              .from('bill_cancellation_logs')
              .insert(fallbackRow);
        } catch (err) {
          debugPrint('[ManagerPinCancelDialog] Log FK fallback error: $err');
        }
      } else {
        debugPrint('[ManagerPinCancelDialog] Log insert error, queueing: $e');
        await OfflineSyncManager().enqueueWrite(
          type: 'bill_cancellation_log',
          operation: 'insert',
          payload: logRow,
        );
      }
    } catch (e) {
      if (_isNetworkError(e)) {
        ConnectivityService().reportNetworkFailure();
      }
      await OfflineSyncManager().enqueueWrite(
        type: 'bill_cancellation_log',
        operation: 'insert',
        payload: logRow,
      );
    }

    // Non-blocking WhatsApp/edge alert — never block UI or throw.
    unawaited(_invokeNotifyEdgeFn(
      rid: rid,
      attemptStatus: attemptStatus,
      staffName: logRow['attempted_by_name']?.toString() ?? 'Staff',
      billNumber: logRow['bill_number']?.toString(),
      customerName: logRow['customer_name']?.toString(),
      billAmount: _billAmount,
      paymentMethod: logRow['payment_method']?.toString(),
      reason: logRow['reason']?.toString() ?? reason,
      timestamp: nowIso,
    ));
  }

  Future<void> _invokeNotifyEdgeFn({
    required String rid,
    required String attemptStatus,
    required String staffName,
    String? billNumber,
    String? customerName,
    required double billAmount,
    String? paymentMethod,
    required String reason,
    required String timestamp,
  }) async {
    try {
      await SupabaseConfig.client.functions.invoke(
        'notify-bill-cancel',
        body: {
          'restaurantId': rid,
          'eventType': 'bill_cancel_attempt',
          'attemptStatus': attemptStatus,
          'staffName': staffName,
          'billNumber': ?billNumber,
          'customerName': ?customerName,
          'billAmount': billAmount,
          'paymentMethod': ?paymentMethod,
          'reason': reason,
          'timestamp': timestamp,
        },
      );
    } catch (e) {
      debugPrint('[ManagerPinCancelDialog] notify-bill-cancel skipped: $e');
    }
  }

  Future<void> _submit() async {
    if (_submitting || _loadingSettings) return;

    if (_reasonPreset == 'Other' && _customReasonController.text.trim().isEmpty) {
      setState(() {
        _accessDeniedMsg = 'Please specify a cancellation reason.';
      });
      return;
    }

    if (_requirePin && !_hasPin) {
      setState(() {
        _accessDeniedMsg =
            'ACCESS DENIED: Manager Cancel PIN is not configured yet. Ask Owner/Admin to set it.';
      });
      return;
    }

    if (_requirePin && _pinController.text.trim().isEmpty) {
      setState(() {
        _accessDeniedMsg =
            'ACCESS DENIED: Manager PIN is required to cancel a bill.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _accessDeniedMsg = null;
    });

    final reason = _effectiveReason;
    final offlineNow = !ConnectivityService().isOnline.value;

    if (_requirePin) {
      final result = await _verifyPin(_pinController.text);

      if (result.lockedOut) {
        await _logBillCancellationAndNotify(
          attemptStatus: 'denied',
          reason: '$reason (PIN locked out)',
          isOffline: !ConnectivityService().isOnline.value,
        );
        widget.onNotifyToast?.call(
          'ACCESS DENIED: Bill Cancel Attempt',
          'Too many wrong PIN attempts. Locked for 5 minutes. Owner has been alerted.',
          true,
        );
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _pinController.clear();
          _accessDeniedMsg =
              'ACCESS DENIED: Too many wrong PIN attempts. Locked for 5 minutes. Owner has been alerted.';
        });
        return;
      }

      if (result.offlineUnavailable) {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _accessDeniedMsg =
              'ACCESS DENIED: Connect to the internet or verify Manager PIN once online before cancelling offline.';
        });
        return;
      }

      if (result.errorMessage != null) {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _accessDeniedMsg = 'ACCESS DENIED: ${result.errorMessage}';
        });
        return;
      }

      if (!result.valid) {
        await _logBillCancellationAndNotify(
          attemptStatus: 'denied',
          reason: reason,
          isOffline: !ConnectivityService().isOnline.value,
        );
        widget.onNotifyToast?.call(
          'ACCESS DENIED: Bill Cancel Attempt',
          'Invalid Manager PIN. Owner notified immediately.',
          true,
        );
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _pinController.clear();
          _accessDeniedMsg =
              'ACCESS DENIED: Invalid Manager PIN. This attempt has been logged and sent to the owner.';
        });
        return;
      }
    }

    // Soft-cancel DB updates (NEVER hard-delete!).
    final approvedByRole = _requirePin ? 'manager_pin' : 'no_pin_policy';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final staffId = _staffId;
    final staffName = _staffName;
    final rid = widget.restaurantId;
    final orderId = _orderId;
    var cancelledOnline = false;
    String? dbErrorMsg;

    final orderUpdatePayload = <String, dynamic>{
      'status': 'cancelled',
      'cancellation_reason': reason,
      'cancelled_at': nowIso,
      'cancelled_by': ?staffId,
      'cancelled_by_name': staffName,
      'cancel_approved_by': approvedByRole,
      'updated_at': nowIso,
    };

    if (!_isLocalOnlyOrder && !offlineNow && ConnectivityService().isOnline.value) {
      try {
        // Update parent order first so dependent rows are never cancelled if parent fails
        await SupabaseConfig.client
            .from('orders')
            .update(orderUpdatePayload)
            .eq('id', orderId);

        await Future.wait<void>([
          SupabaseConfig.client.from('kitchen_orders').update({
            'status': 'cancelled',
            'bumped_at': nowIso,
            'updated_at': nowIso,
          }).eq('order_id', orderId),
          SupabaseConfig.client.from('pos_transactions').update({
            'status': 'cancelled',
          }).eq('order_id', orderId),
        ]);

        ConnectivityService().reportNetworkSuccess();
        cancelledOnline = true;
      } catch (e) {
        debugPrint('[ManagerPinCancelDialog] Soft-cancel error: $e');
        if (_isNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        } else {
          dbErrorMsg = e is PostgrestException ? e.message : e.toString();
        }
      }
    }

    if (dbErrorMsg != null) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _accessDeniedMsg = 'Cancellation failed: $dbErrorMsg';
      });
      return;
    }

    if (!cancelledOnline) {
      await Future.wait<void>([
        OfflineSyncManager().enqueueWrite(
          type: 'order',
          operation: 'update',
          payload: {'id': orderId, ...orderUpdatePayload},
        ),
        OfflineSyncManager().enqueueWrite(
          type: 'kitchen_order',
          operation: 'update',
          payload: {
            '_updateByOrderId': orderId,
            'status': 'cancelled',
            'bumped_at': nowIso,
            'updated_at': nowIso,
          },
        ),
        OfflineSyncManager().enqueueWrite(
          type: 'pos_transaction',
          operation: 'update',
          payload: {
            '_updateByOrderId': orderId,
            'status': 'cancelled',
          },
        ),
        OfflineSyncManager().upsertLocalMirror(
          'orders',
          rid,
          {'id': orderId, ...orderUpdatePayload},
        ),
      ]);
    }

    // Persist audit record (or offline queue entry) before acknowledging cancel.
    // Catch storage/queue errors after committed cancel so _submitting clears cleanly.
    var auditWarning = false;
    try {
      await _logBillCancellationAndNotify(
        attemptStatus: 'approved',
        approvedByRole: approvedByRole,
        reason: reason,
        isOffline: !cancelledOnline,
      );
    } catch (e) {
      auditWarning = true;
      debugPrint('[ManagerPinCancelDialog] Post-cancel audit error: $e');
    }

    if (mounted) {
      setState(() => _submitting = false);
    }

    final toastTitle = _requirePin
        ? 'Bill Cancelled (PIN Approved)'
        : 'Bill Cancelled (No PIN Policy)';
    widget.onNotifyToast?.call(
      toastTitle,
      auditWarning
          ? 'Bill cancelled, but audit log failed to save locally — check logs.'
          : (cancelledOnline
              ? 'Bill cancelled and owner notified.'
              : 'Cancellation queued offline.'),
      auditWarning,
    );
    widget.onCancelled?.call();

    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final headerRed =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    final isCash = (_paymentMethod ?? '').toLowerCase().contains('cash');
    final itemsStr = _itemsSummaryText;
    final statusLabel = _orderStatus;

    return Dialog(
      backgroundColor: context.cardColor,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: Red Shield + Title + Close X
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      LucideIcons.shieldAlert,
                      size: 20,
                      color: headerRed,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Manager Authorization Required',
                      style: GoogleFonts.poppins(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: headerRed,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: 'Close',
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: Icon(
                        LucideIcons.x,
                        size: 18,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Bill cancellations are audited and reported to the owner in real time.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: context.mutedTextColor,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),

              // Order Summary Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B).withValues(alpha: 0.7)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            _resolvedBillLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '₹${_billAmount.toStringAsFixed(2)}',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: context.textColor,
                          ),
                        ),
                      ],
                    ),
                    if (itemsStr.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        'Items: $itemsStr',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                          height: 1.3,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Cashier: $_staffName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: context.mutedTextColor,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_paymentMethod != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: isCash
                                      ? const Color(0xFFF59E0B)
                                          .withValues(alpha: 0.14)
                                      : context.cardColor,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: isCash
                                        ? const Color(0xFFF59E0B)
                                            .withValues(alpha: 0.55)
                                        : context.borderColor,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isCash) ...[
                                      Icon(
                                        LucideIcons.banknote,
                                        size: 11.5,
                                        color: isDark
                                            ? const Color(0xFFFCD34D)
                                            : const Color(0xFFB45309),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Text(
                                      _paymentMethod!.toUpperCase(),
                                      style: GoogleFonts.inter(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: isCash
                                            ? (isDark
                                                ? const Color(0xFFFCD34D)
                                                : const Color(0xFFB45309))
                                            : context.textColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (_paymentMethod != null && statusLabel != null)
                              const SizedBox(width: 6),
                            if (statusLabel != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF115E59)
                                      : const Color(0xFF0F766E),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${statusLabel[0].toUpperCase()}${statusLabel.substring(1).replaceAll('_', ' ')}',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Body States
              if (_loadingSettings)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                )
              else if (_requirePin && !_hasPin)
                _buildPinNotSetSection(context, isDark)
              else
                _buildAuthorizationForm(context, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinNotSetSection(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF451A03).withValues(alpha: 0.45)
            : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFFB45309) : const Color(0xFFFCD34D),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                LucideIcons.alertTriangle,
                size: 16,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Manager Cancel PIN Not Set',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF78350F),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _isOwnerOrAdmin
                          ? 'Set a 4–6 digit Manager PIN now to protect bill cancellations:'
                          : 'ACCESS DENIED: Ask the Owner or Admin to configure the Manager Cancel PIN in Settings → Security.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_isOwnerOrAdmin) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newPinSetupController,
                    obscureText: _obscureNewPin,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      hintText: 'New 4–6 digit PIN',
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureNewPin = !_obscureNewPin),
                        icon: Icon(
                          _obscureNewPin ? LucideIcons.eye : LucideIcons.eyeOff,
                          size: 16,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _settingPin ? null : _setupPinInline,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _settingPin
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Save PIN'),
                ),
              ],
            ),
          ],
          if (_accessDeniedMsg != null) ...[
            const SizedBox(height: 10),
            _buildAccessDeniedBanner(isDark),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep Bill'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthorizationForm(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cancellation Reason *',
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: _reasonPreset,
          isExpanded: true,
          decoration: InputDecoration(
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            fillColor: context.cardColor,
          ),
          items: ManagerPinHelper.cancelReasons
              .map(
                (r) => DropdownMenuItem<String>(
                  value: r,
                  child: Text(
                    r,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 13.5),
                  ),
                ),
              )
              .toList(),
          onChanged: _submitting
              ? null
              : (val) {
                  if (val == null) return;
                  setState(() {
                    _reasonPreset = val;
                    _accessDeniedMsg = null;
                  });
                },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _customReasonController,
          enabled: !_submitting,
          onChanged: (_) {
            if (_accessDeniedMsg != null) {
              setState(() => _accessDeniedMsg = null);
            }
          },
          decoration: InputDecoration(
            hintText: _reasonPreset == 'Other'
                ? 'Enter mandatory reason...'
                : 'Optional details / notes...',
            isDense: true,
            fillColor: context.cardColor,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          ),
        ),
        if (_requirePin) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                LucideIcons.lock,
                size: 14,
                color: Color(0xFFEF4444),
              ),
              const SizedBox(width: 6),
              Text(
                'Manager PIN *',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _pinController,
            enabled: !_submitting,
            autofocus: true,
            obscureText: _obscurePin,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) {
              if (_accessDeniedMsg != null) {
                setState(() => _accessDeniedMsg = null);
              }
            },
            onSubmitted: (_) => _submit(),
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: _obscurePin ? 3 : 2,
              color: context.textColor,
            ),
            decoration: InputDecoration(
              hintText: 'Enter 4-6 digit Manager PIN',
              hintStyle: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                letterSpacing: 0,
                color: context.mutedTextColor,
              ),
              counterText: '',
              isDense: true,
              fillColor: context.cardColor,
              prefixIcon: Icon(
                LucideIcons.keyRound,
                size: 16,
                color: context.mutedTextColor,
              ),
              suffixIcon: IconButton(
                tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
                onPressed: () => setState(() => _obscurePin = !_obscurePin),
                icon: Icon(
                  _obscurePin ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 16,
                  color: context.mutedTextColor,
                ),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ] else ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.borderColor),
            ),
            child: Text(
              'Manager PIN disabled by restaurant policy. This cancellation will still be logged and sent to the owner.',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: context.mutedTextColor,
              ),
            ),
          ),
        ],
        if (_accessDeniedMsg != null) ...[
          const SizedBox(height: 12),
          _buildAccessDeniedBanner(isDark),
        ],
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final keepBtn = OutlinedButton(
              onPressed: _submitting
                  ? null
                  : () => Navigator.of(context).pop(false),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.textColor,
                side: BorderSide(color: context.borderColor),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                'Keep Bill',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            );

            final authBtn = ElevatedButton(
              onPressed: _submitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
                disabledBackgroundColor:
                    const Color(0xFFEF4444).withValues(alpha: 0.6),
                disabledForegroundColor: Colors.white,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_submitting) ...[
                    const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      'Authorize & Cancel Bill',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            );

            if (constraints.maxWidth < 320) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  authBtn,
                  const SizedBox(height: 8),
                  keepBtn,
                ],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                keepBtn,
                const SizedBox(width: 10),
                Flexible(child: authBtn),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildAccessDeniedBanner(bool isDark) {
    final redText = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF450A0A).withValues(alpha: 0.55)
            : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFFEF4444),
          width: 1.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              LucideIcons.shieldAlert,
              size: 18,
              color: redText,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _accessDeniedMsg!,
              style: GoogleFonts.inter(
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
                color: redText,
                height: 1.38,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
