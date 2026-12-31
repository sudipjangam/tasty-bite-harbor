import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/staff_models.dart';

class StaffStatusBadge extends StatelessWidget {
  final String status;
  const StaffStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final s = status.trim().toLowerCase();
    final (label, color) = switch (s) {
      'working' => ('Working', AppColors.available),
      'on_leave' => ('On Leave', AppColors.warning),
      'inactive' => ('Inactive', AppColors.secondary),
      _ => ('Active', AppColors.primary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class StaffCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const StaffCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(13),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
        boxShadow: context.isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: child,
    );
    if (onTap == null) return box;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: box,
    );
  }
}

class StaffHeroHeader extends StatelessWidget {
  final String outletLabel;
  final int total;
  final int activeCount;
  final int onLeaveCount;
  final int inactiveCount;
  final VoidCallback onClockTap;
  final VoidCallback onAddTap;

  const StaffHeroHeader({
    super.key,
    required this.outletLabel,
    required this.total,
    required this.activeCount,
    required this.onLeaveCount,
    required this.inactiveCount,
    required this.onClockTap,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1E3A8A), Color(0xFF3730A3), Color(0xFF5B21B6)],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      outletLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                    Text(
                      'Staff Management',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onClockTap,
                icon: const Icon(LucideIcons.clock, size: 14),
                label: const Text('Clock', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                onPressed: onAddTap,
                icon: const Icon(LucideIcons.userPlus, size: 14),
                label: const Text('Add', style: TextStyle(fontSize: 12)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF312E81),
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _kpiTile(
                context,
                label: 'Total Staff',
                value: '$total',
                subtitle: 'Full roster',
                dotColor: AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiTile(
                context,
                label: 'Active / In',
                value: '$activeCount',
                subtitle: 'Active & working',
                dotColor: AppColors.available,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _kpiTile(
                context,
                label: 'On Leave',
                value: '$onLeaveCount',
                subtitle: 'Staff marked on leave',
                dotColor: AppColors.warning,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiTile(
                context,
                label: 'Inactive',
                value: '$inactiveCount',
                subtitle: 'Off roster',
                dotColor: AppColors.secondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _kpiTile(
    BuildContext context, {
    required String label,
    required String value,
    required String subtitle,
    required Color dotColor,
  }) {
    return StaffCard(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: context.textColor,
              height: 1.1,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              color: context.mutedTextColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Live Clock In / Out modal sheet matching redesign preview.
class StaffClockModal extends StatefulWidget {
  final List<StaffMemberModel> staff;
  final List<TimeClockEntryModel> clockEntries;
  final Future<void> Function(String staffId, bool isClockOut, String? openId, String? note)
      onConfirm;

  const StaffClockModal({
    super.key,
    required this.staff,
    required this.clockEntries,
    required this.onConfirm,
  });

  static Future<void> show(
    BuildContext context, {
    required List<StaffMemberModel> staff,
    required List<TimeClockEntryModel> clockEntries,
    required Future<void> Function(
      String staffId,
      bool isClockOut,
      String? openId,
      String? note,
    ) onConfirm,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StaffClockModal(
        staff: staff,
        clockEntries: clockEntries,
        onConfirm: onConfirm,
      ),
    );
  }

  @override
  State<StaffClockModal> createState() => _StaffClockModalState();
}

class _StaffClockModalState extends State<StaffClockModal> {
  final _notesCtrl = TextEditingController();
  Timer? _timer;
  DateTime _now = DateTime.now();
  String? _selectedStaffId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.staff.isNotEmpty) {
      _selectedStaffId = widget.staff.first.id;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _notesCtrl.dispose();
    super.dispose();
  }

  TimeClockEntryModel? _openEntryFor(String? sid) {
    if (sid == null) return null;
    for (final e in widget.clockEntries) {
      if (e.staffId == sid && e.isActiveSession) return e;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final open = _openEntryFor(_selectedStaffId);
    final isOut = open != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isOut
                    ? [const Color(0xFFDC2626), const Color(0xFFEF4444)]
                    : [const Color(0xFF059669), const Color(0xFF10B981)],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                Text(
                  DateFormat('EEEE, dd MMM yyyy').format(_now),
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  DateFormat('hh:mm:ss a').format(_now),
                  style: GoogleFonts.poppins(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _selectedStaffId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff Member'),
            items: widget.staff
                .map(
                  (s) => DropdownMenuItem(
                    value: s.id,
                    child: Text(
                      s.position?.isNotEmpty == true
                          ? '${s.fullName} (${s.position})'
                          : s.fullName,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _selectedStaffId = v),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              hintText: 'Shift start / end note...',
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: (_selectedStaffId == null || _saving)
                ? null
                : () async {
                    setState(() => _saving = true);
                    try {
                      await widget.onConfirm(
                        _selectedStaffId!,
                        isOut,
                        open?.id,
                        _notesCtrl.text.trim(),
                      );
                      if (context.mounted) Navigator.pop(context);
                    } catch (_) {
                      // Parent displays error toast; keep sheet open for retry.
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    isOut ? LucideIcons.logOut : LucideIcons.logIn,
                    size: 16,
                  ),
            label: Text(isOut ? 'Confirm Check Out' : 'Confirm Clock In'),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  isOut ? AppColors.destructive : AppColors.available,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Add / Edit Staff modal sheet with full Web parity fields.
class StaffFormSheet extends StatefulWidget {
  final StaffMemberModel? existing;
  final List<ShiftModel> shifts;
  final Future<void> Function(Map<String, dynamic> fields) onSave;

  const StaffFormSheet({
    super.key,
    this.existing,
    required this.shifts,
    required this.onSave,
  });

  static Future<void> show(
    BuildContext context, {
    StaffMemberModel? existing,
    required List<ShiftModel> shifts,
    required Future<void> Function(Map<String, dynamic> fields) onSave,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StaffFormSheet(
        existing: existing,
        shifts: shifts,
        onSave: onSave,
      ),
    );
  }

  @override
  State<StaffFormSheet> createState() => _StaffFormSheetState();
}

class _StaffFormSheetState extends State<StaffFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstCtrl;
  late final TextEditingController _lastCtrl;
  late final TextEditingController _posCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _salaryCtrl;
  late final TextEditingController _shiftCtrl;
  late final TextEditingController _emNameCtrl;
  late final TextEditingController _emPhoneCtrl;
  late final TextEditingController _notesCtrl;
  late String _status;
  late String _salaryType;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _firstCtrl = TextEditingController(text: e?.firstName ?? '');
    _lastCtrl = TextEditingController(text: e?.lastName ?? '');
    _posCtrl = TextEditingController(text: e?.position ?? '');
    _emailCtrl = TextEditingController(text: e?.email ?? '');
    _phoneCtrl = TextEditingController(text: e?.phone ?? '');
    _salaryCtrl = TextEditingController(
      text: (e?.salary != null && e!.salary! > 0)
          ? (e.salary == e.salary!.roundToDouble()
              ? e.salary!.toInt().toString()
              : e.salary!.toString())
          : '',
    );
    _shiftCtrl = TextEditingController(text: e?.shiftLabel ?? '');
    _emNameCtrl = TextEditingController(text: e?.emergencyContactName ?? '');
    _emPhoneCtrl = TextEditingController(text: e?.emergencyContactPhone ?? '');
    _notesCtrl = TextEditingController(text: e?.availabilityNotes ?? '');
    _status = e?.status ?? 'active';
    _salaryType = e?.salaryType ?? 'monthly';
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _posCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _salaryCtrl.dispose();
    _shiftCtrl.dispose();
    _emNameCtrl.dispose();
    _emPhoneCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => Form(
        key: _formKey,
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isEdit ? 'Edit Staff Member' : 'Add Staff Member',
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _firstCtrl,
                    decoration: const InputDecoration(labelText: 'First Name *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _lastCtrl,
                    decoration: const InputDecoration(labelText: 'Last Name *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _posCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Role / Position',
                      hintText: 'Waiter, Chef...',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: const [
                      'active',
                      'working',
                      'on_leave',
                      'inactive',
                    ].contains(_status)
                        ? _status
                        : 'active',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(
                        value: 'working',
                        child: Text('Working'),
                      ),
                      DropdownMenuItem(
                        value: 'on_leave',
                        child: Text('On Leave'),
                      ),
                      DropdownMenuItem(
                        value: 'inactive',
                        child: Text('Inactive'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _status = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email (links app login)',
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone Number'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _salaryCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Salary (₹)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: const ['monthly', 'daily', 'hourly']
                            .contains(_salaryType.toLowerCase())
                        ? _salaryType.toLowerCase()
                        : 'monthly',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Pay Type'),
                    items: const [
                      DropdownMenuItem(
                        value: 'monthly',
                        child: Text('Monthly'),
                      ),
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'hourly', child: Text('Hourly')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _salaryType = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _shiftCtrl,
              decoration: const InputDecoration(
                labelText: 'Preferred Shift',
                hintText: 'Morning / Evening',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _emNameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Emergency Contact'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _emPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration:
                        const InputDecoration(labelText: 'Emergency Phone'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: 'Availability Notes'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (!_formKey.currentState!.validate()) return;
                      setState(() => _saving = true);
                      try {
                        await widget.onSave({
                          'firstName': _firstCtrl.text,
                          'lastName': _lastCtrl.text,
                          'position': _posCtrl.text,
                          'email': _emailCtrl.text,
                          'phone': _phoneCtrl.text,
                          'salary': double.tryParse(_salaryCtrl.text.trim()),
                          'salaryType': _salaryType,
                          'shiftLabel': _shiftCtrl.text,
                          'emergencyName': _emNameCtrl.text,
                          'emergencyPhone': _emPhoneCtrl.text,
                          'availabilityNotes': _notesCtrl.text,
                          'status': _status,
                        });
                        if (context.mounted) Navigator.pop(context);
                      } catch (_) {
                        // Parent displays error toast; keep sheet open for retry.
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(_saving
                  ? 'Saving...'
                  : (isEdit ? 'Save Changes' : 'Add Staff Member')),
            ),
          ],
        ),
      ),
    );
  }
}
