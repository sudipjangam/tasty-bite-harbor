import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../models/staff_models.dart';

class StaffBundle {
  final List<StaffMemberModel> staff;
  final List<ShiftModel> shifts;
  final List<TimeClockEntryModel> clockEntries;
  final List<StaffLeaveRequestModel> leaves;
  final List<StaffDeviceSessionModel> devices;
  final bool leavesOk;
  final bool devicesOk;
  final bool offlineCacheUsed;

  const StaffBundle({
    this.staff = const [],
    this.shifts = const [],
    this.clockEntries = const [],
    this.leaves = const [],
    this.devices = const [],
    this.leavesOk = true,
    this.devicesOk = true,
    this.offlineCacheUsed = false,
  });
}

class StaffService {
  static final StaffService _instance = StaffService._internal();
  factory StaffService() => _instance;
  StaffService._internal();
  static const _uuid = Uuid();
  static const int _pageSize = 200;
  static const int _maxPages = 50;

  Future<({List<Map<String, dynamic>> rows, bool truncated})> _fetchPaged(
    Future<List<dynamic>> Function(int from, int to) fetchPage,
  ) async {
    final rows = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (var p = 0; p < _maxPages; p++) {
      final from = p * _pageSize;
      final raw = await SupabaseConfig.runRead(
        () => fetchPage(from, from + _pageSize - 1),
      );
      final batch = List<Map<String, dynamic>>.from(raw);
      for (final r in batch) {
        final id = r['id']?.toString();
        if (id != null && id.isNotEmpty) {
          if (seen.add(id)) rows.add(r);
        } else {
          rows.add(r);
        }
      }
      if (batch.length < _pageSize) {
        return (rows: rows, truncated: false);
      }
    }
    return (rows: rows, truncated: true);
  }

  List<Map<String, dynamic>> _mergeById(
    List<Map<String, dynamic>> primary,
    List<Map<String, dynamic>> secondary,
  ) {
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final r in [...primary, ...secondary]) {
      final id = r['id']?.toString();
      if (id != null && id.isNotEmpty) {
        if (seen.add(id)) out.add(r);
      } else {
        out.add(r);
      }
    }
    return out;
  }

  Future<StaffBundle> fetchAll({required String restaurantId}) async {
    final access = AccessController();
    final canSeeDevices = access.isOwnerOrAdmin || access.isManager;

    List<Map<String, dynamic>> staffRows = [];
    List<Map<String, dynamic>> shiftRows = [];
    List<Map<String, dynamic>> clockRows = [];
    List<Map<String, dynamic>> leaveRows = [];
    List<Map<String, dynamic>> deviceRows = [];
    Map<String, String> profileNames = {};

    var sOk = false;
    var shOk = false;
    var cOk = false;
    var leavesOk = false;
    var devicesOk = !canSeeDevices;
    var offlineUsed = false;
    Object? firstErr;

    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .order('first_name'),
            );
            staffRows = List<Map<String, dynamic>>.from(res);
            sOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('staff', restaurantId, staffRows)
                  .catchError((Object e) {
                debugPrint('[StaffService] staff cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[StaffService] staff error: $e');
          }
        }(),
        () async {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('shifts')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .order('start_time'),
            );
            shiftRows = List<Map<String, dynamic>>.from(res);
            shOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('shifts', restaurantId, shiftRows)
                  .catchError((Object e) {
                debugPrint('[StaffService] shifts cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[StaffService] shifts error: $e');
          }
        }(),
        () async {
          try {
            // Fetch open attendance rows independently so older shifts remain closeable.
            // Keep open-before-recent sequential so a clock-out mid-fetch cannot drop the row.
            final openRes = await _fetchPaged(
              (from, to) => SupabaseConfig.client
                  .from('staff_time_clock')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .isFilter('clock_out', null)
                  .order('clock_in', ascending: false)
                  .order('id', ascending: false)
                  .range(from, to),
            );
            final recentRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff_time_clock')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .order('clock_in', ascending: false)
                  .limit(100),
            );
            clockRows = _mergeById(
              openRes.rows,
              List<Map<String, dynamic>>.from(recentRes),
            );
            cOk = true;
            if (openRes.truncated) {
              debugPrint('[StaffService] open clock rows truncated at $_maxPages pages');
            }
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('staff_time_clock', restaurantId, clockRows)
                  .catchError((Object e) {
                debugPrint('[StaffService] time_clock cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[StaffService] time_clock error: $e');
          }
        }(),
        () async {
          try {
            // Keep pending-before-history sequential so status transitions mid-fetch remain visible.
            final pendingRes = await _fetchPaged(
              (from, to) => SupabaseConfig.client
                  .from('staff_leave_requests')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .eq('status', 'pending')
                  .order('created_at', ascending: false)
                  .order('id', ascending: false)
                  .range(from, to),
            );
            final histRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('staff_leave_requests')
                  .select()
                  .eq('restaurant_id', restaurantId)
                  .neq('status', 'pending')
                  .order('created_at', ascending: false)
                  .limit(100),
            );
            leaveRows = _mergeById(
              pendingRes.rows,
              List<Map<String, dynamic>>.from(histRes),
            );
            leavesOk = !pendingRes.truncated;
            if (pendingRes.truncated) {
              debugPrint('[StaffService] pending leaves truncated at $_maxPages pages');
            }
          } catch (e) {
            debugPrint('[StaffService] leaves note: $e');
          }
        }(),
        if (canSeeDevices)
          () async {
            try {
              // Keep active-before-revoked sequential so revocations mid-fetch never drop rows.
              final activeRes = await _fetchPaged(
                (from, to) => SupabaseConfig.client
                    .from('staff_device_sessions')
                    .select(
                      'id, restaurant_id, profile_id, role, device_label, signed_in_at, last_seen_at, revoked_at',
                    )
                    .eq('restaurant_id', restaurantId)
                    .isFilter('revoked_at', null)
                    .order('signed_in_at', ascending: false)
                    .order('id', ascending: false)
                    .range(from, to),
              );
              final revokedRes = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('staff_device_sessions')
                    .select(
                      'id, restaurant_id, profile_id, role, device_label, signed_in_at, last_seen_at, revoked_at',
                    )
                    .eq('restaurant_id', restaurantId)
                    .not('revoked_at', 'is', null)
                    .order('signed_in_at', ascending: false)
                    .limit(50),
              );
              deviceRows = _mergeById(
                activeRes.rows,
                List<Map<String, dynamic>>.from(revokedRes),
              );
              final pids = deviceRows
                  .map((r) => r['profile_id']?.toString() ?? '')
                  .where((s) => s.isNotEmpty)
                  .toSet()
                  .toList();
              if (pids.isNotEmpty) {
                final pRes = await SupabaseConfig.runRead(
                  () => SupabaseConfig.client
                      .from('profiles')
                      .select('id, first_name, last_name, email')
                      .inFilter('id', pids),
                );
                for (final p in List<Map<String, dynamic>>.from(pRes)) {
                  final id = p['id']?.toString() ?? '';
                  final full = [p['first_name'], p['last_name']]
                      .where((e) => e != null && e.toString().trim().isNotEmpty)
                      .join(' ')
                      .trim();
                  if (id.isNotEmpty) {
                    profileNames[id] = full.isNotEmpty
                        ? full
                        : (p['email']?.toString() ?? 'Staff Member');
                  }
                }
              }
              devicesOk = !activeRes.truncated;
            } catch (e) {
              debugPrint('[StaffService] devices note: $e');
            }
          }(),
      ]);

      if (sOk || shOk || cOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!sOk) {
      offlineUsed = true;
      staffRows = await OfflineSyncManager().loadSnapshot('staff', restaurantId);
    }
    if (!shOk) {
      offlineUsed = true;
      shiftRows =
          await OfflineSyncManager().loadSnapshot('shifts', restaurantId);
    }
    if (!cOk) {
      offlineUsed = true;
      clockRows = await OfflineSyncManager()
          .loadSnapshot('staff_time_clock', restaurantId);
    }

    staffRows =
        await OfflineSyncManager().mergeWithMirrors('staff', restaurantId, staffRows);
    shiftRows =
        await OfflineSyncManager().mergeWithMirrors('shifts', restaurantId, shiftRows);
    clockRows = await OfflineSyncManager()
        .mergeWithMirrors('staff_time_clock', restaurantId, clockRows);

    final staff = staffRows.map(StaffMemberModel.fromJson).toList();
    final staffById = {for (final s in staff) s.id: s};

    final leaves = leaveRows.map((row) {
      final m = staffById[row['staff_id']?.toString()];
      return StaffLeaveRequestModel.fromJson(
        row,
        staffName: m?.fullName ?? 'Staff Member',
        staffRole: m?.position ?? '',
      );
    }).toList();

    final devices = deviceRows.map((row) {
      final pid = row['profile_id']?.toString() ?? '';
      return StaffDeviceSessionModel.fromJson(
        row,
        staffName: profileNames[pid] ?? 'Staff Member',
      );
    }).toList();

    return StaffBundle(
      staff: staff,
      shifts: shiftRows.map(ShiftModel.fromJson).toList(),
      clockEntries: clockRows.map(TimeClockEntryModel.fromJson).toList(),
      leaves: leaves,
      devices: devices,
      leavesOk: leavesOk,
      devicesOk: devicesOk,
      offlineCacheUsed: offlineUsed,
    );
  }

  Future<bool> upsertStaff({
    String? existingId,
    required String restaurantId,
    required String firstName,
    required String lastName,
    String? position,
    String? email,
    String? phone,
    double? salary,
    String? salaryType,
    String? shiftLabel,
    String? emergencyName,
    String? emergencyPhone,
    String? availabilityNotes,
    String status = 'active',
  }) async {
    final isEdit = existingId != null && existingId.isNotEmpty;
    String? normOpt(String? v) {
      final t = v?.trim() ?? '';
      return t.isEmpty ? null : t;
    }

    final payload = <String, dynamic>{
      'restaurant_id': restaurantId,
      'first_name': firstName.trim(),
      'last_name': lastName.trim(),
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    if (isEdit) {
      // Explicitly send null when optional fields are cleared during edit.
      payload['position'] = normOpt(position);
      payload['email'] = normOpt(email);
      payload['phone'] = normOpt(phone);
      payload['salary'] = salary;
      payload['salary_type'] = normOpt(salaryType) ?? 'monthly';
      payload['Shift'] = normOpt(shiftLabel);
      payload['emergency_contact_name'] = normOpt(emergencyName);
      payload['emergency_contact_phone'] = normOpt(emergencyPhone);
      payload['availability_notes'] = normOpt(availabilityNotes);

      await SupabaseConfig.client
          .from('staff')
          .update(payload)
          .eq('id', existingId)
          .eq('restaurant_id', restaurantId);
      return false;
    } else {
      if (normOpt(position) != null) payload['position'] = normOpt(position);
      if (normOpt(email) != null) payload['email'] = normOpt(email);
      if (normOpt(phone) != null) payload['phone'] = normOpt(phone);
      if (salary != null) payload['salary'] = salary;
      if (normOpt(salaryType) != null) {
        payload['salary_type'] = normOpt(salaryType);
      }
      if (normOpt(shiftLabel) != null) payload['Shift'] = normOpt(shiftLabel);
      if (normOpt(emergencyName) != null) {
        payload['emergency_contact_name'] = normOpt(emergencyName);
      }
      if (normOpt(emergencyPhone) != null) {
        payload['emergency_contact_phone'] = normOpt(emergencyPhone);
      }
      if (normOpt(availabilityNotes) != null) {
        payload['availability_notes'] = normOpt(availabilityNotes);
      }
      final newId = _uuid.v4();
      payload['id'] = newId;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('staff').insert(payload);
          return false;
        } catch (e) {
          if (!SupabaseConfig.isTransientNetworkError(e)) rethrow;
          ConnectivityService().reportNetworkFailure();
        }
      }
      await OfflineSyncManager().enqueueWrite(
        type: 'staff_member',
        operation: 'upsert',
        payload: payload,
      );
      await OfflineSyncManager().upsertLocalMirror('staff', restaurantId, payload);
      return true;
    }
  }

  Future<void> updateStaffStatus({
    required String staffId,
    required String restaurantId,
    required String status,
  }) async {
    await SupabaseConfig.client
        .from('staff')
        .update({
          'status': status,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', staffId)
        .eq('restaurant_id', restaurantId);
  }

  Future<void> deleteStaff({
    required String staffId,
    required String restaurantId,
  }) async {
    await SupabaseConfig.client
        .from('staff')
        .delete()
        .eq('id', staffId)
        .eq('restaurant_id', restaurantId);
  }

  Future<bool> createShift({
    required String restaurantId,
    required String name,
    required String startTime,
    required String endTime,
    int graceMinutes = 15,
    String colorHex = '#4F46E5',
  }) async {
    final payload = <String, dynamic>{
      'id': _uuid.v4(),
      'restaurant_id': restaurantId,
      'name': name.trim(),
      'start_time': startTime.trim(),
      'end_time': endTime.trim(),
      'grace_period_minutes': graceMinutes,
      'color': colorHex,
      'is_active': true,
    };
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client.from('shifts').insert(payload);
        return false;
      } catch (e) {
        if (!SupabaseConfig.isTransientNetworkError(e)) rethrow;
        ConnectivityService().reportNetworkFailure();
      }
    }
    await OfflineSyncManager().enqueueWrite(
      type: 'staff_shift',
      operation: 'upsert',
      payload: payload,
    );
    await OfflineSyncManager().upsertLocalMirror('shifts', restaurantId, payload);
    return true;
  }

  Future<void> deleteShift({
    required String shiftId,
    required String restaurantId,
  }) async {
    await SupabaseConfig.client
        .from('shifts')
        .delete()
        .eq('id', shiftId)
        .eq('restaurant_id', restaurantId);
  }

  /// Clocks in online (idempotent open-shift check) or queues offline via `OfflineSyncManager`.
  Future<({String id, bool queued})> clockIn({
    required String restaurantId,
    required String staffId,
    StaffMemberModel? staffMember,
    String? notes,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final entryId = _uuid.v4();
    final noteTrimmed = notes?.trim() ?? '';

    if (ConnectivityService().isOnline.value) {
      try {
        final existing = await SupabaseConfig.client
            .from('staff_time_clock')
            .select('id')
            .eq('restaurant_id', restaurantId)
            .eq('staff_id', staffId)
            .isFilter('clock_out', null)
            .order('clock_in', ascending: false)
            .limit(1);
        final openRows = List<Map<String, dynamic>>.from(existing);
        if (openRows.isNotEmpty) {
          return (id: openRows.first['id'].toString(), queued: false);
        }
        final res = await SupabaseConfig.client
            .from('staff_time_clock')
            .insert({
              'id': entryId,
              'restaurant_id': restaurantId,
              'staff_id': staffId,
              'clock_in': nowIso,
              'clock_in_status': 'no_shift',
              if (noteTrimmed.isNotEmpty) 'notes': noteTrimmed,
            })
            .select('id')
            .single();
        return (id: res['id'].toString(), queued: false);
      } catch (e) {
        if (!SupabaseConfig.isTransientNetworkError(e)) rethrow;
        ConnectivityService().reportNetworkFailure();
      }
    }

    final payload = <String, dynamic>{
      'id': entryId,
      'restaurant_id': restaurantId,
      'staff_id': staffId,
      'clock_in': nowIso,
      'clock_in_status': 'no_shift',
      if (noteTrimmed.isNotEmpty) 'notes': noteTrimmed,
      '_action': 'in',
    };
    await OfflineSyncManager().enqueueWrite(
      type: 'staff_clock_entry',
      operation: 'upsert',
      payload: payload,
    );
    await OfflineSyncManager()
        .upsertLocalMirror('staff_time_clock', restaurantId, payload);
    if (staffMember != null) {
      await OfflineSyncManager().upsertLocalMirror(
        'staff',
        restaurantId,
        staffMember.copyWith(status: 'working').toJson(),
      );
    }
    return (id: entryId, queued: true);
  }

  /// Clocks out online (conditional on `clock_out IS NULL`) or queues offline via `OfflineSyncManager`.
  Future<({bool queued})> clockOut({
    required String restaurantId,
    required String staffId,
    required String clockRowId,
    StaffMemberModel? staffMember,
    String? notes,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final noteTrimmed = notes?.trim() ?? '';

    if (ConnectivityService().isOnline.value) {
      try {
        final existing = await SupabaseConfig.client
            .from('staff_time_clock')
            .select('id, notes, clock_out')
            .eq('id', clockRowId)
            .maybeSingle();
        if (existing == null) {
          // Check whether this row is a pending local offline clock-in not yet replayed.
          final mirrors = await OfflineSyncManager()
              .mergeWithMirrors('staff_time_clock', restaurantId, const []);
          final hasPendingLocal = mirrors.any(
            (r) =>
                r['id']?.toString() == clockRowId &&
                (r['clock_out'] == null || r['clock_out'].toString().isEmpty),
          );
          if (!hasPendingLocal) {
            throw StateError('Shift is already closed or unavailable');
          }
          // Fall through to queue checkout behind the pending local clock-in.
        } else {
          if (existing['clock_out'] != null) {
            throw StateError('Shift is already closed or unavailable');
          }
          final prevNote = existing['notes']?.toString().trim() ?? '';
          final mergedNote = noteTrimmed.isEmpty
              ? prevNote
              : (prevNote.isEmpty ? noteTrimmed : '$prevNote | $noteTrimmed');
          final updated = await SupabaseConfig.client
              .from('staff_time_clock')
              .update({
                'clock_out': nowIso,
                'updated_at': nowIso,
                if (mergedNote.isNotEmpty) 'notes': mergedNote,
              })
              .eq('id', clockRowId)
              .isFilter('clock_out', null)
              .select('id')
              .maybeSingle();
          if (updated == null) {
            throw StateError('Shift is already closed or unavailable');
          }
          return (queued: false);
        }
      } catch (e) {
        if (!SupabaseConfig.isTransientNetworkError(e)) rethrow;
        ConnectivityService().reportNetworkFailure();
      }
    }

    final payload = <String, dynamic>{
      'id': clockRowId,
      'restaurant_id': restaurantId,
      'staff_id': staffId,
      'clock_out': nowIso,
      'updated_at': nowIso,
      if (noteTrimmed.isNotEmpty) 'notes': noteTrimmed,
      '_action': 'out',
    };
    await OfflineSyncManager().enqueueWrite(
      type: 'staff_clock_entry',
      operation: 'update',
      payload: payload,
    );
    await OfflineSyncManager()
        .upsertLocalMirror('staff_time_clock', restaurantId, payload);
    if (staffMember != null) {
      await OfflineSyncManager().upsertLocalMirror(
        'staff',
        restaurantId,
        staffMember.copyWith(status: 'active').toJson(),
      );
    }
    return (queued: true);
  }

  Future<void> createLeaveRequest({
    required String restaurantId,
    required String staffId,
    required String leaveType,
    required DateTime startDate,
    required DateTime endDate,
    String? reason,
  }) async {
    final fmt = DateFormat('yyyy-MM-dd');
    await SupabaseConfig.client.from('staff_leave_requests').insert({
      'restaurant_id': restaurantId,
      'staff_id': staffId,
      'leave_type': leaveType,
      'start_date': fmt.format(startDate),
      'end_date': fmt.format(endDate),
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      'status': 'pending',
    });
  }

  /// Matches Web `StaffLeaveManager.tsx`: status is `"approved"` | `"denied"`.
  Future<void> decideLeave({
    required String leaveId,
    required bool approve,
    String? managerUserId,
  }) async {
    final updated = await SupabaseConfig.client
        .from('staff_leave_requests')
        .update({
          'status': approve ? 'approved' : 'denied',
          if (managerUserId != null && managerUserId.isNotEmpty)
            'approved_by': managerUserId,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', leaveId)
        .eq('status', 'pending')
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError('Leave request is no longer pending or access denied');
    }
  }

  Future<Map<String, dynamic>> verifyPinSession({
    required String restaurantId,
    required String pin,
    required String role,
    required String deviceLabel,
  }) async {
    final res = await SupabaseConfig.client.rpc(
      'verify_staff_pin_session',
      params: {
        'p_restaurant_id': restaurantId,
        'p_pin': pin.trim(),
        'p_role': role,
        'p_device_label': deviceLabel.trim().isEmpty
            ? 'Mobile • Flutter'
            : deviceLabel.trim(),
      },
    );
    if (res is Map) {
      return Map<String, dynamic>.from(res);
    }
    return const {'valid': false, 'error': 'Unexpected server response'};
  }

  Future<bool> isPinSessionActive(String sessionId) async {
    if (sessionId.isEmpty || !ConnectivityService().isOnline.value) return true;
    try {
      final row = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('staff_device_sessions')
            .select('id, revoked_at')
            .eq('id', sessionId)
            .maybeSingle(),
      );
      if (row == null) return false;
      return row['revoked_at'] == null;
    } catch (e) {
      // Fail closed on non-transient/auth/RLS errors; preserve only on transient network drops.
      return SupabaseConfig.isTransientNetworkError(e);
    }
  }

  Future<void> revokeDeviceSession(String sessionId) async {
    await SupabaseConfig.client
        .from('staff_device_sessions')
        .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', sessionId)
        .isFilter('revoked_at', null);
  }

  Future<void> revokeAllDeviceSessions(String restaurantId) async {
    await SupabaseConfig.client
        .from('staff_device_sessions')
        .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('restaurant_id', restaurantId)
        .isFilter('revoked_at', null);
  }
}
