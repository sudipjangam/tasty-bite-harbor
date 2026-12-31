import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/theme/app_theme.dart';
import '../data/staff_service.dart';
import '../models/staff_models.dart';
import 'widgets/staff_shared_widgets.dart';
import 'widgets/staff_tabs_views.dart';

/// Redesigned 5-tab Staff Management screen matching Web parity & approved UI preview:
/// Team | Shifts | Leaves | PIN Login | Devices + Staff Detail + Clock In/Out + Add/Edit.
class StaffScreen extends StatefulWidget {
  final int initialTab;
  final List<StaffMemberModel>? initialStaff;
  final List<ShiftModel>? initialShifts;
  final List<TimeClockEntryModel>? initialClockEntries;
  final List<StaffLeaveRequestModel>? initialLeaves;
  final List<StaffDeviceSessionModel>? initialDevices;

  const StaffScreen({
    super.key,
    this.initialTab = 0,
    this.initialStaff,
    this.initialShifts,
    this.initialClockEntries,
    this.initialLeaves,
    this.initialDevices,
  });

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  final _service = StaffService();
  final _storage = const FlutterSecureStorage();
  static const _pinSessionKey = 'staff_pin_session';
  static const _pinTokenKey = 'staff_pin_session_token';

  late int _tabIdx;
  bool _loading = false;
  bool _leavesOk = true;
  bool _devicesOk = true;
  int _pinGeneration = 0;
  final Set<String> _pendingLeaveIds = {};
  Map<String, dynamic>? _activePinSession;

  List<StaffMemberModel> _staff = [];
  List<ShiftModel> _shifts = [];
  List<TimeClockEntryModel> _clockEntries = [];
  List<StaffLeaveRequestModel> _leaves = [];
  List<StaffDeviceSessionModel> _devices = [];
  StaffMemberModel? _selectedStaff;

  bool get _hasTestFixtures =>
      widget.initialStaff != null ||
      widget.initialShifts != null ||
      widget.initialClockEntries != null ||
      widget.initialLeaves != null ||
      widget.initialDevices != null;

  @override
  void initState() {
    super.initState();
    _tabIdx = widget.initialTab.clamp(0, 4);
    if (_hasTestFixtures) {
      _staff = widget.initialStaff ?? [];
      _shifts = widget.initialShifts ?? [];
      _clockEntries = widget.initialClockEntries ?? [];
      _leaves = widget.initialLeaves ?? [];
      _devices = widget.initialDevices ?? [];
    } else {
      _restorePinSession();
      _loadAll();
    }
  }

  Future<void> _clearLocalPinSession() async {
    try {
      await _storage.delete(key: _pinSessionKey);
      await _storage.delete(key: _pinTokenKey);
    } catch (_) {}
    if (mounted) setState(() => _activePinSession = null);
  }

  Future<void> _restorePinSession() async {
    final gen = _pinGeneration;
    try {
      final raw = await _storage.read(key: _pinSessionKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final session = Map<String, dynamic>.from(decoded);
      final sid = session['session_id']?.toString() ?? '';
      final stillActive = await _service.isPinSessionActive(sid);
      if (!mounted || gen != _pinGeneration) return;
      if (!stillActive) {
        await _clearLocalPinSession();
        return;
      }
      setState(() => _activePinSession = session);
    } catch (_) {}
  }

  Future<void> _persistPinSession(Map<String, dynamic> data, int gen) async {
    if (gen != _pinGeneration) {
      final lateSid = data['session_id']?.toString() ?? '';
      if (lateSid.isNotEmpty) {
        try {
          await _service.revokeDeviceSession(lateSid);
        } catch (_) {}
      }
      return;
    }
    final sessionObj = <String, dynamic>{
      'session_id': data['session_id'],
      'session_token': data['session_token'],
      'restaurant_id': data['restaurant_id'],
      'profile_id': data['profile_id'],
      'staff_name': data['staff_name'] ?? 'Staff Member',
      'role': data['role'] ?? 'staff',
      'device_label': data['device_label'],
      'signed_in_at':
          data['signed_in_at'] ?? DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await _storage.write(key: _pinSessionKey, value: jsonEncode(sessionObj));
      final token = sessionObj['session_token']?.toString() ?? '';
      if (token.isNotEmpty) {
        await _storage.write(key: _pinTokenKey, value: token);
      }
    } catch (e) {
      debugPrint('[StaffScreen] pin session persist note: $e');
    }
    if (mounted && gen == _pinGeneration) {
      setState(() => _activePinSession = sessionObj);
    }
  }

  Future<void> _lockActivePinSession() async {
    _pinGeneration++;
    final sid = _activePinSession?['session_id']?.toString() ?? '';
    if (sid.isNotEmpty) {
      try {
        await _service.revokeDeviceSession(sid);
      } catch (_) {}
    }
    await _clearLocalPinSession();
    _toast('Terminal locked');
    await _loadAll(silent: true);
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final bundle = await _service.fetchAll(restaurantId: rid);
      if (!mounted) return;
      setState(() {
        _staff = bundle.staff;
        _shifts = bundle.shifts;
        _clockEntries = bundle.clockEntries;
        _leavesOk = bundle.leavesOk;
        _devicesOk = bundle.devicesOk;
        // Preserve previous list when read failed instead of showing fake empty state.
        if (bundle.leavesOk || _leaves.isEmpty) {
          _leaves = bundle.leaves;
        }
        if (bundle.devicesOk || _devices.isEmpty) {
          _devices = bundle.devices;
        }
        if (bundle.devicesOk && _activePinSession != null) {
          final activeId = _activePinSession!['session_id']?.toString() ?? '';
          final stillActive =
              bundle.devices.any((d) => d.id == activeId && d.isActive);
          if (activeId.isNotEmpty && !stillActive) {
            unawaited(_clearLocalPinSession());
          }
        }
        if (_selectedStaff != null) {
          _selectedStaff = _staff
              .where((s) => s.id == _selectedStaff!.id)
              .cast<StaffMemberModel?>()
              .firstWhere((_) => true, orElse: () => null);
        }
        _loading = false;
      });
    } catch (e) {
      debugPrint('[StaffScreen] load error: $e');
      if (mounted) setState(() => _loading = false);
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

  Future<void> _openClockModal() async {
    if (_staff.isEmpty) {
      _toast('Add a staff member first', isError: true);
      return;
    }
    await StaffClockModal.show(
      context,
      staff: _staff,
      clockEntries: _clockEntries,
      onConfirm: (staffId, isClockOut, openId, note) async {
        final rid = AccessController().restaurantId ?? '';
        StaffMemberModel? member;
        for (final s in _staff) {
          if (s.id == staffId) {
            member = s;
            break;
          }
        }
        try {
          if (isClockOut && openId != null) {
            final res = await _service.clockOut(
              restaurantId: rid,
              staffId: staffId,
              clockRowId: openId,
              staffMember: member,
              notes: note,
            );
            _toast(res.queued
                ? 'Checked out offline (queued) ✓'
                : 'Checked out ✓');
          } else {
            final res = await _service.clockIn(
              restaurantId: rid,
              staffId: staffId,
              staffMember: member,
              notes: note,
            );
            _toast(res.queued
                ? 'Clocked in offline (queued) ✓'
                : 'Clocked in ✓');
          }
          await _loadAll(silent: true);
        } catch (e) {
          _toast('Attendance failed: $e', isError: true);
          rethrow;
        }
      },
    );
  }

  Future<void> _openStaffForm({StaffMemberModel? existing}) async {
    await StaffFormSheet.show(
      context,
      existing: existing,
      shifts: _shifts,
      onSave: (fields) async {
        final rid = AccessController().restaurantId ?? '';
        try {
          final queued = await _service.upsertStaff(
            existingId: existing?.id,
            restaurantId: rid,
            firstName: (fields['firstName'] ?? '').toString(),
            lastName: (fields['lastName'] ?? '').toString(),
            position: fields['position']?.toString(),
            email: fields['email']?.toString(),
            phone: fields['phone']?.toString(),
            salary: fields['salary'] as double?,
            salaryType: fields['salaryType']?.toString(),
            shiftLabel: fields['shiftLabel']?.toString(),
            emergencyName: fields['emergencyName']?.toString(),
            emergencyPhone: fields['emergencyPhone']?.toString(),
            availabilityNotes: fields['availabilityNotes']?.toString(),
            status: (fields['status'] ?? 'active').toString(),
          );
          _toast(queued
              ? 'Staff saved offline (queued) ✓'
              : (existing != null ? 'Profile updated ✓' : 'Staff added ✓'));
          await _loadAll(silent: true);
        } catch (e) {
          _toast('Save failed: $e', isError: true);
          rethrow;
        }
      },
    );
  }

  Future<void> _confirmDeleteStaff(StaffMemberModel member) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Staff Member?'),
        content: Text('Remove ${member.fullName} from roster?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteStaff(
        staffId: member.id,
        restaurantId: AccessController().restaurantId ?? '',
      );
      _toast('Staff removed');
      await _loadAll(silent: true);
    } catch (e) {
      _toast('Delete failed: $e', isError: true);
    }
  }

  Future<void> _openCreateShiftDialog() async {
    final nameCtrl = TextEditingController();
    final startCtrl = TextEditingController(text: '09:00');
    final endCtrl = TextEditingController(text: '17:00');
    final graceCtrl = TextEditingController(text: '15');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Shift'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Shift Name *'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: startCtrl,
                    decoration: const InputDecoration(labelText: 'Start (HH:mm)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: endCtrl,
                    decoration: const InputDecoration(labelText: 'End (HH:mm)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: graceCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Grace (minutes)'),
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
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final start = startCtrl.text.trim();
    final end = endCtrl.text.trim();
    final grace = int.tryParse(graceCtrl.text.trim()) ?? 15;
    nameCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    graceCtrl.dispose();

    if (ok == true && name.isNotEmpty) {
      try {
        final queued = await _service.createShift(
          restaurantId: AccessController().restaurantId ?? '',
          name: name,
          startTime: start,
          endTime: end,
          graceMinutes: grace,
        );
        _toast(queued ? 'Shift saved offline (queued) ✓' : 'Shift created ✓');
        await _loadAll(silent: true);
      } catch (e) {
        _toast('Failed to create shift: $e', isError: true);
      }
    }
  }

  Future<void> _openLeaveRequestDialog() async {
    if (_staff.isEmpty) {
      _toast('Add a staff member first', isError: true);
      return;
    }
    String staffId = _staff.first.id;
    String leaveType = 'casual';
    DateTime day = DateTime.now().add(const Duration(days: 1));
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('New Leave Request'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: staffId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Staff Member'),
                items: _staff
                    .map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(s.fullName, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => staffId = v);
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: leaveType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Leave Type'),
                items: const [
                  DropdownMenuItem(value: 'casual', child: Text('Casual')),
                  DropdownMenuItem(value: 'sick', child: Text('Sick')),
                  DropdownMenuItem(value: 'personal', child: Text('Personal')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => leaveType = v);
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: ctx,
                    initialDate: day,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 180)),
                  );
                  if (p != null && ctx.mounted) setDlg(() => day = p);
                },
                child: Text('Date: ${day.day}/${day.month}/${day.year}'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Reason'),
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
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();

    if (ok == true) {
      try {
        await _service.createLeaveRequest(
          restaurantId: AccessController().restaurantId ?? '',
          staffId: staffId,
          leaveType: leaveType,
          startDate: day,
          endDate: day,
          reason: reason,
        );
        _toast('Leave request created ✓');
        await _loadAll(silent: true);
      } catch (e) {
        _toast('Could not submit leave: $e', isError: true);
      }
    }
  }

  Future<void> _decideLeave(String leaveId, bool approve) async {
    if (!AccessController().isOwnerOrAdmin ||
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
      _toast(approve ? 'Leave approved ✓' : 'Leave denied');
      await _loadAll(silent: true);
    } catch (e) {
      _toast('Leave update failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _pendingLeaveIds.remove(leaveId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = AccessController();
    final outletLabel = (access.restaurantName?.trim().isNotEmpty == true)
        ? access.restaurantName!.trim()
        : 'My Restaurant';
    final activeCount = _staff.where((s) => s.isActiveOrWorking).length;
    final onLeaveCount = _staff.where((s) => s.isOnLeave).length;
    final inactiveCount = _staff.where((s) => s.isInactive).length;

    return Scaffold(
      backgroundColor: context.bgColor,
      body: SafeArea(
        child: Column(
          children: [
            const OfflineStatusBanner(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  if (_hasTestFixtures) return;
                  await _loadAll();
                },
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_loading && _staff.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: LinearProgressIndicator(
                            minHeight: 2.5,
                            color: AppColors.primary,
                            backgroundColor: context.surfaceMutedColor,
                          ),
                        ),
                      if (_selectedStaff != null)
                        StaffDetailView(
                          staff: _selectedStaff!,
                          clockEntries: _clockEntries,
                          leaves: _leaves,
                          onBack: () => setState(() => _selectedStaff = null),
                          onEdit: () => _openStaffForm(existing: _selectedStaff),
                          onToggleStatus: (nextStatus) async {
                            try {
                              await _service.updateStaffStatus(
                                staffId: _selectedStaff!.id,
                                restaurantId: access.restaurantId ?? '',
                                status: nextStatus,
                              );
                              _toast('Status updated ✓');
                              await _loadAll(silent: true);
                            } catch (e) {
                              _toast('Status update failed: $e', isError: true);
                            }
                          },
                        )
                      else ...[
                        StaffHeroHeader(
                          outletLabel: outletLabel,
                          total: _staff.length,
                          activeCount: activeCount,
                          onLeaveCount: onLeaveCount,
                          inactiveCount: inactiveCount,
                          onClockTap: _openClockModal,
                          onAddTap: () => _openStaffForm(),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: context.surfaceMutedColor,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: context.borderColor),
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _tabPill(0, 'Team'),
                                _tabPill(1, 'Shifts'),
                                _tabPill(2, 'Leaves'),
                                _tabPill(3, 'PIN'),
                                _tabPill(4, 'Devices'),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        switch (_tabIdx) {
                          0 => StaffTeamTabView(
                              staff: _staff,
                              onSelectStaff: (m) =>
                                  setState(() => _selectedStaff = m),
                              onDeleteStaff: _confirmDeleteStaff,
                            ),
                          1 => StaffShiftsTabView(
                              shifts: _shifts,
                              onAddShift: _openCreateShiftDialog,
                              onDeleteShift: (sh) async {
                                try {
                                  await _service.deleteShift(
                                    shiftId: sh.id,
                                    restaurantId: access.restaurantId ?? '',
                                  );
                                  _toast('Shift deleted');
                                  await _loadAll(silent: true);
                                } catch (e) {
                                  _toast('Delete failed: $e', isError: true);
                                }
                              },
                            ),
                          2 => StaffLeavesTabView(
                              leaves: _leaves,
                              leavesAvailable: _leavesOk,
                              onRetry: () => _loadAll(),
                              canApprove: access.isOwnerOrAdmin,
                              pendingIds: _pendingLeaveIds,
                              onRequestLeave: _openLeaveRequestDialog,
                              onDecideLeave: _decideLeave,
                            ),
                          3 => StaffPinLoginTabView(
                              activeSession: _activePinSession,
                              onLockSession: _lockActivePinSession,
                              onSubmitPin: (role, pin, label) async {
                                final rid = access.restaurantId ?? '';
                                final gen = ++_pinGeneration;
                                try {
                                  final res = await _service.verifyPinSession(
                                    restaurantId: rid,
                                    pin: pin,
                                    role: role,
                                    deviceLabel: label,
                                  );
                                  if (res['valid'] == true) {
                                    if (gen != _pinGeneration) {
                                      final lateSid =
                                          res['session_id']?.toString() ?? '';
                                      if (lateSid.isNotEmpty) {
                                        try {
                                          await _service
                                              .revokeDeviceSession(lateSid);
                                        } catch (_) {}
                                      }
                                      return false;
                                    }
                                    await _persistPinSession(res, gen);
                                    _toast(
                                      'Signed in as ${res['staff_name'] ?? 'Staff'} ✓',
                                    );
                                    await _loadAll(silent: true);
                                    return true;
                                  }
                                  _toast(
                                    res['error']?.toString() ?? 'Invalid PIN',
                                    isError: true,
                                  );
                                  return false;
                                } catch (e) {
                                  _toast(
                                    'PIN verification failed: $e',
                                    isError: true,
                                  );
                                  rethrow;
                                }
                              },
                            ),
                          _ => StaffDevicesTabView(
                              devices: _devices,
                              devicesAvailable: _devicesOk,
                              onRetry: () => _loadAll(),
                              canManage:
                                  access.isOwnerOrAdmin || access.isManager,
                              onRevoke: (id) async {
                                try {
                                  await _service.revokeDeviceSession(id);
                                  if (_activePinSession?['session_id']
                                          ?.toString() ==
                                      id) {
                                    _pinGeneration++;
                                    await _clearLocalPinSession();
                                  }
                                  _toast('Device signed out');
                                  await _loadAll(silent: true);
                                } catch (e) {
                                  _toast('Revoke failed: $e', isError: true);
                                }
                              },
                              onRevokeAll: () async {
                                try {
                                  await _service.revokeAllDeviceSessions(
                                    access.restaurantId ?? '',
                                  );
                                  _pinGeneration++;
                                  await _clearLocalPinSession();
                                  _toast('All devices signed out');
                                  await _loadAll(silent: true);
                                } catch (e) {
                                  _toast('Sign out all failed: $e',
                                      isError: true);
                                }
                              },
                            ),
                        },
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabPill(int idx, String label) {
    final active = _tabIdx == idx;
    return InkWell(
      onTap: () => setState(() => _tabIdx = idx),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? context.cardColor : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active && !context.isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                  ),
                ]
              : const [],
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.primary : context.mutedTextColor,
          ),
        ),
      ),
    );
  }
}
