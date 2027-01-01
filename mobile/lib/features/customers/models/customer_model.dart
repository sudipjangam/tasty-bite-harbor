import 'package:flutter/material.dart';

class CustomerSwatch {
  final String name;
  final String key;
  final Color color;
  final Color endColor;

  const CustomerSwatch({
    required this.name,
    required this.key,
    required this.color,
    required this.endColor,
  });

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color, endColor],
      );
}

class CustomerPalette {
  static const orange = Color(0xFFF97316);
  static const orangeDeep = Color(0xFFEA580C);
  static const navyDark = Color(0xFF0F2547);
  static const navy = Color(0xFF1E3A8A);
  static const blue = Color(0xFF1D4ED8);
  static const emerald = Color(0xFF059669);
  static const emeraldDeep = Color(0xFF047857);
  static const amber = Color(0xFFD97706);
  static const amberDeep = Color(0xFFB45309);
  static const rose = Color(0xFFDC2626);
  static const violet = Color(0xFF7C3AED);
  static const slate = Color(0xFF475569);

  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navyDark, navy, blue],
  );

  static const orangeGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [orange, orangeDeep],
  );

  static const emeraldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [emerald, emeraldDeep],
  );

  static const amberGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [amber, amberDeep],
  );

  static const List<CustomerSwatch> tierSwatches = [
    CustomerSwatch(name: 'Bronze', key: 'bg-amber-700', color: Color(0xFFB45309), endColor: Color(0xFF78350F)),
    CustomerSwatch(name: 'Silver', key: 'bg-slate-500', color: Color(0xFF475569), endColor: Color(0xFF1E293B)),
    CustomerSwatch(name: 'Gold', key: 'bg-amber-500', color: Color(0xFFD97706), endColor: Color(0xFFEA580C)),
    CustomerSwatch(name: 'Platinum', key: 'bg-blue-900', color: Color(0xFF0F2547), endColor: Color(0xFF1D4ED8)),
    CustomerSwatch(name: 'Diamond', key: 'bg-violet-600', color: Color(0xFF7C3AED), endColor: Color(0xFF4C1D95)),
    CustomerSwatch(name: 'Emerald', key: 'bg-emerald-600', color: Color(0xFF059669), endColor: Color(0xFF065F46)),
    CustomerSwatch(name: 'Ruby', key: 'bg-rose-600', color: Color(0xFFDC2626), endColor: Color(0xFF991B1B)),
    CustomerSwatch(name: 'Orange', key: 'bg-orange-600', color: Color(0xFFF97316), endColor: Color(0xFFC2410C)),
  ];

  static CustomerSwatch resolveSwatch(String? raw) {
    if (raw == null || raw.isEmpty) return tierSwatches[0];
    final lower = raw.toLowerCase();
    for (final s in tierSwatches) {
      if (s.key.toLowerCase() == lower || s.name.toLowerCase() == lower) {
        return s;
      }
    }
    if (lower.contains('purple') || lower.contains('violet') || lower.contains('diamond')) return tierSwatches[4];
    if (lower.contains('slate') || lower.contains('gray') || lower.contains('silver')) return tierSwatches[1];
    if (lower.contains('emerald') || lower.contains('green')) return tierSwatches[5];
    if (lower.contains('blue') || lower.contains('platinum') || lower.contains('sapphire')) return tierSwatches[3];
    if (lower.contains('red') || lower.contains('rose') || lower.contains('ruby')) return tierSwatches[6];
    if (lower.contains('orange')) return tierSwatches[7];
    if (lower.contains('amber-5') || lower.contains('yellow') || lower.contains('gold')) return tierSwatches[2];
    return tierSwatches[0];
  }

  static Color tierBadgeColor(String? tier) {
    final t = (tier ?? '').toLowerCase();
    if (t == 'gold') return amber;
    if (t == 'silver') return slate;
    if (t == 'bronze') return amberDeep;
    if (t == 'platinum') return navy;
    if (t == 'diamond') return violet;
    return slate;
  }

  static LinearGradient avatarGradientFor(String name, {bool isWalkIn = false}) {
    if (isWalkIn) {
      return const LinearGradient(colors: [Color(0xFF475569), Color(0xFF334155)]);
    }
    const grads = [
      LinearGradient(colors: [navyDark, blue]),
      LinearGradient(colors: [orange, orangeDeep]),
      LinearGradient(colors: [emerald, emeraldDeep]),
      LinearGradient(colors: [amber, amberDeep]),
      LinearGradient(colors: [Color(0xFF1E3A8A), violet]),
      LinearGradient(colors: [Color(0xFF0F2547), Color(0xFF047857)]),
    ];
    final idx = name.codeUnits.fold<int>(0, (s, c) => s + c) % grads.length;
    return grads[idx];
  }
}

enum CustomerSortOption {
  lastVisit('Recent Visit'),
  spend('Highest Spend'),
  orders('Most Orders'),
  points('Most Points'),
  newest('Newest Joined'),
  name('Name A–Z');

  final String label;
  const CustomerSortOption(this.label);
}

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
  final String? loyaltyTier;
  final double averageOrderValue;
  final double totalSpent;
  final int visitCount;
  final DateTime? lastVisitDate;
  final DateTime? birthday;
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
    this.loyaltyTier,
    this.averageOrderValue = 0.0,
    this.totalSpent = 0.0,
    this.visitCount = 0,
    this.lastVisitDate,
    this.birthday,
    this.createdAt,
  });

  bool get isWalkIn =>
      id == 'walk-in-customer' || name.toLowerCase().trim() == 'walk in customer';

  String get normalizedPhone => (phone ?? '').replaceAll(RegExp(r'\D'), '');

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'G';
    if (parts.length == 1) return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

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
      loyaltyTier: json['loyalty_tier']?.toString(),
      averageOrderValue: (json['average_order_value'] as num?)?.toDouble() ?? 0.0,
      totalSpent: (json['total_spent'] as num?)?.toDouble() ?? 0.0,
      visitCount: (json['visit_count'] as num?)?.toInt() ?? 0,
      lastVisitDate: json['last_visit_date'] != null
          ? DateTime.tryParse(json['last_visit_date'].toString())
          : null,
      birthday: json['birthday'] != null
          ? DateTime.tryParse(json['birthday'].toString())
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
        if (loyaltyTier != null) 'loyalty_tier': loyaltyTier,
        'average_order_value': averageOrderValue,
        'total_spent': totalSpent,
        'visit_count': visitCount,
        if (lastVisitDate != null)
          'last_visit_date': lastVisitDate!.toIso8601String(),
        if (birthday != null) 'birthday': birthday!.toIso8601String(),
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
    String? loyaltyTier,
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
      loyaltyTier: loyaltyTier ?? this.loyaltyTier,
      averageOrderValue: averageOrderValue,
      totalSpent: totalSpent,
      visitCount: visitCount,
      lastVisitDate: lastVisitDate,
      birthday: birthday,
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

class LoyaltyProgramModel {
  final String? id;
  final String restaurantId;
  final bool isEnabled;
  final double spendThreshold;
  final double pointsPerAmount;
  final double amountPerPoint;
  final int maxRedemptionPercentage;
  final int? pointsExpiryDays;

  const LoyaltyProgramModel({
    this.id,
    required this.restaurantId,
    this.isEnabled = true,
    this.spendThreshold = 100,
    this.pointsPerAmount = 1,
    this.amountPerPoint = 1,
    this.maxRedemptionPercentage = 100,
    this.pointsExpiryDays,
  });

  factory LoyaltyProgramModel.fromJson(Map<String, dynamic> json) {
    return LoyaltyProgramModel(
      id: json['id']?.toString(),
      restaurantId: json['restaurant_id']?.toString() ?? '',
      isEnabled: json['is_enabled'] as bool? ?? true,
      spendThreshold: (json['spend_threshold'] as num?)?.toDouble() ?? 100,
      pointsPerAmount: (json['points_per_amount'] as num?)?.toDouble() ?? 1,
      amountPerPoint: (json['amount_per_point'] as num?)?.toDouble() ?? 1,
      maxRedemptionPercentage:
          (json['max_redemption_percentage'] as num?)?.toInt() ?? 100,
      pointsExpiryDays: (json['points_expiry_days'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toPayload() => {
        'restaurant_id': restaurantId,
        'is_enabled': isEnabled,
        'spend_threshold': spendThreshold,
        'points_per_amount': pointsPerAmount,
        'amount_per_point': amountPerPoint,
        'max_redemption_percentage': maxRedemptionPercentage,
        'points_expiry_days': pointsExpiryDays,
      };
}

class LoyaltyTierModel {
  final String id;
  final String restaurantId;
  final String name;
  final int pointsRequired;
  final double minSpent;
  final int minVisits;
  final double pointsMultiplier;
  final List<String> benefits;
  final String color;
  final int displayOrder;

  const LoyaltyTierModel({
    required this.id,
    required this.restaurantId,
    required this.name,
    this.pointsRequired = 0,
    this.minSpent = 0,
    this.minVisits = 1,
    this.pointsMultiplier = 1,
    this.benefits = const [],
    this.color = 'bg-amber-700',
    this.displayOrder = 1,
  });

  factory LoyaltyTierModel.fromJson(Map<String, dynamic> json) {
    final rawBenefits = json['benefits'];
    return LoyaltyTierModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Tier',
      pointsRequired: (json['points_required'] as num?)?.toInt() ?? 0,
      minSpent: (json['min_spent'] as num?)?.toDouble() ?? 0,
      minVisits: (json['min_visits'] as num?)?.toInt() ?? 0,
      pointsMultiplier: (json['points_multiplier'] as num?)?.toDouble() ?? 1,
      benefits: rawBenefits is List
          ? rawBenefits.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      color: json['color']?.toString() ?? 'bg-amber-700',
      displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toPayload() => {
        'restaurant_id': restaurantId,
        'name': name,
        'points_required': pointsRequired,
        'min_spent': minSpent,
        'min_visits': minVisits,
        'points_multiplier': pointsMultiplier,
        'benefits': benefits,
        'color': color,
        'display_order': displayOrder,
      };
}

bool hasTierSpendConflict(List<LoyaltyTierModel> tiers) {
  final sorted = [...tiers]..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].minSpent < sorted[i - 1].minSpent) {
      return true;
    }
  }
  return false;
}

class CustomerSegmentSummary {
  final String name;
  final String description;
  final List<CustomerModel> customers;
  final LinearGradient gradient;

  const CustomerSegmentSummary({
    required this.name,
    required this.description,
    required this.customers,
    required this.gradient,
  });
}

List<CustomerSegmentSummary> computeSmartSegments(
  List<CustomerModel> customers, {
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final reg = customers.where((c) => !c.isWalkIn).toList();
  final inactiveCutoff = ref.subtract(const Duration(days: 30));

  bool isInactive(CustomerModel c) =>
      c.lastVisitDate == null || c.lastVisitDate!.isBefore(inactiveCutoff);

  bool birthdaySoon(CustomerModel c) {
    final b = c.birthday;
    if (b == null) return false;
    var next = DateTime(ref.year, b.month, b.day);
    final today = DateTime(ref.year, ref.month, ref.day);
    if (next.isBefore(today)) {
      next = DateTime(ref.year + 1, b.month, b.day);
    }
    return next.difference(today).inDays <= 30;
  }

  return [
    CustomerSegmentSummary(
      name: 'Loyal Customers',
      description: '1,000+ loyalty points',
      customers: reg.where((c) => c.loyaltyPoints >= 1000).toList(),
      gradient: CustomerPalette.amberGradient,
    ),
    CustomerSegmentSummary(
      name: 'New Customers',
      description: '2 or fewer visits',
      customers: reg.where((c) => c.visitCount <= 2).toList(),
      gradient: CustomerPalette.emeraldGradient,
    ),
    CustomerSegmentSummary(
      name: 'High Value',
      description: 'Spent ₹5,000+',
      customers: reg.where((c) => c.totalSpent >= 5000).toList(),
      gradient: CustomerPalette.heroGradient,
    ),
    CustomerSegmentSummary(
      name: 'Frequent Visitors',
      description: '10+ visits — regulars',
      customers: reg.where((c) => c.visitCount >= 10).toList(),
      gradient: CustomerPalette.orangeGradient,
    ),
    CustomerSegmentSummary(
      name: 'Birthday Soon',
      description: 'Next 30 days',
      customers: reg.where(birthdaySoon).toList(),
      gradient: const LinearGradient(colors: [Color(0xFF1E3A8A), Color(0xFF7C3AED)]),
    ),
    CustomerSegmentSummary(
      name: 'At Risk',
      description: '5+ visits, inactive 30d+',
      customers: reg.where((c) => c.visitCount >= 5 && isInactive(c)).toList(),
      gradient: const LinearGradient(colors: [Color(0xFFDC2626), Color(0xFF991B1B)]),
    ),
  ];
}

List<List<CustomerModel>> findDuplicatePhoneGroups(List<CustomerModel> customers) {
  final map = <String, List<CustomerModel>>{};
  for (final c in customers) {
    if (c.isWalkIn) continue;
    final digits = c.normalizedPhone;
    if (digits.length < 10) continue;
    final key = digits.substring(digits.length - 10);
    map.putIfAbsent(key, () => []).add(c);
  }
  return map.values.where((g) => g.length > 1).toList();
}

const String kAllTagsFilterSentinel = '__ALL_TAGS__';

List<CustomerModel> filterAndSortCustomers({
  required List<CustomerModel> customers,
  required String query,
  required CustomerSortOption sortBy,
  String tierFilter = 'All',
  String tagFilter = kAllTagsFilterSentinel,
  double? minSpend,
  bool onlyPhone = false,
  bool onlyEmail = false,
}) {
  final q = query.trim().toLowerCase();
  final qDigits = q.replaceAll(RegExp(r'\D'), '');

  final filtered = customers.where((c) {
    if (q.isNotEmpty) {
      final matchName = c.name.toLowerCase().contains(q);
      final matchEmail = (c.email ?? '').toLowerCase().contains(q);
      final matchPhone = (c.phone ?? '').contains(q) ||
          (qDigits.isNotEmpty && c.normalizedPhone.contains(qDigits));
      final matchTag = c.tags.any((t) => t.toLowerCase().contains(q));
      if (!matchName && !matchEmail && !matchPhone && !matchTag) return false;
    }
    if (tierFilter != 'All') {
      final tier = (c.loyaltyTier ?? 'None').toLowerCase();
      if (tier != tierFilter.toLowerCase()) return false;
    }
    if (tagFilter != kAllTagsFilterSentinel && !c.tags.contains(tagFilter)) return false;
    if (minSpend != null && c.totalSpent < minSpend) return false;
    if (onlyPhone && (c.phone == null || c.phone!.trim().isEmpty)) return false;
    if (onlyEmail && (c.email == null || c.email!.trim().isEmpty)) return false;
    return true;
  }).toList();

  filtered.sort((a, b) {
    switch (sortBy) {
      case CustomerSortOption.spend:
        return b.totalSpent.compareTo(a.totalSpent);
      case CustomerSortOption.orders:
        return b.visitCount.compareTo(a.visitCount);
      case CustomerSortOption.points:
        return b.loyaltyPoints.compareTo(a.loyaltyPoints);
      case CustomerSortOption.name:
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      case CustomerSortOption.newest:
        return (b.createdAt?.millisecondsSinceEpoch ?? 0)
            .compareTo(a.createdAt?.millisecondsSinceEpoch ?? 0);
      case CustomerSortOption.lastVisit:
        return (b.lastVisitDate?.millisecondsSinceEpoch ?? 0)
            .compareTo(a.lastVisitDate?.millisecondsSinceEpoch ?? 0);
    }
  });

  return filtered;
}
