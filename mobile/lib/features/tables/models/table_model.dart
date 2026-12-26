import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

enum TableStatus {
  available,
  occupied,
  seated,
  served,
  billed,
  reserved,
  dirty;

  static TableStatus fromString(String? value) {
    switch (value?.toLowerCase().trim()) {
      case 'seated':
        return TableStatus.seated;
      case 'served':
        return TableStatus.served;
      case 'occupied':
        return TableStatus.occupied;
      case 'billed':
      case 'billing':
        return TableStatus.billed;
      case 'reserved':
      case 'booking':
        return TableStatus.reserved;
      case 'dirty':
      case 'cleaning':
        return TableStatus.dirty;
      case 'available':
      default:
        return TableStatus.available;
    }
  }

  String get value {
    switch (this) {
      case TableStatus.available:
        return 'available';
      case TableStatus.occupied:
        return 'occupied';
      case TableStatus.seated:
        return 'seated';
      case TableStatus.served:
        return 'served';
      case TableStatus.billed:
        return 'billed';
      case TableStatus.reserved:
        return 'reserved';
      case TableStatus.dirty:
        return 'dirty';
    }
  }

  String get label {
    switch (this) {
      case TableStatus.available:
        return 'Available';
      case TableStatus.occupied:
        return 'Occupied';
      case TableStatus.seated:
        return 'Seated';
      case TableStatus.served:
        return 'Served';
      case TableStatus.billed:
        return 'Billed';
      case TableStatus.reserved:
        return 'Reserved';
      case TableStatus.dirty:
        return 'Dirty';
    }
  }

  Color get color {
    switch (this) {
      case TableStatus.available:
        return const Color(0xFF16A34A); // Emerald green
      case TableStatus.occupied:
        return const Color(0xFFEF4444); // Red
      case TableStatus.seated:
        return const Color(0xFF2563EB); // Blue
      case TableStatus.served:
        return const Color(0xFFF97316); // Orange
      case TableStatus.billed:
        return const Color(0xFF9333EA); // Purple
      case TableStatus.reserved:
        return const Color(0xFFEAB308); // Amber/Yellow
      case TableStatus.dirty:
        return const Color(0xFF64748B); // Slate
    }
  }

  bool get isOccupiedState =>
      this == TableStatus.occupied ||
      this == TableStatus.seated ||
      this == TableStatus.served ||
      this == TableStatus.billed;
}

class TableActiveOrderItem {
  final String id;
  final String name;
  final int quantity;
  final double price;
  final String status;

  const TableActiveOrderItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.price,
    this.status = 'preparing',
  });

  double get lineTotal => price * quantity;
}

class TableActiveOrder {
  final String orderId;
  final String? kitchenOrderId;
  final String? orderNumber;
  final String customerName;
  final String? customerPhone;
  final int guestCount;
  final DateTime seatedAt;
  final List<TableActiveOrderItem> items;
  final double subtotal;
  final double taxAmount;
  final double discountAmount;
  final double total;
  final String status;
  final bool isBillPrinted;
  final String currentCourse;

  const TableActiveOrder({
    required this.orderId,
    this.kitchenOrderId,
    this.orderNumber,
    required this.customerName,
    this.customerPhone,
    required this.guestCount,
    required this.seatedAt,
    required this.items,
    required this.subtotal,
    required this.taxAmount,
    required this.discountAmount,
    required this.total,
    required this.status,
    this.isBillPrinted = false,
    this.currentCourse = 'main',
  });
}

class SplitCheckItemModel {
  final String itemId;
  final String name;
  final int quantity;
  final double unitPrice;
  final double totalPrice;

  const SplitCheckItemModel({
    required this.itemId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
  });
}

class SplitCheckModel {
  final String id;
  final int checkNumber;
  final String guestName;
  final List<SplitCheckItemModel> items;
  final double subtotal;
  final double taxAmount;
  final double discountAmount;
  final double totalAmount;
  final String paymentMethod; // 'cash' | 'upi' | 'card'
  final bool isPaid;
  final DateTime? paidAt;

  const SplitCheckModel({
    required this.id,
    required this.checkNumber,
    required this.guestName,
    required this.items,
    required this.subtotal,
    required this.taxAmount,
    required this.discountAmount,
    required this.totalAmount,
    required this.paymentMethod,
    this.isPaid = false,
    this.paidAt,
  });

  SplitCheckModel copyWith({
    List<SplitCheckItemModel>? items,
    double? subtotal,
    double? taxAmount,
    double? discountAmount,
    double? totalAmount,
    String? paymentMethod,
    bool? isPaid,
    DateTime? paidAt,
  }) {
    return SplitCheckModel(
      id: id,
      checkNumber: checkNumber,
      guestName: guestName,
      items: items ?? this.items,
      subtotal: subtotal ?? this.subtotal,
      taxAmount: taxAmount ?? this.taxAmount,
      discountAmount: discountAmount ?? this.discountAmount,
      totalAmount: totalAmount ?? this.totalAmount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      isPaid: isPaid ?? this.isPaid,
      paidAt: paidAt ?? this.paidAt,
    );
  }
}

class RestaurantTable {
  final String id;
  final String restaurantId;
  final String name;
  final int capacity;
  final String status;
  final String? currentOrderId;
  final String? customerName;
  final String? customerPhone;
  final int? guestCount;
  final String? section;
  final double? activeTotal;
  final DateTime? occupiedSince;
  final DateTime? updatedAt;
  final TableActiveOrder? activeOrder;

  const RestaurantTable({
    required this.id,
    required this.restaurantId,
    required this.name,
    required this.capacity,
    required this.status,
    this.currentOrderId,
    this.customerName,
    this.customerPhone,
    this.guestCount,
    this.section,
    this.activeTotal,
    this.occupiedSince,
    this.updatedAt,
    this.activeOrder,
  });

  TableStatus get parsedStatus => TableStatus.fromString(status);

  bool get isAvailable => parsedStatus == TableStatus.available;
  bool get isOccupied => parsedStatus.isOccupiedState;
  bool get isBilled => parsedStatus == TableStatus.billed;
  bool get isReserved => parsedStatus == TableStatus.reserved;
  bool get isDirty => parsedStatus == TableStatus.dirty;

  Color get statusColor => parsedStatus.color;
  String get statusLabel => parsedStatus.label;

  int get occupiedMinutes {
    final since = activeOrder?.seatedAt ?? occupiedSince;
    if (since == null) return 0;
    final mins = DateTime.now().difference(since).inMinutes;
    return mins < 0 ? 0 : mins;
  }

  factory RestaurantTable.fromJson(Map<String, dynamic> json) {
    final statusStr = json['status']?.toString().toLowerCase() ?? 'available';
    return RestaurantTable(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ??
          json['restaurantId']?.toString() ??
          '',
      name: json['name']?.toString() ?? 'Table',
      capacity: (json['capacity'] is num)
          ? (json['capacity'] as num).toInt()
          : int.tryParse(json['capacity']?.toString() ?? '4') ?? 4,
      status: statusStr,
      currentOrderId: json['current_order_id']?.toString() ??
          json['currentOrderId']?.toString(),
      customerName:
          json['customer_name']?.toString() ?? json['customerName']?.toString(),
      customerPhone: json['customer_phone']?.toString() ??
          json['customerPhone']?.toString(),
      guestCount: json['guest_count'] != null
          ? (json['guest_count'] as num).toInt()
          : null,
      section: json['section']?.toString() ?? 'Main Dining',
      activeTotal: json['active_total'] != null
          ? (json['active_total'] as num).toDouble()
          : (json['total'] != null ? (json['total'] as num).toDouble() : null),
      occupiedSince: json['occupied_since'] != null
          ? DateTime.tryParse(json['occupied_since'].toString())
          : (statusStr != 'available' && json['updated_at'] != null
              ? DateTime.tryParse(json['updated_at'].toString())
              : null),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'restaurant_id': restaurantId,
      'name': name,
      'capacity': capacity,
      'status': status,
      'current_order_id': currentOrderId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'guest_count': guestCount,
      'section': section,
      'active_total': activeTotal,
      'occupied_since': occupiedSince?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  /// Payload filtered strictly to valid Supabase `restaurant_tables` columns.
  Map<String, dynamic> toRemoteJson() {
    return {
      if (id.isNotEmpty) 'id': id,
      'restaurant_id': restaurantId,
      'name': name.trim().replaceAll(RegExp(r'\s+'), ' '),
      'capacity': capacity,
      'status': status,
      'updated_at': (updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
    };
  }

  RestaurantTable copyWith({
    String? id,
    String? restaurantId,
    String? name,
    int? capacity,
    String? status,
    String? currentOrderId,
    String? customerName,
    String? customerPhone,
    int? guestCount,
    String? section,
    double? activeTotal,
    DateTime? occupiedSince,
    DateTime? updatedAt,
    TableActiveOrder? activeOrder,
    bool clearGuestContext = false,
    bool clearActiveOrder = false,
  }) {
    return RestaurantTable(
      id: id ?? this.id,
      restaurantId: restaurantId ?? this.restaurantId,
      name: name ?? this.name,
      capacity: capacity ?? this.capacity,
      status: status ?? this.status,
      currentOrderId:
          clearGuestContext ? null : (currentOrderId ?? this.currentOrderId),
      customerName:
          clearGuestContext ? null : (customerName ?? this.customerName),
      customerPhone:
          clearGuestContext ? null : (customerPhone ?? this.customerPhone),
      guestCount: clearGuestContext ? null : (guestCount ?? this.guestCount),
      section: section ?? this.section,
      activeTotal: clearGuestContext ? null : (activeTotal ?? this.activeTotal),
      occupiedSince:
          clearGuestContext ? null : (occupiedSince ?? this.occupiedSince),
      updatedAt: updatedAt ?? this.updatedAt,
      activeOrder:
          clearActiveOrder ? null : (activeOrder ?? this.activeOrder),
    );
  }
}

class FloorStats {
  final int totalTables;
  final int availableTables;
  final int occupiedTables;
  final int billedTables;
  final int totalCapacity;
  final int currentGuests;
  final int occupancyRate;

  const FloorStats({
    required this.totalTables,
    required this.availableTables,
    required this.occupiedTables,
    required this.billedTables,
    required this.totalCapacity,
    required this.currentGuests,
    required this.occupancyRate,
  });
}

class TableReservationModel {
  final String id;
  final String restaurantId;
  final String tableId;
  final String tableName;
  final int tableCapacity;
  final String customerName;
  final String? customerPhone;
  final String? customerEmail;
  final int partySize;
  final String reservationDate; // yyyy-MM-dd
  final String reservationTime; // HH:mm or HH:mm:ss
  final int durationMinutes;
  final String status; // pending, confirmed, seated, completed, cancelled, no_show
  final String? specialRequests;
  final String? notes;

  const TableReservationModel({
    required this.id,
    required this.restaurantId,
    required this.tableId,
    required this.tableName,
    required this.tableCapacity,
    required this.customerName,
    this.customerPhone,
    this.customerEmail,
    required this.partySize,
    required this.reservationDate,
    required this.reservationTime,
    this.durationMinutes = 120,
    required this.status,
    this.specialRequests,
    this.notes,
  });

  factory TableReservationModel.fromJson(Map<String, dynamic> json) {
    final tbl = json['restaurant_tables'];
    String tName = 'Table';
    int tCap = 4;
    if (tbl is Map) {
      tName = tbl['name']?.toString() ?? 'Table';
      tCap = (tbl['capacity'] is num) ? (tbl['capacity'] as num).toInt() : 4;
    } else if (json['table_name'] != null) {
      tName = json['table_name'].toString();
    }
    return TableReservationModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      tableId: json['table_id']?.toString() ?? '',
      tableName: tName,
      tableCapacity: tCap,
      customerName: json['customer_name']?.toString() ?? 'Guest',
      customerPhone: json['customer_phone']?.toString(),
      customerEmail: json['customer_email']?.toString(),
      partySize: (json['party_size'] is num)
          ? (json['party_size'] as num).toInt()
          : int.tryParse(json['party_size']?.toString() ?? '2') ?? 2,
      reservationDate: json['reservation_date']?.toString() ?? '',
      reservationTime: json['reservation_time']?.toString() ?? '',
      durationMinutes: (json['duration_minutes'] is num)
          ? (json['duration_minutes'] as num).toInt()
          : 120,
      status: json['status']?.toString().toLowerCase() ?? 'pending',
      specialRequests: json['special_requests']?.toString(),
      notes: json['notes']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'restaurant_id': restaurantId,
      'table_id': tableId,
      'restaurant_tables': {'name': tableName, 'capacity': tableCapacity},
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'customer_email': customerEmail,
      'party_size': partySize,
      'reservation_date': reservationDate,
      'reservation_time': reservationTime,
      'duration_minutes': durationMinutes,
      'status': status,
      'special_requests': specialRequests,
      'notes': notes,
    };
  }
}

class TableQrCodeModel {
  final String id;
  final String restaurantId;
  final String entityType;
  final String entityId;
  final String qrCodeData;
  final String? qrCodeUrl;
  final bool isActive;
  final int qrScanCount;
  final int nfcTapCount;

  const TableQrCodeModel({
    required this.id,
    required this.restaurantId,
    required this.entityType,
    required this.entityId,
    required this.qrCodeData,
    this.qrCodeUrl,
    this.isActive = true,
    this.qrScanCount = 0,
    this.nfcTapCount = 0,
  });

  factory TableQrCodeModel.fromJson(Map<String, dynamic> json) {
    return TableQrCodeModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      entityType: json['entity_type']?.toString() ?? 'table',
      entityId: json['entity_id']?.toString() ?? '',
      qrCodeData: json['qr_code_data']?.toString() ?? '',
      qrCodeUrl: json['qr_code_url']?.toString(),
      isActive: json['is_active'] != false,
      qrScanCount: (json['qr_scan_count'] is num)
          ? (json['qr_scan_count'] as num).toInt()
          : int.tryParse(json['qr_scan_count']?.toString() ?? '0') ?? 0,
      nfcTapCount: (json['nfc_tap_count'] is num)
          ? (json['nfc_tap_count'] as num).toInt()
          : int.tryParse(json['nfc_tap_count']?.toString() ?? '0') ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'restaurant_id': restaurantId,
      'entity_type': entityType,
      'entity_id': entityId,
      'qr_code_data': qrCodeData,
      'qr_code_url': qrCodeUrl,
      'is_active': isActive,
      'qr_scan_count': qrScanCount,
      'nfc_tap_count': nfcTapCount,
    };
  }
}

Color reservationStatusBg(String status) {
  switch (status.toLowerCase()) {
    case 'pending':
      return const Color(0xFFFEF9C3);
    case 'confirmed':
      return const Color(0xFFDBEAFE);
    case 'seated':
      return const Color(0xFFDCFCE7);
    case 'completed':
      return const Color(0xFFF1F5F9);
    case 'cancelled':
      return const Color(0xFFFEE2E2);
    case 'no_show':
      return const Color(0xFFFFEDD5);
    default:
      return const Color(0xFFF1F5F9);
  }
}

Color reservationStatusFg(String status) {
  switch (status.toLowerCase()) {
    case 'pending':
      return const Color(0xFF854D0E);
    case 'confirmed':
      return const Color(0xFF1E40AF);
    case 'seated':
      return const Color(0xFF166534);
    case 'completed':
      return const Color(0xFF334155);
    case 'cancelled':
      return const Color(0xFF991B1B);
    case 'no_show':
      return const Color(0xFF9A3412);
    default:
      return AppColors.secondary;
  }
}
