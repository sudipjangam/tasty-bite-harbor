class CustomerModel {
  final String id;
  final String restaurantId;
  final String name;
  final String? phone;
  final String? email;
  final String? address;
  final String? landmark;
  final String? pincode;
  final List<String> tags;
  final bool loyaltyEnrolled;
  final int loyaltyPoints;
  final double averageOrderValue;
  final double totalSpent;
  final int visitCount;
  final DateTime? lastVisitDate;
  final DateTime? createdAt;

  const CustomerModel({
    required this.id,
    required this.restaurantId,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.landmark,
    this.pincode,
    this.tags = const [],
    this.loyaltyEnrolled = false,
    this.loyaltyPoints = 0,
    this.averageOrderValue = 0.0,
    this.totalSpent = 0.0,
    this.visitCount = 0,
    this.lastVisitDate,
    this.createdAt,
  });

  factory CustomerModel.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : const <String>[];

    return CustomerModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Guest',
      phone: json['phone']?.toString(),
      email: json['email']?.toString(),
      address: json['address']?.toString(),
      landmark: json['landmark']?.toString(),
      pincode: json['pincode']?.toString(),
      tags: tags,
      loyaltyEnrolled: json['loyalty_enrolled'] as bool? ?? false,
      loyaltyPoints: (json['loyalty_points'] as num?)?.toInt() ?? 0,
      averageOrderValue: (json['average_order_value'] as num?)?.toDouble() ?? 0.0,
      totalSpent: (json['total_spent'] as num?)?.toDouble() ?? 0.0,
      visitCount: (json['visit_count'] as num?)?.toInt() ?? 0,
      lastVisitDate: json['last_visit_date'] != null
          ? DateTime.tryParse(json['last_visit_date'].toString())
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'restaurant_id': restaurantId,
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'landmark': landmark,
        'pincode': pincode,
        'tags': tags,
        'loyalty_enrolled': loyaltyEnrolled,
        'loyalty_points': loyaltyPoints,
        'average_order_value': averageOrderValue,
        'total_spent': totalSpent,
        'visit_count': visitCount,
        if (lastVisitDate != null)
          'last_visit_date': lastVisitDate!.toIso8601String(),
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      };

  CustomerModel copyWith({
    String? name,
    String? phone,
    String? email,
    String? address,
    List<String>? tags,
    bool? loyaltyEnrolled,
    int? loyaltyPoints,
  }) {
    return CustomerModel(
      id: id,
      restaurantId: restaurantId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      address: address ?? this.address,
      landmark: landmark,
      pincode: pincode,
      tags: tags ?? this.tags,
      loyaltyEnrolled: loyaltyEnrolled ?? this.loyaltyEnrolled,
      loyaltyPoints: loyaltyPoints ?? this.loyaltyPoints,
      averageOrderValue: averageOrderValue,
      totalSpent: totalSpent,
      visitCount: visitCount,
      lastVisitDate: lastVisitDate,
      createdAt: createdAt,
    );
  }
}

class LoyaltyTransactionModel {
  final String id;
  final String customerId;
  final String restaurantId;
  final int points;
  final String transactionType;
  final String source;
  final String? notes;
  final DateTime createdAt;

  const LoyaltyTransactionModel({
    required this.id,
    required this.customerId,
    required this.restaurantId,
    required this.points,
    required this.transactionType,
    required this.source,
    this.notes,
    required this.createdAt,
  });

  factory LoyaltyTransactionModel.fromJson(Map<String, dynamic> json) {
    return LoyaltyTransactionModel(
      id: json['id']?.toString() ?? '',
      customerId: json['customer_id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      points: (json['points'] as num?)?.toInt() ?? 0,
      transactionType: json['transaction_type']?.toString() ?? 'adjusted',
      source: json['source']?.toString() ?? 'manual',
      notes: json['notes']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'customer_id': customerId,
        'restaurant_id': restaurantId,
        'points': points,
        'transaction_type': transactionType,
        'source': source,
        if (notes != null) 'notes': notes,
        'created_at': createdAt.toIso8601String(),
      };
}
