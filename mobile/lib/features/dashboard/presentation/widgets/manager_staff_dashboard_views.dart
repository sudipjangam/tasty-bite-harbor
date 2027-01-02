import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/dashboard_models.dart';
import 'dashboard_shared_widgets.dart';

/// Manager Dashboard (shown for managers / staff granted `dashboard.view`).
/// Focuses on floor execution, drawer match, leave approvals, and team attendance.
class ManagerDashboardView extends StatelessWidget {
  final DashboardSnapshot data;
  final String displayName;
  final String outletLabel;
  final bool clockBusy;
  final VoidCallback onToggleClock;
  final Future<void> Function(String leaveId, bool approve)? onDecideLeave;
  final VoidCallback? onOpenTables;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenExpenses;
  final VoidCallback? onOpenSecurity;

  const ManagerDashboardView({
    super.key,
    required this.data,
    required this.displayName,
    required this.outletLabel,
    required this.clockBusy,
    required this.onToggleClock,
    required this.onDecideLeave,
    this.onOpenTables,
    this.onOpenInventory,
    this.onOpenExpenses,
    this.onOpenSecurity,
  });

  @override
  Widget build(BuildContext context) {
    final roleTitle = displayName.isNotEmpty
        ? 'Manager • $displayName'
        : 'Floor Manager';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DashboardHeroCard(
          greetingLine: roleTitle,
          outletLabel: outletLabel,
          badgeText: data.staffTotal > 0
              ? '${data.staffCurrentlyIn}/${data.staffTotal} In'
              : '${data.staffCurrentlyIn} In',
          bottomContent: InkWell(
            onTap: onOpenTables,
            borderRadius: BorderRadius.circular(8),
            child: Text(
              'Running: ${data.occupiedTables}/${data.totalTables} Tables • ${formatInr(data.openRunningTotal)} open bill',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.92),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 2x2 Operational Pulse
        Row(
          children: [
            Expanded(
              child: DashboardMetricCard(
                label: 'Today Sales',
                value: data.ordersUnavailable
                    ? '—'
                    : formatInr(data.totalSales),
                subtitle: data.ordersUnavailable
                    ? 'Unavailable offline'
                    : '${data.billCount} bills',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DashboardMetricCard(
                label: 'Cash in Galla',
                value: (data.expensesOk && !data.ordersUnavailable)
                    ? formatInr(data.expectedGalla)
                    : '—',
                subtitle: data.expensesOk
                    ? 'Cash ${formatInr(data.cashTotal)}'
                    : 'Expenses unavailable',
                valueColor: (!data.expensesOk || data.ordersUnavailable)
                    ? null
                    : (data.expectedGalla >= 0
                        ? AppColors.available
                        : AppColors.destructive),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DashboardMetricCard(
                label: 'Expenses Logged',
                value: data.expensesOk
                    ? '-${formatInr(data.todayExpenses)}'
                    : '—',
                subtitle: data.expensesOk
                    ? 'Cash: ${formatInr(data.cashExpenses)}'
                    : 'Unavailable',
                valueColor: data.expensesOk && data.todayExpenses > 0
                    ? AppColors.destructive
                    : null,
                onTap: onOpenExpenses,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DashboardMetricCard(
                label: 'Void / Cancel',
                value: formatInr(data.cancelTotal),
                subtitle: '${data.cancelCount} voids',
                valueColor: data.cancelTotal > 0 ? AppColors.destructive : null,
                onTap: onOpenSecurity,
              ),
            ),
          ],
        ),

        // Pending Approvals & Low Stock
        if (data.pendingLeaves.isNotEmpty || data.lowStockCount > 0) ...[
          const SizedBox(height: 12),
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Needs Action',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${data.pendingLeaves.length + (data.lowStockCount > 0 ? 1 : 0)} pending',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...data.pendingLeaves.take(3).map(
                  (l) {
                    final leaveId = l['id']?.toString() ?? '';
                    final name = (l['staff_name'] ?? 'Staff').toString();
                    final pos = (l['position'] ?? '').toString();
                    final dates =
                        '${l['start_date'] ?? ''} → ${l['end_date'] ?? ''}';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  pos.isNotEmpty ? 'Leave: $name ($pos)' : 'Leave: $name',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: context.textColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            dates,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                          if (onDecideLeave != null) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton(
                                    onPressed: () => onDecideLeave!(leaveId, true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.available,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      minimumSize: Size.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    child: const Text('Approve', style: TextStyle(fontSize: 12)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => onDecideLeave!(leaveId, false),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: context.textColor,
                                      side: BorderSide(color: context.borderColor),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      minimumSize: Size.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    child: const Text('Decline', style: TextStyle(fontSize: 12)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                if (data.lowStockCount > 0)
                  InkWell(
                    onTap: onOpenInventory,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Low stock: ${data.lowStockSample ?? '${data.lowStockCount} items'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Restock',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.warning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        // Team On-Duty Grid
        const SizedBox(height: 12),
        DashboardCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Team On-Duty',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              if (data.onDutyStaff.isEmpty)
                Text(
                  'No staff currently clocked in today.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: context.mutedTextColor,
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final tileWidth = (constraints.maxWidth - 8) / 2;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: data.onDutyStaff.map((m) {
                        final dt = DateTime.tryParse(m['clock_in']?.toString() ?? '')?.toLocal();
                        final isLate = m['is_late'] == true;
                        return Container(
                          width: tileWidth,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: context.surfaceMutedColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: context.borderColor),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m['name']?.toString() ?? 'Staff',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                m['role']?.toString() ?? 'Team',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: context.mutedTextColor,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isLate
                                    ? 'Late'
                                    : (dt != null
                                        ? 'In ${DateFormat('h:mm a').format(dt)}'
                                        : 'Active'),
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isLate
                                      ? AppColors.destructive
                                      : AppColors.available,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
            ],
          ),
        ),

        const SizedBox(height: 12),
        DashboardAttendanceBar(
          data: data,
          prominent: false,
          busy: clockBusy,
          onToggleClock: onToggleClock,
        ),
      ],
    );
  }
}

/// Staff Dashboard (Waiter / Chef / Cashier without `dashboard.view` permission).
/// Zero revenue / NC / financial clutter — strictly Shift, Tables, Checklist & Leave.
class StaffDashboardView extends StatefulWidget {
  final DashboardSnapshot data;
  final String displayName;
  final String outletLabel;
  final String roleLabel;
  final bool clockBusy;
  final VoidCallback onToggleClock;
  final VoidCallback onApplyLeave;
  final VoidCallback? onOpenTables;

  const StaffDashboardView({
    super.key,
    required this.data,
    required this.displayName,
    required this.outletLabel,
    required this.roleLabel,
    required this.clockBusy,
    required this.onToggleClock,
    required this.onApplyLeave,
    this.onOpenTables,
  });

  @override
  State<StaffDashboardView> createState() => _StaffDashboardViewState();
}

class _StaffDashboardViewState extends State<StaffDashboardView> {
  static final _dayFmt = DateFormat('yyyy-MM-dd');
  static final _heroDateFmt = DateFormat('EEE, dd MMM');

  static const _defaultTasks = [
    'Clean & sanitize assigned section',
    'Refill water & napkins on tables',
    'Check ready pickup orders from kitchen',
  ];
  Set<int> _doneIndexes = {};
  String _loadedScopeKey = '';
  int _checklistRevision = 0;

  String _computeScopeKey() {
    final access = AccessController();
    final uid = (access.userId ?? 'anon').trim();
    final rid = (access.restaurantId ?? 'none').trim();
    final date = _dayFmt.format(DateTime.now());
    return 'staff_checklist_${uid}_${rid}_$date';
  }

  @override
  void initState() {
    super.initState();
    _loadedScopeKey = _computeScopeKey();
    _loadChecklist(_loadedScopeKey);
  }

  void _ensureChecklistScopeCurrent() {
    final current = _computeScopeKey();
    if (current != _loadedScopeKey) {
      _loadedScopeKey = current;
      _doneIndexes = {};
      _checklistRevision++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _loadedScopeKey == current) {
          _loadChecklist(current);
        }
      });
    }
  }

  Future<void> _loadChecklist(String scopeKey) async {
    final rev = _checklistRevision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(scopeKey) ?? const [];
      if (!mounted || scopeKey != _loadedScopeKey || rev != _checklistRevision) {
        return;
      }
      setState(() {
        _doneIndexes = saved.map(int.tryParse).whereType<int>().toSet();
      });
    } catch (_) {}
  }

  Future<void> _toggleTask(int idx) async {
    final scopeKey = _computeScopeKey();
    if (scopeKey != _loadedScopeKey) {
      _loadedScopeKey = scopeKey;
      _doneIndexes = {};
    }
    _checklistRevision++;
    final nextDone = Set<int>.from(_doneIndexes);
    if (nextDone.contains(idx)) {
      nextDone.remove(idx);
    } else {
      nextDone.add(idx);
    }
    setState(() {
      _doneIndexes = nextDone;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        scopeKey,
        nextDone.map((e) => e.toString()).toList(),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    _ensureChecklistScopeCurrent();
    final access = AccessController();
    final canSeeTables = access.hasSubscriptionAccess('tables') ||
        access.hasSubscriptionAccess('qsr-pos');
    final greet = widget.displayName.isNotEmpty
        ? 'Hi, ${widget.displayName}!'
        : 'Welcome!';
    final roleNice = widget.roleLabel.isNotEmpty
        ? '${widget.roleLabel[0].toUpperCase()}${widget.roleLabel.substring(1)}'
        : 'Team';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DashboardHeroCard(
          greetingLine: '$roleNice • ${widget.outletLabel}',
          outletLabel: greet,
          bottomContent: Text(
            widget.data.myShiftLabel?.isNotEmpty == true
                ? widget.data.myShiftLabel!
                : 'Today • ${_heroDateFmt.format(DateTime.now())}',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Prominent Clock-In / Check-Out Card
        DashboardAttendanceBar(
          data: widget.data,
          prominent: true,
          busy: widget.clockBusy,
          onToggleClock: widget.onToggleClock,
        ),

        // Active Tables Snapshot (permission/subscription gated)
        if (canSeeTables && widget.data.activeTablesPreview.isNotEmpty) ...[
          const SizedBox(height: 12),
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Active Tables',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${widget.data.occupiedTables} occupied',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final tileWidth = (constraints.maxWidth - 16) / 3;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: widget.data.activeTablesPreview.map((t) {
                        final st = (t['status'] ?? 'available').toString().toLowerCase();
                        final isOcc = st == 'occupied' || st == 'billed';
                        final color = isOcc ? AppColors.warning : AppColors.available;
                        return InkWell(
                          onTap: widget.onOpenTables,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: tileWidth,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isOcc
                                  ? color.withValues(alpha: 0.12)
                                  : context.surfaceMutedColor,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isOcc
                                    ? color.withValues(alpha: 0.4)
                                    : context.borderColor,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  t['name']?.toString() ?? 'T',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: context.textColor,
                                  ),
                                ),
                                Text(
                                  isOcc ? 'Running' : 'Free',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: isOcc ? color : context.mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ],

        // Interactive Daily Shift Checklist
        const SizedBox(height: 12),
        DashboardCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Shift Checklist',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 8),
              ..._defaultTasks.asMap().entries.map((e) {
                final done = _doneIndexes.contains(e.key);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: InkWell(
                    onTap: () => _toggleTask(e.key),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: done
                                  ? AppColors.available
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: done
                                    ? AppColors.available
                                    : context.mutedTextColor,
                                width: 1.6,
                              ),
                            ),
                            child: done
                                ? const Icon(
                                    LucideIcons.check,
                                    size: 13,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              e.value,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: done
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                decoration: done
                                    ? TextDecoration.lineThrough
                                    : TextDecoration.none,
                                color: done
                                    ? context.mutedTextColor
                                    : context.textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),

        // Apply Leave Action
        const SizedBox(height: 12),
        DashboardCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Need time off?',
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      'Send a leave request to your manager',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: widget.data.myStaffId == null
                    ? null
                    : widget.onApplyLeave,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  'Apply Leave',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
