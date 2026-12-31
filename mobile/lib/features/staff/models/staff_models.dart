class StaffMemberModel {
  final String id;
  final String restaurantId;
  final String firstName;
  final String lastName;
  final String? email;
  final String? phone;
  final String? position;
  final String? employmentType;
  final String status;
  final double? salary;
  final String? salaryType;
  final String? shiftLabel;
  final String? photoUrl;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? startDate;
  final String? availabilityNotes;
  final List<Map<String, dynamic>> documents;
  final List<String> roleIds;
  final DateTime? createdAt;

  const StaffMemberModel({
    required this.id,
    required this.restaurantId,
    required this.firstName,
    required this.lastName,
    this.email,
    this.phone,
    this.position,
    this.employmentType,
    this.status = 'active',
    this.salary,
    this.salaryType,
    this.shiftLabel,
    this.photoUrl,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.startDate,
    this.availabilityNotes,
    this.documents = const [],
    this.roleIds = const [],
    this.createdAt,
  });

  String get fullName => '$firstName $lastName'.trim();

  String get initials {
    final f = firstName.isNotEmpty ? firstName[0].toUpperCase() : '';
    final l = lastName.isNotEmpty ? lastName[0].toUpperCase() : '';
    final combined = '$f$l';
    return combined.isEmpty ? 'S' : combined;
  }

  String get normalizedStatus => status.trim().toLowerCase();
  bool get isWorking => normalizedStatus == 'working';
  bool get isActiveOrWorking =>
      normalizedStatus.isEmpty ||
      normalizedStatus == 'active' ||
      normalizedStatus == 'working';
  bool get isOnLeave => normalizedStatus == 'on_leave';
  bool get isInactive => normalizedStatus == 'inactive';

  factory StaffMemberModel.fromJson(Map<String, dynamic> json) {
    final rawDocs = json['documents'];
    final docs = rawDocs is List
        ? rawDocs
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    final rawRoles = json['role_ids'];
    final roles = rawRoles is List
        ? rawRoles.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : const <String>[];

    return StaffMemberModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      firstName: json['first_name']?.toString() ?? '',
      lastName: json['last_name']?.toString() ?? '',
      email: json['email']?.toString(),
      phone: json['phone']?.toString(),
      position: json['position']?.toString(),
      employmentType: json['employment_type']?.toString(),
      status: (json['status']?.toString() ?? 'active').trim(),
      salary: (json['salary'] as num?)?.toDouble() ??
          double.tryParse(json['salary']?.toString() ?? ''),
      salaryType: json['salary_type']?.toString(),
      shiftLabel: json['Shift']?.toString(),
      photoUrl: json['photo_url']?.toString(),
      emergencyContactName: json['emergency_contact_name']?.toString(),
      emergencyContactPhone: json['emergency_contact_phone']?.toString(),
      startDate: json['start_date']?.toString(),
      availabilityNotes: json['availability_notes']?.toString(),
      documents: docs,
      roleIds: roles,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'restaurant_id': restaurantId,
        'first_name': firstName,
        'last_name': lastName,
        if (email != null) 'email': email,
        if (phone != null) 'phone': phone,
        if (position != null) 'position': position,
        if (employmentType != null) 'employment_type': employmentType,
        'status': status,
        if (salary != null) 'salary': salary,
        if (salaryType != null) 'salary_type': salaryType,
        if (shiftLabel != null) 'Shift': shiftLabel,
        if (photoUrl != null) 'photo_url': photoUrl,
        if (emergencyContactName != null)
          'emergency_contact_name': emergencyContactName,
        if (emergencyContactPhone != null)
          'emergency_contact_phone': emergencyContactPhone,
        if (startDate != null) 'start_date': startDate,
        if (availabilityNotes != null) 'availability_notes': availabilityNotes,
        if (documents.isNotEmpty) 'documents': documents,
        if (roleIds.isNotEmpty) 'role_ids': roleIds,
      };

  StaffMemberModel copyWith({String? status}) {
    return StaffMemberModel(
      id: id,
      restaurantId: restaurantId,
      firstName: firstName,
      lastName: lastName,
      email: email,
      phone: phone,
      position: position,
      employmentType: employmentType,
      status: status ?? this.status,
      salary: salary,
      salaryType: salaryType,
      shiftLabel: shiftLabel,
      photoUrl: photoUrl,
      emergencyContactName: emergencyContactName,
      emergencyContactPhone: emergencyContactPhone,
      startDate: startDate,
      availabilityNotes: availabilityNotes,
      documents: documents,
      roleIds: roleIds,
      createdAt: createdAt,
    );
  }
}

class ShiftModel {
  final String id;
  final String restaurantId;
  final String name;
  final String startTime;
  final String endTime;
  final int gracePeriodMinutes;
  final int autoClockOutMinutes;
  final String colorHex;
  final bool isActive;

  const ShiftModel({
    required this.id,
    required this.restaurantId,
    required this.name,
    required this.startTime,
    required this.endTime,
    this.gracePeriodMinutes = 15,
    this.autoClockOutMinutes = 480,
    this.colorHex = '#3B82F6',
    this.isActive = true,
  });

  factory ShiftModel.fromJson(Map<String, dynamic> json) {
    return ShiftModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Shift',
      startTime: json['start_time']?.toString() ?? '09:00',
      endTime: json['end_time']?.toString() ?? '18:00',
      gracePeriodMinutes:
          (json['grace_period_minutes'] as num?)?.toInt() ?? 15,
      autoClockOutMinutes:
          (json['auto_clock_out_minutes'] as num?)?.toInt() ?? 480,
      colorHex: json['color']?.toString() ?? '#3B82F6',
      isActive: json['is_active'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'restaurant_id': restaurantId,
        'name': name,
        'start_time': startTime,
        'end_time': endTime,
        'grace_period_minutes': gracePeriodMinutes,
        'auto_clock_out_minutes': autoClockOutMinutes,
        'color': colorHex,
        'is_active': isActive,
      };
}

class TimeClockEntryModel {
  final String id;
  final String staffId;
  final String restaurantId;
  final String? shiftId;
  final DateTime clockIn;
  final DateTime? clockOut;
  final String? clockInStatus;
  final int? minutesVariance;
  final String? notes;

  const TimeClockEntryModel({
    required this.id,
    required this.staffId,
    required this.restaurantId,
    this.shiftId,
    required this.clockIn,
    this.clockOut,
    this.clockInStatus,
    this.minutesVariance,
    this.notes,
  });

  bool get isActiveSession => clockOut == null;

  factory TimeClockEntryModel.fromJson(Map<String, dynamic> json) {
    return TimeClockEntryModel(
      id: json['id']?.toString() ?? '',
      staffId: json['staff_id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      shiftId: json['shift_id']?.toString(),
      clockIn: json['clock_in'] != null
          ? DateTime.tryParse(json['clock_in'].toString()) ?? DateTime.now()
          : DateTime.now(),
      clockOut: json['clock_out'] != null
          ? DateTime.tryParse(json['clock_out'].toString())
          : null,
      clockInStatus: json['clock_in_status']?.toString(),
      minutesVariance: (json['minutes_variance'] as num?)?.toInt(),
      notes: json['notes']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'staff_id': staffId,
        'restaurant_id': restaurantId,
        if (shiftId != null) 'shift_id': shiftId,
        'clock_in': clockIn.toUtc().toIso8601String(),
        if (clockOut != null) 'clock_out': clockOut!.toUtc().toIso8601String(),
        if (clockInStatus != null) 'clock_in_status': clockInStatus,
        if (minutesVariance != null) 'minutes_variance': minutesVariance,
        if (notes != null) 'notes': notes,
      };
}

class StaffLeaveRequestModel {
  final String id;
  final String restaurantId;
  final String staffId;
  final String leaveType;
  final String startDate;
  final String endDate;
  final String? reason;
  final String status; // pending | approved | denied
  final String? approvedBy;
  final String? staffName;
  final String? staffRole;

  const StaffLeaveRequestModel({
    required this.id,
    required this.restaurantId,
    required this.staffId,
    required this.leaveType,
    required this.startDate,
    required this.endDate,
    this.reason,
    this.status = 'pending',
    this.approvedBy,
    this.staffName,
    this.staffRole,
  });

  bool get isPending => status.toLowerCase() == 'pending';
  bool get isApproved => status.toLowerCase() == 'approved';
  bool get isDenied => status.toLowerCase() == 'denied';

  factory StaffLeaveRequestModel.fromJson(
    Map<String, dynamic> json, {
    String? staffName,
    String? staffRole,
  }) {
    return StaffLeaveRequestModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      staffId: json['staff_id']?.toString() ?? '',
      leaveType: json['leave_type']?.toString() ?? 'casual',
      startDate: json['start_date']?.toString() ?? '',
      endDate: json['end_date']?.toString() ?? '',
      reason: json['reason']?.toString(),
      status: (json['status']?.toString() ?? 'pending').toLowerCase(),
      approvedBy: json['approved_by']?.toString(),
      staffName: staffName ?? json['staff_name']?.toString(),
      staffRole: staffRole ?? json['staff_role']?.toString(),
    );
  }
}

class StaffDeviceSessionModel {
  final String id;
  final String restaurantId;
  final String profileId;
  final String role;
  final String deviceLabel;
  final String staffName;
  final DateTime? signedInAt;
  final DateTime? lastSeenAt;
  final DateTime? revokedAt;

  const StaffDeviceSessionModel({
    required this.id,
    required this.restaurantId,
    required this.profileId,
    required this.role,
    required this.deviceLabel,
    required this.staffName,
    this.signedInAt,
    this.lastSeenAt,
    this.revokedAt,
  });

  bool get isActive => revokedAt == null;

  factory StaffDeviceSessionModel.fromJson(
    Map<String, dynamic> json, {
    String? staffName,
  }) {
    return StaffDeviceSessionModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      profileId: json['profile_id']?.toString() ?? '',
      role: (json['role']?.toString() ?? 'staff').trim(),
      deviceLabel: (json['device_label']?.toString() ?? 'Device').trim(),
      staffName: (staffName ?? json['staff_name']?.toString() ?? 'Staff Member')
          .trim(),
      signedInAt: json['signed_in_at'] != null
          ? DateTime.tryParse(json['signed_in_at'].toString())?.toLocal()
          : null,
      lastSeenAt: json['last_seen_at'] != null
          ? DateTime.tryParse(json['last_seen_at'].toString())?.toLocal()
          : null,
      revokedAt: json['revoked_at'] != null
          ? DateTime.tryParse(json['revoked_at'].toString())?.toLocal()
          : null,
    );
  }
}
