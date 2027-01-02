import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_theme.dart';
import '../data/dashboard_service.dart';
import '../models/dashboard_models.dart';
import 'widgets/manager_staff_dashboard_views.dart';
import 'widgets/owner_dashboard_view.dart';

/// Role-based Dashboard shell matching Web `RoleBasedDashboard.tsx` & `CombinedAccessGuard.tsx`.
///
/// - Owner / Admin / Superadmin -> [OwnerDashboardView]
/// - Manager or `dashboard.view` -> [ManagerDashboardView]
/// - Staff (no `dashboard.view`) -> [StaffDashboardView]
///
/// Dynamically follows Light/Dark mode (`ThemeController` defaults to Light Mode).
class DashboardScreen extends StatefulWidget {
  final VoidCallback? onNavigateToPos;
  final VoidCallback? onNavigateToOrders;
  final VoidCallback? onNavigateToKitchen;
  final VoidCallback? onNavigateToCheckTables;
  /// Optional override used by widget tests to preview roles/data without live DB.
  final DashboardRole? overrideRoleForTest;
  final DashboardSnapshot? overrideSnapshotForTest;

  const DashboardScreen({
    super.key,
    this.onNavigateToPos,
    this.onNavigateToOrders,
    this.onNavigateToKitchen,
    this.onNavigateToCheckTables,
    this.overrideRoleForTest,
    this.overrideSnapshotForTest,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _service = DashboardService();
  DashboardPeriod _period = DashboardPeriod.today;
  DashboardSnapshot _data = const DashboardSnapshot();
  List<DashboardOutletOption> _outlets = const [];
  String? _outletsUserId;
  bool _loading = false;
  bool _clockBusy = false;
  final Set<String> _pendingLeaveIds = {};
  int _loadGeneration = 0;
  String? _loadedRid;
  String? _dataRid;
  DashboardRole? _loadedRole;
  bool _loadedInitialized = false;

  DashboardRole _resolveRole(AccessController access) {
    if (widget.overrideRoleForTest != null) {
      return widget.overrideRoleForTest!;
    }
    return DashboardAggregators.resolveRole(
      isOwnerOrAdmin: access.isOwnerOrAdmin,
      isManager: access.isManager,
      hasDashboardView: access.hasPermission('dashboard.view'),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.overrideSnapshotForTest != null) {
      _data = widget.overrideSnapshotForTest!;
      _dataRid = AccessController().restaurantId;
    } else {
      AccessController().addListener(_onAccessChanged);
      ConnectivityService().wakeRevision.addListener(_onWake);
      _loadAll();
    }
  }

  @override
  void dispose() {
    if (widget.overrideSnapshotForTest == null) {
      AccessController().removeListener(_onAccessChanged);
      ConnectivityService().wakeRevision.removeListener(_onWake);
    }
    super.dispose();
  }

  void _onAccessChanged() {
    if (!mounted) return;
    final access = AccessController();
    final rid = access.restaurantId;
    final role = _resolveRole(access);
    if (rid != _loadedRid) {
      _loadGeneration++;
      setState(() {
        _data = const DashboardSnapshot();
        _dataRid = null;
        if (rid == null || rid.isEmpty) {
          _outlets = const [];
          _loading = false;
        }
        _loadedRid = rid;
        _loadedRole = role;
      });
      if (rid != null && rid.isNotEmpty) {
        _loadAll();
      }
      return;
    }
    if (role != _loadedRole || (access.isInitialized && !_loadedInitialized)) {
      _loadAll();
    } else {
      setState(() {});
    }
  }

  void _onWake() {
    if (mounted) {
      _outletsUserId = null;
      unawaited(_loadAll(silent: true));
    }
  }

  Future<void> _loadAll({
    bool silent = false,
    bool includeStatic = true,
  }) async {
    final access = AccessController();
    final rid = access.restaurantId;
    if (rid == null || rid.isEmpty) {
      _loadGeneration++;
      if (mounted) {
        setState(() {
          _data = const DashboardSnapshot();
          _dataRid = null;
          _outlets = const [];
          _outletsUserId = null;
          _loadedRid = null;
          _loading = false;
        });
      }
      return;
    }
    final role = _resolveRole(access);
    final period = _period;
    final gen = ++_loadGeneration;
    final outletChanged = rid != _loadedRid;
    final uid = access.userId ?? '';
    final shouldFetchOutlets =
        role == DashboardRole.owner && (uid != _outletsUserId || _outlets.isEmpty);
    _loadedRid = rid;
    _loadedRole = role;
    _loadedInitialized = access.isInitialized;

    if (mounted && (!silent || outletChanged)) {
      setState(() {
        if (outletChanged) {
          _data = const DashboardSnapshot();
          _dataRid = null;
        }
        _loading = true;
      });
    }
    try {
      final results = await Future.wait<dynamic>([
        _service.fetchDashboard(
          restaurantId: rid,
          period: period,
          role: role,
          includeStatic: includeStatic || outletChanged,
        ),
        if (shouldFetchOutlets) _service.fetchAccessibleOutletsWithStatus(),
      ]);
      if (!mounted ||
          gen != _loadGeneration ||
          AccessController().restaurantId != rid ||
          _period != period) {
        return;
      }
      setState(() {
        _data = results[0] as DashboardSnapshot;
        _dataRid = rid;
        if (shouldFetchOutlets && results.length > 1) {
          final outletRes =
              results[1] as ({List<DashboardOutletOption> outlets, bool ok});
          _outlets = outletRes.outlets;
          // Cache userId only when lookup explicitly succeeded (never cache a fallback).
          if (outletRes.ok) {
            _outletsUserId = uid;
          }
        }
        _loading = false;
      });
    } catch (e) {
      debugPrint('[DashboardScreen] load error: $e');
      if (mounted && gen == _loadGeneration) {
        setState(() {
          // Restore retained snapshot period so retrying the failed period isn't blocked.
          if (_dataRid == rid) {
            _period = _data.period;
          }
          _loading = false;
        });
        _toast('Could not load dashboard for selected period', isError: true);
      }
    }
  }

  Future<void> _changePeriod(DashboardPeriod p) async {
    if (_period == p) return;
    setState(() => _period = p);
    if (widget.overrideSnapshotForTest == null) {
      await _loadAll(includeStatic: false);
    }
  }

  Future<void> _switchOutlet(DashboardOutletOption outlet) async {
    final access = AccessController();
    if (outlet.id == access.restaurantId) return;
    if (!_outlets.any((o) => o.id == outlet.id)) return;
    _loadGeneration++;
    setState(() {
      _data = const DashboardSnapshot();
      _dataRid = null;
      _loading = true;
    });
    try {
      // switchRestaurant() notifies listeners, so _onAccessChanged() triggers the single reload.
      await access.switchRestaurant(outlet.id, restaurantName: outlet.name);
    } catch (e) {
      debugPrint('[DashboardScreen] switchOutlet error: $e');
      if (mounted) {
        setState(() => _loading = false);
        _toast('Could not switch outlet: $e', isError: true);
      }
    }
  }

  bool _isSnapshotCurrentForActiveOutlet() {
    final rid = AccessController().restaurantId;
    return rid != null && rid.isNotEmpty && _dataRid == rid && !_loading;
  }

  Future<void> _toggleClock() async {
    if (_clockBusy || !_isSnapshotCurrentForActiveOutlet()) return;
    final access = AccessController();
    final rid = access.restaurantId;
    final staffId = _data.myStaffId;
    if (rid == null || rid.isEmpty || staffId == null || staffId.isEmpty) {
      return;
    }
    setState(() => _clockBusy = true);
    try {
      if (_data.isClockedIn) {
        await _service.clockOut(_data.myOpenClockId!);
        _toast('Checked out ✓');
      } else {
        await _service.clockIn(rid, staffId);
        _toast('Clocked in ✓');
      }
      await _loadAll(silent: true);
    } catch (e) {
      // Reconcile state after timeout or already-closed race so UI stays accurate.
      if (e is TimeoutException || e is StateError) {
        unawaited(_loadAll(silent: true));
      }
      _toast('Attendance update failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _clockBusy = false);
    }
  }

  Future<void> _decideLeave(String leaveId, bool approve) async {
    if (!_isSnapshotCurrentForActiveOutlet() ||
        !AccessController().isOwnerOrAdmin ||
        leaveId.isEmpty ||
        _pendingLeaveIds.contains(leaveId)) {
      return;
    }
    setState(() => _pendingLeaveIds.add(leaveId));
    try {
      await _service.decideLeave(
        leaveId: leaveId,
        approve: approve,
        managerUserId: AccessController().userId,
      );
      _toast(approve ? 'Leave approved ✓' : 'Leave declined');
      await _loadAll(silent: true);
    } catch (e) {
      if (e is TimeoutException || e is StateError) {
        unawaited(_loadAll(silent: true));
      }
      _toast('Could not update leave: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _pendingLeaveIds.remove(leaveId));
      }
    }
  }

  Future<void> _openApplyLeaveDialog() async {
    if (!_isSnapshotCurrentForActiveOutlet()) return;
    final rid = AccessController().restaurantId;
    final staffId = _data.myStaffId;
    if (rid == null || rid.isEmpty || staffId == null || staffId.isEmpty) {
      return;
    }
    final reasonCtrl = TextEditingController();
    var leaveType = 'casual';
    var startDate = DateTime.now().add(const Duration(days: 1));
    var endDate = startDate;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            'Request Leave',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: leaveType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Leave Type'),
                items: const [
                  DropdownMenuItem(value: 'casual', child: Text('Casual Leave')),
                  DropdownMenuItem(value: 'sick', child: Text('Sick Leave')),
                  DropdownMenuItem(value: 'personal', child: Text('Personal')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => leaveType = v);
                },
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: startDate,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 90)),
                  );
                  if (picked != null) {
                    setDlg(() {
                      startDate = picked;
                      endDate = picked;
                    });
                  }
                },
                icon: const Icon(Icons.calendar_today, size: 15),
                label: Text(
                  'Date: ${startDate.day}/${startDate.month}/${startDate.year}',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                ),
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
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    final reasonText = reasonCtrl.text.trim();
    reasonCtrl.dispose();

    if (confirmed == true) {
      try {
        await _service.submitLeaveRequest(
          restaurantId: rid,
          staffId: staffId,
          leaveType: leaveType,
          startDate: startDate,
          endDate: endDate,
          reason: reasonText,
        );
        _toast('Leave request sent ✓');
      } catch (e) {
        _toast('Failed to submit leave: $e', isError: true);
      }
    }
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor:
              isError ? AppColors.destructive : AppColors.available,
          content: Text(msg),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AccessController(),
      builder: (context, _) {
        final access = AccessController();
        final role = _resolveRole(access);
        final outletLabel = (access.restaurantName != null &&
                access.restaurantName!.trim().isNotEmpty)
            ? access.restaurantName!.trim()
            : 'My Restaurant';
        final displayName = DashboardAggregators.cleanGreetingName(
          fullName: access.serverName,
          email: access.userEmail,
        );

        final canInventory = access.hasSubscriptionAccess('inventory') &&
            access.hasPermission('inventory.view');
        final canSecurity = access.isOwnerOrAdmin ||
            access.hasPermission('audit.view') ||
            access.hasPermission('security.view');
        final canTables = access.hasSubscriptionAccess('tables') &&
            access.hasPermission('tables.view');
        final canStaff = access.hasSubscriptionAccess('staff') &&
            access.hasPermission('staff.view');
        final canExpenses = access.hasSubscriptionAccess('expenses') &&
            access.hasPermission('financial.view');
        final canOrders = access.hasSubscriptionAccess('orders') &&
            access.hasPermission('orders.view');
        // Matches `staff_leave_requests` RLS UPDATE policy (`user_is_admin_or_owner`).
        final canApproveLeaves = access.isOwnerOrAdmin;

        return Scaffold(
          backgroundColor: context.bgColor,
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                if (widget.overrideSnapshotForTest != null) return;
                _outletsUserId = null;
                await _loadAll();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_loading && _data.billCount == 0 && _data.totalTables == 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: LinearProgressIndicator(
                          minHeight: 2.5,
                          borderRadius: BorderRadius.circular(999),
                          color: AppColors.primary,
                          backgroundColor: context.surfaceMutedColor,
                        ),
                      ),
                    switch (role) {
                      DashboardRole.owner => OwnerDashboardView(
                          data: _data,
                          displayName: displayName,
                          outletLabel: outletLabel,
                          selectedOutletId: access.restaurantId,
                          outlets: _outlets,
                          onSelectOutlet: _switchOutlet,
                          onPeriodChanged: _changePeriod,
                          clockBusy: _clockBusy,
                          onToggleClock: _toggleClock,
                          onDecideLeave: canApproveLeaves ? _decideLeave : null,
                          pendingLeaveIds: _pendingLeaveIds,
                          onOpenInventory: canInventory
                              ? () => Navigator.pushNamed(context, '/inventory')
                              : null,
                          onOpenSecurity: canSecurity
                              ? () => Navigator.pushNamed(context, '/security')
                              : null,
                          onOpenTables: canTables
                              ? (widget.onNavigateToCheckTables ??
                                  () => Navigator.pushNamed(context, '/tables'))
                              : null,
                          onOpenStaff: canStaff
                              ? () => Navigator.pushNamed(context, '/staff')
                              : null,
                          onOpenExpenses: canExpenses
                              ? () => Navigator.pushNamed(context, '/expenses')
                              : null,
                          onOpenOrders:
                              canOrders ? widget.onNavigateToOrders : null,
                        ),
                      DashboardRole.manager => ManagerDashboardView(
                          data: _data,
                          displayName: displayName,
                          outletLabel: outletLabel,
                          clockBusy: _clockBusy,
                          onToggleClock: _toggleClock,
                          onDecideLeave: canApproveLeaves ? _decideLeave : null,
                          onOpenTables: canTables
                              ? (widget.onNavigateToCheckTables ??
                                  () => Navigator.pushNamed(context, '/tables'))
                              : null,
                          onOpenInventory: canInventory
                              ? () => Navigator.pushNamed(context, '/inventory')
                              : null,
                          onOpenExpenses: canExpenses
                              ? () => Navigator.pushNamed(context, '/expenses')
                              : null,
                          onOpenSecurity: canSecurity
                              ? () => Navigator.pushNamed(context, '/security')
                              : null,
                        ),
                      DashboardRole.staff => StaffDashboardView(
                          data: _data,
                          displayName: displayName,
                          outletLabel: outletLabel,
                          roleLabel: access.roleName ?? 'Staff',
                          clockBusy: _clockBusy,
                          onToggleClock: _toggleClock,
                          onApplyLeave: _openApplyLeaveDialog,
                          onOpenTables: canTables
                              ? (widget.onNavigateToCheckTables ??
                                  () => Navigator.pushNamed(context, '/tables'))
                              : null,
                        ),
                    },
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
