import 'package:equatable/equatable.dart';

/// Standardized Non-Chargeable (NC) reason option matching web `src/constants/ncReasons.ts`.
class NcReasonOption extends Equatable {
  final String value;
  final String label;

  const NcReasonOption({required this.value, required this.label});

  @override
  List<Object?> get props => [value, label];
}

/// Standardized NC reasons list matching web `src/constants/ncReasons.ts`.
const List<NcReasonOption> ncReasons = [
  NcReasonOption(value: 'staff_meal', label: 'Staff Meal'),
  NcReasonOption(value: 'promotional', label: 'Promotional'),
  NcReasonOption(value: 'vip_guest', label: 'VIP Guest'),
  NcReasonOption(value: 'complaint', label: 'Complaint Resolution'),
  NcReasonOption(value: 'management', label: 'Management Discretion'),
  NcReasonOption(value: 'event', label: 'Event/Catering'),
  NcReasonOption(value: 'other', label: 'Other'),
];

/// Returns human-readable label for a stored `nc_reason` value.
String ncReasonLabel(String? value) {
  if (value == null || value.trim().isEmpty) return '';
  final norm = value.trim().toLowerCase();
  for (final option in ncReasons) {
    if (option.value == norm) return option.label;
  }
  return value.trim();
}

/// Modifier or extra add-on for a menu item (e.g. Extra Cheese, Spicy Mayo, Medium Size)
class MenuItemModifier extends Equatable {
  final String id;
  final String name;
  final double price;

  const MenuItemModifier({
    required this.id,
    required this.name,
    this.price = 0.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
      };

  factory MenuItemModifier.fromJson(Map<String, dynamic> json) =>
      MenuItemModifier(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        price: (json['price'] as num?)?.toDouble() ?? 0.0,
      );

  @override
  List<Object?> get props => [id, name, price];
}

/// Size/portion variant for a menu item (from `menu_item_variants` table, e.g. Half, Full)
class MenuItemSizeVariant extends Equatable {
  final String id;
  final String menuItemId;
  final String name;
  final double price;
  final int sortOrder;
  final bool isAvailable;

  const MenuItemSizeVariant({
    required this.id,
    this.menuItemId = '',
    required this.name,
    required this.price,
    this.sortOrder = 0,
    this.isAvailable = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'menu_item_id': menuItemId,
        'name': name,
        'price': price,
        'sort_order': sortOrder,
        'is_available': isAvailable,
      };

  factory MenuItemSizeVariant.fromJson(Map<String, dynamic> json) {
    final rawPrice = json['price'];
    final parsedPrice = rawPrice is num
        ? rawPrice.toDouble()
        : double.tryParse(rawPrice?.toString() ?? '0') ?? 0.0;
    final rawSort = json['sort_order'] ?? json['sortOrder'];
    final parsedSort = rawSort is num
        ? rawSort.toInt()
        : int.tryParse(rawSort?.toString() ?? '0') ?? 0;

    return MenuItemSizeVariant(
      id: json['id']?.toString() ?? '',
      menuItemId: (json['menu_item_id'] ?? json['menuItemId'])?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      price: parsedPrice,
      sortOrder: parsedSort,
      isAvailable:
          (json['is_available'] ?? json['isAvailable']) as bool? ?? true,
    );
  }

  @override
  List<Object?> get props =>
      [id, menuItemId, name, price, sortOrder, isAvailable];
}

/// Catalog menu item displayed in the POS grid
class MenuItem extends Equatable {
  final String id;
  final String name;
  final String category;
  final double price;
  final String? description;
  final String? imageUrl;
  final bool isAvailable;
  final bool isVeg;
  final List<MenuItemModifier> modifiers;
  final List<MenuItemSizeVariant> variants;

  const MenuItem({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    this.description,
    this.imageUrl,
    this.isAvailable = true,
    this.isVeg = true,
    this.modifiers = const [],
    this.variants = const [],
  });

  bool get hasVariants => variants.isNotEmpty;

  /// Matches both base item ID and variant-suffixed ID (`<id>__<variantId>`).
  bool matchesCartMenuItemId(String cartMenuItemId) =>
      cartMenuItemId == id || cartMenuItemId.startsWith('${id}__');

  /// Produces a cart-ready MenuItem with variant suffix and replacement price.
  MenuItem withSelectedVariant(MenuItemSizeVariant variant) => copyWith(
        id: '${id}__${variant.id}',
        name: '$name (${variant.name})',
        price: variant.price,
        variants: const [],
      );

  MenuItem copyWith({
    String? id,
    String? name,
    String? category,
    double? price,
    String? description,
    String? imageUrl,
    bool? isAvailable,
    bool? isVeg,
    List<MenuItemModifier>? modifiers,
    List<MenuItemSizeVariant>? variants,
  }) {
    return MenuItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      price: price ?? this.price,
      description: description ?? this.description,
      imageUrl: imageUrl ?? this.imageUrl,
      isAvailable: isAvailable ?? this.isAvailable,
      isVeg: isVeg ?? this.isVeg,
      modifiers: modifiers ?? this.modifiers,
      variants: variants ?? this.variants,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'price': price,
        'description': description,
        'imageUrl': imageUrl,
        'isAvailable': isAvailable,
        'isVeg': isVeg,
        'modifiers': modifiers.map((m) => m.toJson()).toList(),
        'variants': variants.map((v) => v.toJson()).toList(),
      };

  factory MenuItem.fromJson(Map<String, dynamic> json) => MenuItem(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        category: json['category']?.toString() ?? 'General',
        price: (json['price'] as num?)?.toDouble() ?? 0.0,
        description: json['description'] as String?,
        imageUrl: json['imageUrl'] as String?,
        isAvailable: json['isAvailable'] as bool? ?? true,
        isVeg: json['isVeg'] as bool? ?? true,
        modifiers: (json['modifiers'] as List<dynamic>?)
                ?.map((e) =>
                    MenuItemModifier.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        variants: (json['variants'] as List<dynamic>?)
                ?.map((e) =>
                    MenuItemSizeVariant.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );

  @override
  List<Object?> get props => [
        id,
        name,
        category,
        price,
        description,
        imageUrl,
        isAvailable,
        isVeg,
        modifiers,
        variants,
      ];
}

/// Item in the active POS Cart
class CartItem extends Equatable {
  final String id; // Unique line item key (e.g. uuid or id_modifiers)
  final String menuItemId;
  final String name;
  final double price; // Base item unit price
  final int quantity;
  final List<MenuItemModifier> selectedModifiers;
  final String notes;
  final double? originalPrice;
  final double? customPrice;
  final bool isComplimentary;
  final bool isHalf;
  final String priority; // 'normal' | 'first' | 'last'
  final bool isCustom;

  const CartItem({
    required this.id,
    required this.menuItemId,
    required this.name,
    required this.price,
    this.quantity = 1,
    this.selectedModifiers = const [],
    this.notes = '',
    this.originalPrice,
    this.customPrice,
    this.isComplimentary = false,
    this.isHalf = false,
    this.priority = 'normal',
    this.isCustom = false,
  });

  /// Base menu item ID stripping any `<id>__<variantId>` suffix.
  String get menuItemIdBase =>
      menuItemId.contains('__') ? menuItemId.split('__').first : menuItemId;

  /// Effective base unit price before modifiers (`0.0` when complimentary).
  double get effectiveUnitPrice =>
      isComplimentary ? 0.0 : (customPrice ?? price);

  /// Total unit price including modifiers (`0.0` when complimentary).
  double get unitPrice {
    if (isComplimentary) return 0.0;
    final modifiersTotal =
        selectedModifiers.fold(0.0, (sum, mod) => sum + mod.price);
    return (customPrice ?? price) + modifiersTotal;
  }

  /// Total price for this line item (unitPrice * quantity)
  double get totalPrice => unitPrice * quantity;

  CartItem copyWith({
    String? id,
    String? menuItemId,
    String? name,
    double? price,
    int? quantity,
    List<MenuItemModifier>? selectedModifiers,
    String? notes,
    double? originalPrice,
    bool clearOriginalPrice = false,
    double? customPrice,
    bool clearCustomPrice = false,
    bool? isComplimentary,
    bool? isHalf,
    String? priority,
    bool? isCustom,
  }) {
    return CartItem(
      id: id ?? this.id,
      menuItemId: menuItemId ?? this.menuItemId,
      name: name ?? this.name,
      price: price ?? this.price,
      quantity: quantity ?? this.quantity,
      selectedModifiers: selectedModifiers ?? this.selectedModifiers,
      notes: notes ?? this.notes,
      originalPrice:
          clearOriginalPrice ? null : (originalPrice ?? this.originalPrice),
      customPrice: clearCustomPrice ? null : (customPrice ?? this.customPrice),
      isComplimentary: isComplimentary ?? this.isComplimentary,
      isHalf: isHalf ?? this.isHalf,
      priority: priority ?? this.priority,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'menuItemId': menuItemId,
        'name': name,
        'price': price,
        'quantity': quantity,
        'selectedModifiers':
            selectedModifiers.map((m) => m.toJson()).toList(),
        'notes': notes,
        if (originalPrice != null) 'originalPrice': originalPrice,
        if (customPrice != null) 'customPrice': customPrice,
        'isComplimentary': isComplimentary,
        'isHalf': isHalf,
        'priority': priority,
        'isCustom': isCustom,
      };

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
        id: json['id'] as String? ?? '',
        menuItemId: json['menuItemId'] as String? ?? '',
        name: json['name'] as String? ?? '',
        price: (json['price'] as num?)?.toDouble() ?? 0.0,
        quantity: json['quantity'] as int? ?? 1,
        selectedModifiers: (json['selectedModifiers'] as List<dynamic>?)
                ?.map((e) =>
                    MenuItemModifier.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        notes: json['notes'] as String? ?? '',
        originalPrice: (json['originalPrice'] as num?)?.toDouble(),
        customPrice: (json['customPrice'] as num?)?.toDouble(),
        isComplimentary: json['isComplimentary'] as bool? ?? false,
        isHalf: json['isHalf'] as bool? ?? false,
        priority: json['priority'] as String? ?? 'normal',
        isCustom: json['isCustom'] as bool? ?? false,
      );

  @override
  List<Object?> get props => [
        id,
        menuItemId,
        name,
        price,
        quantity,
        selectedModifiers,
        notes,
        originalPrice,
        customPrice,
        isComplimentary,
        isHalf,
        priority,
        isCustom,
      ];
}

/// Order held in parking / pending tab
class HeldOrder extends Equatable {
  final String id;
  final String tableOrCustomer; // table or customer name
  final List<CartItem> items;
  final DateTime timestamp;
  final double subtotal;
  final double discountAmount;
  final double tax;
  final double total;
  final String notes;

  const HeldOrder({
    required this.id,
    required this.tableOrCustomer,
    required this.items,
    required this.timestamp,
    required this.subtotal,
    this.discountAmount = 0.0,
    required this.tax,
    required this.total,
    this.notes = '',
  });

  HeldOrder copyWith({
    String? id,
    String? tableOrCustomer,
    List<CartItem>? items,
    DateTime? timestamp,
    double? subtotal,
    double? discountAmount,
    double? tax,
    double? total,
    String? notes,
  }) {
    return HeldOrder(
      id: id ?? this.id,
      tableOrCustomer: tableOrCustomer ?? this.tableOrCustomer,
      items: items ?? this.items,
      timestamp: timestamp ?? this.timestamp,
      subtotal: subtotal ?? this.subtotal,
      discountAmount: discountAmount ?? this.discountAmount,
      tax: tax ?? this.tax,
      total: total ?? this.total,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tableOrCustomer': tableOrCustomer,
        'items': items.map((i) => i.toJson()).toList(),
        'timestamp': timestamp.toIso8601String(),
        'subtotal': subtotal,
        'discountAmount': discountAmount,
        'tax': tax,
        'total': total,
        'notes': notes,
      };

  factory HeldOrder.fromJson(Map<String, dynamic> json) => HeldOrder(
        id: json['id'] as String? ?? '',
        tableOrCustomer: json['tableOrCustomer'] as String? ?? 'Quick Serve',
        items: (json['items'] as List<dynamic>?)
                ?.map((e) => CartItem.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        timestamp: json['timestamp'] != null
            ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
            : DateTime.now(),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0.0,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0.0,
        tax: (json['tax'] as num?)?.toDouble() ?? 0.0,
        total: (json['total'] as num?)?.toDouble() ?? 0.0,
        notes: json['notes'] as String? ?? '',
      );

  @override
  List<Object?> get props => [
        id,
        tableOrCustomer,
        items,
        timestamp,
        subtotal,
        discountAmount,
        tax,
        total,
        notes,
      ];
}

enum DiscountType { percentage, fixed }

enum PaymentMethod { cash, upi, card, split }

class SplitPaymentEntry extends Equatable {
  final PaymentMethod method;
  final double amount;

  const SplitPaymentEntry({
    required this.method,
    required this.amount,
  });

  @override
  List<Object?> get props => [method, amount];
}
