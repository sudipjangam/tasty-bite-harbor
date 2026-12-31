import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';
import '../models/staff_models.dart';

class StaffScreen extends StatefulWidget {
  final int initialTab;
  final List<StaffMemberModel>? initialStaff;
  final List<ShiftModel>? initialShifts;
  final List<TimeClockEntryModel>? initialClockEntries;

  const StaffScreen({
    super.key,
    this.initialTab = 0,
    this.initialStaff,
    this.initialShifts,
    this.initialClockEntries,
  });

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  List<StaffMemberModel> _staff = [];
  List<ShiftModel> _shifts = [];
  List<TimeClockEntryModel> _clockEntries = [];
  String _searchQuery = '';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    if (widget.initialStaff != null ||
        widget.initialShifts != null ||
        widget.initialClockEntries != null) {
      _staff = widget.initialStaff ?? [];
      _shifts = widget.initialShifts ?? [];
      _clockEntries = widget.initialClockEntries ?? [];
    } else {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    List<Map<String, dynamic>> staffRows = [];
    List<Map<String, dynamic>> shiftRows = [];
    List<Map<String, dynamic>> clockRows = [];

    var sOk = false;
    var shOk = false;
    var cOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final sRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('first_name'),
            );
            staffRows = List<Map<String, dynamic>>.from(sRes);
            sOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('staff', rid, staffRows)
                  .catchError((Object e) {
                debugPrint('[StaffScreen] staff cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[StaffScreen] staff load error: $e');
          }
        }(),
        () async {
          try {
            final shRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('shifts')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('start_time'),
            );
            shiftRows = List<Map<String, dynamic>>.from(shRes);
            shOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('shifts', rid, shiftRows)
                  .catchError((Object e) {
                debugPrint('[StaffScreen] shifts cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[StaffScreen] shifts load error: $e');
          }
        }(),
        () async {
          try {
            final clRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff_time_clock')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('clock_in', ascending: false)
                  .limit(40),
            );
            clockRows = List<Map<String, dynamic>>.from(clRes);
            cOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('staff_time_clock', rid, clockRows)
                  .catchError((Object e) {
                debugPrint('[StaffScreen] clock cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[StaffScreen] clock load error: $e');
          }
        }(),
      ]);
      if (sOk || shOk || cOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        debugPrint('[StaffScreen] load error: $firstErr');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!sOk) {
      staffRows = await OfflineSyncManager().loadSnapshot('staff', rid);
    }
    if (!shOk) {
      shiftRows = await OfflineSyncManager().loadSnapshot('shifts', rid);
    }
    if (!cOk) {
      clockRows =
          await OfflineSyncManager().loadSnapshot('staff_time_clock', rid);
    }

    staffRows =
        await OfflineSyncManager().mergeWithMirrors('staff', rid, staffRows);
    shiftRows =
        await OfflineSyncManager().mergeWithMirrors('shifts', rid, shiftRows);
    clockRows = await OfflineSyncManager()
        .mergeWithMirrors('staff_time_clock', rid, clockRows);

    if (!mounted) return;
    setState(() {
      _staff = staffRows.map(StaffMemberModel.fromJson).toList();
      _shifts = shiftRows.map(ShiftModel.fromJson).toList();
      _clockEntries = clockRows.map(TimeClockEntryModel.fromJson).toList();
      _loading = false;
    });
  }

  TimeClockEntryModel? _activeEntryFor(String staffId) {
    for (final e in _clockEntries) {
      if (e.staffId == staffId && e.isActiveSession) return e;
    }
    return null;
  }

  Future<void> _toggleClock(StaffMemberModel member) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;

    final activeEntry = _activeEntryFor(member.id);
    final action = activeEntry != null || member.isWorking ? 'out' : 'in';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client.functions.invoke(
          'record-clock-entry',
          body: {
            'staff_id': member.id,
            'restaurant_id': rid,
            'action': action,
            'notes': 'Mobile POS',
          },
        );
        ConnectivityService().reportNetworkSuccess();
        await _loadAll();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                action == 'in'
                    ? '${member.fullName} clocked in'
                    : '${member.fullName} clocked out',
              ),
              backgroundColor: AppColors.success,
            ),
          );
        }
        return;
      } catch (e) {
        debugPrint('[StaffScreen] clock edge fallback -> direct/queue: $e');
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    if (action == 'in') {
      final entryPayload = <String, dynamic>{
        'id': _uuid.v4(),
        'staff_id': member.id,
        'restaurant_id': rid,
        'clock_in': nowIso,
        'clock_in_status': 'on_time',
        'notes': 'Mobile Offline Clock-In',
        '_action': 'in',
      };
      await OfflineSyncManager()
          .upsertLocalMirror('staff_time_clock', rid, entryPayload);
      await OfflineSyncManager().upsertLocalMirror(
        'staff',
        rid,
        member.copyWith(status: 'working').toJson(),
      );
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'staff_clock_entry',
          operation: 'upsert',
          payload: entryPayload,
        );
      }
      if (mounted) {
        setState(() {
          _clockEntries.insert(0, TimeClockEntryModel.fromJson(entryPayload));
          final idx = _staff.indexWhere((s) => s.id == member.id);
          if (idx >= 0) _staff[idx] = member.copyWith(status: 'working');
        });
      }
    } else if (activeEntry != null) {
      final updatePayload = <String, dynamic>{
        'id': activeEntry.id,
        'staff_id': member.id,
        'restaurant_id': rid,
        'clock_out': nowIso,
        '_action': 'out',
      };
      await OfflineSyncManager()
          .upsertLocalMirror('staff_time_clock', rid, updatePayload);
      await OfflineSyncManager().upsertLocalMirror(
        'staff',
        rid,
        member.copyWith(status: 'active').toJson(),
      );
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'staff_clock_entry',
          operation: 'update',
          payload: updatePayload,
        );
      }
      if (mounted) {
        setState(() {
          final eIdx = _clockEntries.indexWhere((e) => e.id == activeEntry.id);
          if (eIdx >= 0) {
            _clockEntries[eIdx] = TimeClockEntryModel(
              id: activeEntry.id,
              staffId: activeEntry.staffId,
              restaurantId: activeEntry.restaurantId,
              shiftId: activeEntry.shiftId,
              clockIn: activeEntry.clockIn,
              clockOut: DateTime.now(),
              clockInStatus: activeEntry.clockInStatus,
              minutesVariance: activeEntry.minutesVariance,
              notes: activeEntry.notes,
            );
          }
          final idx = _staff.indexWhere((s) => s.id == member.id);
          if (idx >= 0) _staff[idx] = member.copyWith(status: 'active');
        });
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${member.fullName} clocked $action offline (queued to sync)',
          ),
          backgroundColor: AppColors.warning,
        ),
      );
    }
  }

  Future<void> _openAddStaffDialog() async {
    final rid = AccessController().restaurantId ?? '';
    final firstCtrl = TextEditingController();
    final lastCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final posCtrl = TextEditingController(text: 'Server');

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Add Staff Member'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: firstCtrl,
                decoration: const InputDecoration(labelText: 'First Name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: lastCtrl,
                decoration: const InputDecoration(labelText: 'Last Name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: posCtrl,
                decoration: const InputDecoration(labelText: 'Role / Position'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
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
              if (firstCtrl.text.trim().isEmpty) return;
              Navigator.pop(dCtx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'first_name': firstCtrl.text.trim(),
        'last_name': lastCtrl.text.trim(),
        'position': posCtrl.text.trim().isEmpty ? 'Staff' : posCtrl.text.trim(),
        if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
        'status': 'active',
        'employment_type': 'full_time',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };

      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('staff').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[StaffScreen] insert error -> queue: $e');
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }

      await OfflineSyncManager().upsertLocalMirror('staff', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'staff_member',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) {
        setState(() => _staff.insert(0, StaffMemberModel.fromJson(payload)));
      }
    }

    firstCtrl.dispose();
    lastCtrl.dispose();
    phoneCtrl.dispose();
    posCtrl.dispose();
  }

  Future<void> _openAddShiftDialog() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final startCtrl = TextEditingController(text: '09:00');
    final endCtrl = TextEditingController(text: '18:00');

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Create Shift'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Shift Name *',
                hintText: 'e.g. Morning Shift',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: startCtrl,
              decoration: const InputDecoration(labelText: 'Start Time (HH:MM)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: endCtrl,
              decoration: const InputDecoration(labelText: 'End Time (HH:MM)'),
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
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(dCtx, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'name': nameCtrl.text.trim(),
        'start_time': startCtrl.text.trim(),
        'end_time': endCtrl.text.trim(),
        'grace_period_minutes': 15,
        'auto_clock_out_minutes': 480,
        'color': '#3B82F6',
        'is_active': true,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('shifts').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[StaffScreen] add shift error -> queue: $e');
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }

      await OfflineSyncManager().upsertLocalMirror('shifts', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'staff_shift',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) {
        setState(() => _shifts.add(ShiftModel.fromJson(payload)));
      }
    }

    nameCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
  }

  Color _parseColor(String hex) {
    final cleaned = hex.replaceAll('#', '');
    final value = int.tryParse(cleaned, radix: 16);
    if (value == null) return AppColors.info;
    return Color(cleaned.length == 6 ? (0xFF000000 | value) : value);
  }

  @override
  Widget build(BuildContext context) {
    final workingCount = _staff.where((s) => s.isWorking).length;
    final filteredStaff = _staff.where((s) {
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return s.fullName.toLowerCase().contains(q) ||
          (s.position ?? '').toLowerCase().contains(q) ||
          (s.phone ?? '').toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Text(
          'Staff & Shifts',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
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
              if (v == 'staff') _openAddStaffDialog();
              if (v == 'shift') _openAddShiftDialog();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'staff', child: Text('Add Staff Member')),
              PopupMenuItem(value: 'shift', child: Text('Add Shift')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Team (${_staff.length})'),
            Tab(text: 'Clock ($workingCount on)'),
            Tab(text: 'Shifts (${_shifts.length})'),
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
                      _buildTeamTab(context, filteredStaff),
                      _buildTimeClockTab(context),
                      _buildShiftsTab(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeamTab(BuildContext context, List<StaffMemberModel> members) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: const InputDecoration(
              hintText: 'Search staff by name, role, phone...',
              prefixIcon: Icon(LucideIcons.search, size: 17),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: members.isEmpty
              ? Center(
                  child: Text(
                    'No staff members found.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: context.mutedTextColor,
                    ),
                  ),
                )
              : ResponsiveMasonryList<StaffMemberModel>(
                  items: members,
                  minTileWidth: 320,
                  columnSpacing: 10,
                  maxColumns: 3,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemBuilder: (ctx, member) {
                    final working =
                        member.isWorking || _activeEntryFor(member.id) != null;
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
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: (working
                                        ? AppColors.success
                                        : AppColors.primary)
                                    .withValues(alpha: 0.14),
                                child: Text(
                                  member.initials,
                                  style: GoogleFonts.poppins(
                                    fontWeight: FontWeight.w700,
                                    color: working
                                        ? AppColors.success
                                        : AppColors.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.fullName,
                                      style: GoogleFonts.poppins(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: ctx.textColor,
                                      ),
                                    ),
                                    Text(
                                      member.position ?? 'Team Member',
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        color: ctx.mutedTextColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: (working
                                          ? AppColors.success
                                          : AppColors.info)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  working
                                      ? 'Working'
                                      : member.status.toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: working
                                        ? AppColors.success
                                        : AppColors.info,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  member.phone ??
                                      member.email ??
                                      'No contact',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: ctx.mutedTextColor,
                                  ),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _toggleClock(member),
                                icon: Icon(
                                  working
                                      ? LucideIcons.logOut
                                      : LucideIcons.logIn,
                                  size: 14,
                                ),
                                label: Text(
                                    working ? 'Clock Out' : 'Clock In'),
                              ),
                            ],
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

  Widget _buildTimeClockTab(BuildContext context) {
    final staffById = {for (final s in _staff) s.id: s};
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          'Quick Attendance',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _staff.map((m) {
            final working = m.isWorking || _activeEntryFor(m.id) != null;
            return ActionChip(
              avatar: Icon(
                working ? LucideIcons.checkCircle2 : LucideIcons.clock,
                size: 16,
                color: working ? AppColors.success : context.mutedTextColor,
              ),
              label: Text('${m.firstName} • ${working ? 'Out' : 'In'}'),
              onPressed: () => _toggleClock(m),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        Text(
          'Recent Clock Activity',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 8),
        if (_clockEntries.isEmpty)
          Text(
            'No clock entries found.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: context.mutedTextColor,
            ),
          )
        else
          ..._clockEntries.map((entry) {
            final member = staffById[entry.staffId];
            final name = member?.fullName ?? 'Staff #${entry.staffId.substring(0, 4)}';
            final active = entry.isActiveSession;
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
                  Icon(
                    active ? LucideIcons.timer : LucideIcons.checkCircle,
                    color: active ? AppColors.success : AppColors.info,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          'In: ${DateFormat('dd MMM, hh:mm a').format(entry.clockIn.toLocal())}'
                          '${entry.clockOut != null ? ' • Out: ${DateFormat('hh:mm a').format(entry.clockOut!.toLocal())}' : ' • Active now'}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (entry.clockInStatus != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        entry.clockInStatus!.replaceAll('_', ' ').toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildShiftsTab(BuildContext context) {
    if (_shifts.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openAddShiftDialog,
          icon: const Icon(LucideIcons.plus, size: 16),
          label: const Text('Create First Shift'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _shifts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final shift = _shifts[idx];
        final accent = _parseColor(shift.colorHex);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 46,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shift.name,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${shift.startTime} – ${shift.endTime} • Grace ${shift.gracePeriodMinutes}m',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (shift.isActive ? AppColors.success : AppColors.warning)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  shift.isActive ? 'ACTIVE' : 'PAUSED',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: shift.isActive ? AppColors.success : AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
