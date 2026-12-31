import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/staff_models.dart';
import 'staff_shared_widgets.dart';

class StaffTeamTabView extends StatefulWidget {
  final List<StaffMemberModel> staff;
  final ValueChanged<StaffMemberModel> onSelectStaff;
  final Future<void> Function(StaffMemberModel member) onDeleteStaff;

  const StaffTeamTabView({
    super.key,
    required this.staff,
    required this.onSelectStaff,
    required this.onDeleteStaff,
  });

  @override
  State<StaffTeamTabView> createState() => _StaffTeamTabViewState();
}

class _StaffTeamTabViewState extends State<StaffTeamTabView> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  String _statusFilter = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.staff.where((s) {
      if (_statusFilter == 'active' && !s.isActiveOrWorking) return false;
      if (_statusFilter == 'on_leave' && !s.isOnLeave) return false;
      if (_statusFilter == 'inactive' && !s.isInactive) return false;
      if (q.isEmpty) return true;
      return s.fullName.toLowerCase().contains(q) ||
          (s.email ?? '').toLowerCase().contains(q) ||
          (s.phone ?? '').toLowerCase().contains(q) ||
          (s.position ?? '').toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(
            hintText: 'Search name, role, phone or email...',
            prefixIcon: const Icon(LucideIcons.search, size: 17),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    icon: const Icon(LucideIcons.x, size: 16),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  )
                : null,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('all', 'All (${widget.staff.length})'),
              const SizedBox(width: 6),
              _filterChip(
                'active',
                'Active (${widget.staff.where((s) => s.isActiveOrWorking).length})',
              ),
              const SizedBox(width: 6),
              _filterChip(
                'on_leave',
                'On Leave (${widget.staff.where((s) => s.isOnLeave).length})',
              ),
              const SizedBox(width: 6),
              _filterChip(
                'inactive',
                'Inactive (${widget.staff.where((s) => s.isInactive).length})',
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Column(
              children: [
                Icon(LucideIcons.users, size: 28, color: context.mutedTextColor),
                const SizedBox(height: 8),
                Text(
                  'No staff match your filter',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          )
        else
          ...filtered.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: StaffCard(
                onTap: () => widget.onSelectStaff(m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xFF3730A3), Color(0xFF6366F1)],
                        ),
                      ),
                      child: Text(
                        m.initials,
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m.fullName.isNotEmpty
                                      ? m.fullName
                                      : 'Staff Member',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: context.textColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              StaffStatusBadge(status: m.status),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  [
                                    if (m.position?.isNotEmpty == true)
                                      m.position!,
                                    if (m.shiftLabel?.isNotEmpty == true)
                                      m.shiftLabel!,
                                  ].join(' • ').isNotEmpty
                                      ? [
                                          if (m.position?.isNotEmpty == true)
                                            m.position!,
                                          if (m.shiftLabel?.isNotEmpty == true)
                                            m.shiftLabel!,
                                        ].join(' • ')
                                      : 'Team Member',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () => widget.onDeleteStaff(m),
                                icon: const Icon(
                                  LucideIcons.trash2,
                                  size: 15,
                                  color: AppColors.destructive,
                                ),
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Delete staff',
                              ),
                            ],
                          ),
                          if ((m.phone?.isNotEmpty == true) ||
                              (m.email?.isNotEmpty == true))
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 2,
                                children: [
                                  if (m.phone?.isNotEmpty == true)
                                    Text(
                                      m.phone!,
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        color: context.mutedTextColor,
                                      ),
                                    ),
                                  if (m.email?.isNotEmpty == true)
                                    Text(
                                      m.email!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        color: context.mutedTextColor,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _filterChip(String id, String label) {
    final active = _statusFilter == id;
    return InkWell(
      onTap: () => setState(() => _statusFilter = id),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : context.cardColor,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? AppColors.primary : context.borderColor,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : context.mutedTextColor,
          ),
        ),
      ),
    );
  }
}

class StaffDetailView extends StatefulWidget {
  final StaffMemberModel staff;
  final List<TimeClockEntryModel> clockEntries;
  final List<StaffLeaveRequestModel> leaves;
  final VoidCallback onBack;
  final VoidCallback onEdit;
  final Future<void> Function(String nextStatus) onToggleStatus;

  const StaffDetailView({
    super.key,
    required this.staff,
    required this.clockEntries,
    required this.leaves,
    required this.onBack,
    required this.onEdit,
    required this.onToggleStatus,
  });

  @override
  State<StaffDetailView> createState() => _StaffDetailViewState();
}

class _StaffDetailViewState extends State<StaffDetailView> {
  String _subTab = 'profile';

  @override
  Widget build(BuildContext context) {
    final s = widget.staff;
    final staffClocks = widget.clockEntries
        .where((c) => c.staffId == s.id)
        .take(10)
        .toList();
    final staffLeaves = widget.leaves
        .where((l) => l.staffId == s.id)
        .take(10)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: widget.onBack,
              icon: const Icon(LucideIcons.arrowLeft, size: 15),
              label: const Text('Back', style: TextStyle(fontSize: 12)),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.textColor,
                side: BorderSide(color: context.borderColor),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                minimumSize: Size.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Staff Profile',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        StaffCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFF3730A3), Color(0xFF6366F1)],
                      ),
                    ),
                    child: Text(
                      s.initials,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              s.position ?? 'Team Member',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                            StaffStatusBadge(status: s.status),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.onEdit,
                      icon: const Icon(LucideIcons.edit3, size: 14),
                      label: const Text('Edit'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.textColor,
                        side: BorderSide(color: context.borderColor),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => widget.onToggleStatus(
                        s.isInactive ? 'active' : 'inactive',
                      ),
                      icon: Icon(
                        s.isInactive
                            ? LucideIcons.userCheck
                            : LucideIcons.userX,
                        size: 14,
                      ),
                      label: Text(s.isInactive ? 'Activate' : 'Deactivate'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: s.isInactive
                            ? AppColors.available
                            : AppColors.destructive,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                _subChip('profile', 'Profile'),
                _subChip('schedule', 'Schedule'),
                _subChip('leave', 'Leave'),
                _subChip('clock', 'Clock'),
                _subChip('docs', 'Docs'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        StaffCard(
          child: switch (_subTab) {
            'schedule' => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _kv(context, 'Preferred Shift',
                      s.shiftLabel?.isNotEmpty == true
                          ? s.shiftLabel!
                          : 'Not assigned'),
                  _kv(context, 'Start Date',
                      s.startDate?.isNotEmpty == true
                          ? s.startDate!
                          : 'Not provided'),
                  _kv(context, 'Availability',
                      s.availabilityNotes?.isNotEmpty == true
                          ? s.availabilityNotes!
                          : 'None'),
                ],
              ),
            'leave' => staffLeaves.isEmpty
                ? Text(
                    'No leave requests recorded for this member.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: context.mutedTextColor,
                    ),
                  )
                : Column(
                    children: staffLeaves
                        .map(
                          (l) => _kv(
                            context,
                            '${l.leaveType} (${l.startDate})',
                            l.status.toUpperCase(),
                          ),
                        )
                        .toList(),
                  ),
            'clock' => staffClocks.isEmpty
                ? Text(
                    'No recent attendance logs.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: context.mutedTextColor,
                    ),
                  )
                : Column(
                    children: staffClocks
                        .map(
                          (c) => _kv(
                            context,
                            DateFormat('dd MMM • h:mm a')
                                .format(c.clockIn.toLocal()),
                            c.clockOut != null
                                ? 'Out ${DateFormat('h:mm a').format(c.clockOut!.toLocal())}'
                                : 'Active',
                          ),
                        )
                        .toList(),
                  ),
            'docs' => s.documents.isEmpty
                ? Text(
                    'No KYC documents uploaded yet (upload via Web/Staff editor).',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: context.mutedTextColor,
                    ),
                  )
                : Column(
                    children: s.documents
                        .map(
                          (d) => _kv(
                            context,
                            (d['type'] ?? 'Document').toString(),
                            (d['number'] ?? 'Uploaded').toString(),
                          ),
                        )
                        .toList(),
                  ),
            _ => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _kv(context, 'Email', s.email ?? 'Not provided'),
                  _kv(context, 'Phone', s.phone ?? 'Not provided'),
                  _kv(
                    context,
                    'Emergency',
                    (s.emergencyContactName?.isNotEmpty == true)
                        ? '${s.emergencyContactName} (${s.emergencyContactPhone ?? '—'})'
                        : 'Not provided',
                  ),
                  if (s.salary != null && s.salary! > 0)
                    _kv(
                      context,
                      'Salary',
                      '₹${s.salary!.toStringAsFixed(0)} / ${s.salaryType ?? 'monthly'}',
                    ),
                ],
              ),
          },
        ),
      ],
    );
  }

  Widget _subChip(String id, String label) {
    final active = _subTab == id;
    return InkWell(
      onTap: () => setState(() => _subTab = id),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? context.cardColor : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.primary : context.mutedTextColor,
          ),
        ),
      ),
    );
  }

  Widget _kv(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: context.mutedTextColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StaffShiftsTabView extends StatelessWidget {
  final List<ShiftModel> shifts;
  final VoidCallback onAddShift;
  final Future<void> Function(ShiftModel shift) onDeleteShift;

  const StaffShiftsTabView({
    super.key,
    required this.shifts,
    required this.onAddShift,
    required this.onDeleteShift,
  });

  Color _parseColor(String hex) {
    final cleaned = hex.replaceAll('#', '');
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    }
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Shift Definitions',
              style: GoogleFonts.poppins(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
            ElevatedButton.icon(
              onPressed: onAddShift,
              icon: const Icon(LucideIcons.plus, size: 14),
              label: const Text('New Shift', style: TextStyle(fontSize: 12)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                minimumSize: Size.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (shifts.isEmpty)
          StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Column(
              children: [
                Icon(LucideIcons.clock, size: 30, color: context.mutedTextColor),
                const SizedBox(height: 8),
                Text(
                  'No Shifts Created',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create your first shift to start scheduling staff.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          )
        else
          ...shifts.map(
            (sh) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: StaffCard(
                child: Row(
                  children: [
                    Container(
                      width: 5,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _parseColor(sh.colorHex),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sh.name,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            '${sh.startTime} – ${sh.endTime} • ${sh.gracePeriodMinutes}m grace',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => onDeleteShift(sh),
                      icon: const Icon(
                        LucideIcons.trash2,
                        size: 16,
                        color: AppColors.destructive,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class StaffLeavesTabView extends StatefulWidget {
  final List<StaffLeaveRequestModel> leaves;
  final bool leavesAvailable;
  final VoidCallback? onRetry;
  final bool canApprove;
  final Set<String> pendingIds;
  final VoidCallback onRequestLeave;
  final Future<void> Function(String leaveId, bool approve) onDecideLeave;

  const StaffLeavesTabView({
    super.key,
    required this.leaves,
    this.leavesAvailable = true,
    this.onRetry,
    required this.canApprove,
    required this.pendingIds,
    required this.onRequestLeave,
    required this.onDecideLeave,
  });

  @override
  State<StaffLeavesTabView> createState() => _StaffLeavesTabViewState();
}

class _StaffLeavesTabViewState extends State<StaffLeavesTabView> {
  String _filter = 'pending';

  @override
  Widget build(BuildContext context) {
    final pendingCount = widget.leaves.where((l) => l.isPending).length;
    final list = widget.leaves
        .where((l) => _filter == 'pending' ? l.isPending : !l.isPending)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _chip('pending', 'Pending ($pendingCount)'),
                const SizedBox(width: 6),
                _chip('history', 'History'),
              ],
            ),
            ElevatedButton.icon(
              onPressed: widget.onRequestLeave,
              icon: const Icon(LucideIcons.plus, size: 14),
              label: const Text('Request', style: TextStyle(fontSize: 12)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                minimumSize: Size.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (!widget.leavesAvailable && list.isEmpty)
          StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            child: Column(
              children: [
                Text(
                  'Could not load leave requests',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: context.mutedTextColor,
                  ),
                ),
                if (widget.onRetry != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: widget.onRetry,
                    child: const Text('Retry'),
                  ),
                ],
              ],
            ),
          )
        else if (list.isEmpty)
          StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Center(
              child: Text(
                'No $_filter leave requests found',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          )
        else
          ...list.map((l) {
            final statusColor = l.isApproved
                ? AppColors.available
                : (l.isDenied ? AppColors.destructive : AppColors.warning);
            final busy = widget.pendingIds.contains(l.id);
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: StaffCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.staffName ?? 'Staff Member',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            l.status.toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${l.leaveType} • ${l.startDate} → ${l.endDate}${l.reason?.isNotEmpty == true ? ' — ${l.reason}' : ''}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                    if (l.isPending && widget.canApprove) ...[
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: busy
                                  ? null
                                  : () => widget.onDecideLeave(l.id, true),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.available,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                minimumSize: Size.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              child: const Text('Approve',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy
                                  ? null
                                  : () => widget.onDecideLeave(l.id, false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.textColor,
                                side: BorderSide(color: context.borderColor),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                minimumSize: Size.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              child: const Text('Deny',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _chip(String id, String label) {
    final active = _filter == id;
    return InkWell(
      onTap: () => setState(() => _filter = id),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : context.cardColor,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? AppColors.primary : context.borderColor,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : context.mutedTextColor,
          ),
        ),
      ),
    );
  }
}

class StaffPinLoginTabView extends StatefulWidget {
  final Future<bool> Function(String role, String pin, String deviceLabel)
      onSubmitPin;
  final Map<String, dynamic>? activeSession;
  final Future<void> Function()? onLockSession;

  const StaffPinLoginTabView({
    super.key,
    required this.onSubmitPin,
    this.activeSession,
    this.onLockSession,
  });

  @override
  State<StaffPinLoginTabView> createState() => _StaffPinLoginTabViewState();
}

class _StaffPinLoginTabViewState extends State<StaffPinLoginTabView> {
  final _deviceCtrl = TextEditingController(text: 'Mobile • Flutter');
  String _role = 'waiter';
  String _pin = '';
  String? _errorMsg;
  bool _verifying = false;

  @override
  void dispose() {
    _deviceCtrl.dispose();
    super.dispose();
  }

  void _tapKey(String k) {
    if (_verifying) return;
    setState(() {
      if (k == 'Clear') {
        _pin = '';
      } else if (k == 'Back') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < 8) {
        _pin += k;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const roles = [
      ('waiter', 'Waiter', 'Tables & QR', AppColors.info),
      ('kitchen', 'Kitchen', 'KDS queue', AppColors.warning),
      ('counter', 'Counter', 'POS & bills', AppColors.available),
      ('manager', 'Manager', 'Overrides', AppColors.accent),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.activeSession != null) ...[
          StaffCard(
            child: Row(
              children: [
                const Icon(
                  LucideIcons.shieldCheck,
                  size: 18,
                  color: AppColors.available,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active: ${widget.activeSession!['staff_name'] ?? 'Staff'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      Text(
                        '${(widget.activeSession!['role'] ?? 'staff').toString().toUpperCase()} • ${widget.activeSession!['device_label'] ?? 'Terminal'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onLockSession != null)
                  TextButton(
                    onPressed: widget.onLockSession,
                    child: const Text(
                      'Lock',
                      style: TextStyle(
                        color: AppColors.destructive,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final w = (constraints.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: roles.map((r) {
                final selected = _role == r.$1;
                return InkWell(
                  onTap: () => setState(() => _role = r.$1),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: w,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? r.$4 : context.borderColor,
                        width: selected ? 1.8 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.$2,
                          style: GoogleFonts.poppins(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          r.$3,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: context.mutedTextColor,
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
        const SizedBox(height: 10),
        TextField(
          controller: _deviceCtrl,
          decoration: const InputDecoration(
            labelText: 'Device / Terminal Label',
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        StaffCard(
          child: Column(
            children: [
              Text(
                'Enter 4–8 digit $_role PIN',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.mutedTextColor,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  _pin.length < 4 ? 4 : _pin.length,
                  (i) => Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length
                          ? AppColors.primary
                          : context.borderColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 2.1,
                children: [
                  for (final k in ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'Clear', '0', 'Back'])
                    OutlinedButton(
                      onPressed: () => _tapKey(k),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: context.surfaceMutedColor,
                        foregroundColor: context.textColor,
                        side: BorderSide(color: context.borderColor),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: k == 'Back'
                          ? const Icon(LucideIcons.delete, size: 17)
                          : Text(
                              k,
                              style: GoogleFonts.poppins(
                                fontSize: k == 'Clear' ? 12 : 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                ],
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMsg!,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.destructive,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: (_pin.length < 4 || _verifying)
                      ? null
                      : () async {
                          setState(() {
                            _verifying = true;
                            _errorMsg = null;
                          });
                          try {
                            final ok = await widget.onSubmitPin(
                              _role,
                              _pin,
                              _deviceCtrl.text,
                            );
                            if (mounted && ok) {
                              setState(() => _pin = '');
                            }
                          } catch (e) {
                            if (mounted) {
                              setState(
                                () => _errorMsg = 'PIN check failed: $e',
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _verifying = false);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Text(
                    _verifying
                        ? 'Verifying...'
                        : 'Sign In as ${_role[0].toUpperCase()}${_role.substring(1)}',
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

class StaffDevicesTabView extends StatelessWidget {
  final List<StaffDeviceSessionModel> devices;
  final bool devicesAvailable;
  final VoidCallback? onRetry;
  final bool canManage;
  final Future<void> Function(String sessionId) onRevoke;
  final Future<void> Function() onRevokeAll;

  const StaffDevicesTabView({
    super.key,
    required this.devices,
    this.devicesAvailable = true,
    this.onRetry,
    required this.canManage,
    required this.onRevoke,
    required this.onRevokeAll,
  });

  @override
  Widget build(BuildContext context) {
    if (!canManage) {
      return StaffCard(
        child: Row(
          children: [
            const Icon(LucideIcons.shieldAlert,
                size: 18, color: AppColors.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Manager or Owner access is required to manage active devices.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final active = devices.where((d) => d.isActive).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Active Devices (${active.length})',
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
            if (active.isNotEmpty)
              TextButton(
                onPressed: onRevokeAll,
                child: const Text(
                  'Sign Out All',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.destructive,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (!devicesAvailable && active.isEmpty)
          StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            child: Column(
              children: [
                Text(
                  'Could not load active device sessions',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: context.mutedTextColor,
                  ),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: 8),
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              ],
            ),
          )
        else if (active.isEmpty)
          StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Center(
              child: Text(
                'No active PIN sessions found',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          )
        else
          ...active.map(
            (d) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: StaffCard(
                child: Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.available,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.deviceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            '${d.staffName} • ${d.role}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => onRevoke(d.id),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.destructive,
                        side: BorderSide(
                          color: AppColors.destructive.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child:
                          const Text('Revoke', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
