import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Size/portion variant for a menu item (`menu_item_variants` table).
class MenuItemVariant {
  final String id;
  final String name;
  final double price;
  final bool isAvailable;
  final int sortOrder;
  final bool isExisting;

  const MenuItemVariant({
    required this.id,
    required this.name,
    required this.price,
    this.isAvailable = true,
    this.sortOrder = 0,
    this.isExisting = false,
  });

  MenuItemVariant copyWith({
    String? id,
    String? name,
    double? price,
    bool? isAvailable,
    int? sortOrder,
    bool? isExisting,
  }) {
    return MenuItemVariant(
      id: id ?? this.id,
      name: name ?? this.name,
      price: price ?? this.price,
      isAvailable: isAvailable ?? this.isAvailable,
      sortOrder: sortOrder ?? this.sortOrder,
      isExisting: isExisting ?? this.isExisting,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'price': price,
      'is_available': isAvailable,
      'sort_order': sortOrder,
    };
  }

  factory MenuItemVariant.fromMap(Map<String, dynamic> map) {
    return MenuItemVariant(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      price: (map['price'] as num?)?.toDouble() ??
          double.tryParse(map['price']?.toString() ?? '') ??
          0.0,
      isAvailable:
          map['is_available'] as bool? ?? map['isAvailable'] as bool? ?? true,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      isExisting: (map['id']?.toString() ?? '').isNotEmpty,
    );
  }

  String toJson() => json.encode(toMap());

  factory MenuItemVariant.fromJson(String source) =>
      MenuItemVariant.fromMap(json.decode(source) as Map<String, dynamic>);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuItemVariant &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          price == other.price &&
          isAvailable == other.isAvailable &&
          sortOrder == other.sortOrder;

  @override
  int get hashCode => Object.hash(id, name, price, isAvailable, sortOrder);
}

/// Optional category metadata (`categories` table).
class CategoryMetaModel {
  final String id;
  final String name;
  final String menuType;
  final String? activeStartTime;
  final String? activeEndTime;

  const CategoryMetaModel({
    required this.id,
    required this.name,
    this.menuType = 'all_day',
    this.activeStartTime,
    this.activeEndTime,
  });

  factory CategoryMetaModel.fromMap(Map<String, dynamic> map) {
    return CategoryMetaModel(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString().trim() ?? '',
      menuType: map['menu_type']?.toString() ?? 'all_day',
      activeStartTime: map['active_start_time']?.toString(),
      activeEndTime: map['active_end_time']?.toString(),
    );
  }
}

/// Parsed item returned by `parse-menu` edge function.
class ParsedMenuItemDraft {
  String name;
  String description;
  double price;
  String category;
  bool isVeg;
  bool isSpecial;
  List<({String name, double price})> variants;
  bool selected;

  ParsedMenuItemDraft({
    required this.name,
    this.description = '',
    required this.price,
    required this.category,
    this.isVeg = true,
    this.isSpecial = false,
    this.variants = const [],
    this.selected = true,
  });

  factory ParsedMenuItemDraft.fromMap(Map<String, dynamic> map) {
    final rawVars = map['variants'];
    final vars = <({String name, double price})>[];
    if (rawVars is List) {
      for (final v in rawVars) {
        if (v is Map) {
          final vn = v['name']?.toString().trim() ?? '';
          final vp = (v['price'] as num?)?.toDouble() ??
              double.tryParse(v['price']?.toString() ?? '') ??
              0.0;
          if (vn.isNotEmpty) vars.add((name: vn, price: vp));
        }
      }
    }
    return ParsedMenuItemDraft(
      name: map['name']?.toString().trim() ?? '',
      description: map['description']?.toString().trim() ?? '',
      price: (map['price'] as num?)?.toDouble() ??
          double.tryParse(map['price']?.toString() ?? '') ??
          0.0,
      category: map['category']?.toString().trim().isNotEmpty == true
          ? map['category'].toString().trim()
          : 'Main Course',
      isVeg: map['is_veg'] as bool? ?? true,
      isSpecial: map['is_special'] as bool? ?? false,
      variants: vars,
    );
  }
}

/// Core Menu Item Model matching Supabase `menu_items` schema.
class MenuItem {
  final String id;
  final String restaurantId;
  final String name;
  final double price;
  final String category;
  final String? description;
  final bool isAvailable;
  final String? imageUrl;
  final List<MenuItemVariant> variants;
  /// `true` = Veg, `false` = Non-Veg, `null` = Other.
  final bool? isVeg;
  final bool isSpecial;
  final List<String> dietaryTags;
  final Map<String, dynamic> translations;
  final String? pricingType;
  final String? pricingUnit;
  final double? baseUnitQuantity;
  final DateTime? createdAt;

  const MenuItem({
    required this.id,
    required this.restaurantId,
    required this.name,
    required this.price,
    required this.category,
    this.description,
    this.isAvailable = true,
    this.imageUrl,
    this.variants = const [],
    this.isVeg = true,
    this.isSpecial = false,
    this.dietaryTags = const [],
    this.translations = const {},
    this.pricingType,
    this.pricingUnit,
    this.baseUnitQuantity,
    this.createdAt,
  });

  static const _unset = Object();

  MenuItem copyWith({
    String? id,
    String? restaurantId,
    String? name,
    double? price,
    String? category,
    String? description,
    bool? isAvailable,
    Object? imageUrl = _unset,
    List<MenuItemVariant>? variants,
    Object? isVeg = _unset,
    bool? isSpecial,
    List<String>? dietaryTags,
    Map<String, dynamic>? translations,
    String? pricingType,
    Object? pricingUnit = _unset,
    Object? baseUnitQuantity = _unset,
    DateTime? createdAt,
  }) {
    return MenuItem(
      id: id ?? this.id,
      restaurantId: restaurantId ?? this.restaurantId,
      name: name ?? this.name,
      price: price ?? this.price,
      category: category ?? this.category,
      description: description ?? this.description,
      isAvailable: isAvailable ?? this.isAvailable,
      imageUrl: identical(imageUrl, _unset) ? this.imageUrl : imageUrl as String?,
      variants: variants ?? this.variants,
      isVeg: identical(isVeg, _unset) ? this.isVeg : isVeg as bool?,
      isSpecial: isSpecial ?? this.isSpecial,
      dietaryTags: dietaryTags ?? this.dietaryTags,
      translations: translations ?? this.translations,
      pricingType: pricingType ?? this.pricingType,
      pricingUnit: identical(pricingUnit, _unset)
          ? this.pricingUnit
          : pricingUnit as String?,
      baseUnitQuantity: identical(baseUnitQuantity, _unset)
          ? this.baseUnitQuantity
          : baseUnitQuantity as double?,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// Remote payload strictly matching `public.menu_items` columns.
  Map<String, dynamic> toRemoteJson() {
    final pt = (pricingType ?? 'fixed').isEmpty ? 'fixed' : pricingType!;
    return {
      'name': name.trim(),
      'description': description?.trim() ?? '',
      'price': price,
      'category': category.trim().isEmpty ? 'Other' : category.trim(),
      'image_url': imageUrl,
      'is_available': isAvailable,
      'is_veg': isVeg,
      'is_special': isSpecial,
      'dietary_tags': dietaryTags,
      'translations': translations,
      'pricing_type': pt,
      'pricing_unit': pt != 'fixed' ? pricingUnit : null,
      'base_unit_quantity': pt != 'fixed' ? (baseUnitQuantity ?? 1.0) : null,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'restaurant_id': restaurantId,
      'name': name,
      'price': price,
      'category': category,
      'description': description,
      'is_available': isAvailable,
      'image_url': imageUrl,
      'variants': variants.map((x) => x.toMap()).toList(),
      'is_veg': isVeg,
      'is_special': isSpecial,
      'dietary_tags': dietaryTags,
      'translations': translations,
      'pricing_type': pricingType,
      'pricing_unit': pricingUnit,
      'base_unit_quantity': baseUnitQuantity,
      'created_at': createdAt?.toIso8601String(),
    };
  }

  factory MenuItem.fromMap(Map<String, dynamic> map) {
    final parsedVariants = <MenuItemVariant>[];
    final rawVars = map['variants'];
    if (rawVars is List) {
      for (final v in rawVars) {
        if (v is Map) {
          parsedVariants.add(
            MenuItemVariant.fromMap(Map<String, dynamic>.from(v)),
          );
        }
      }
    } else if (rawVars is String && rawVars.isNotEmpty) {
      try {
        final decoded = json.decode(rawVars);
        if (decoded is List) {
          for (final v in decoded) {
            if (v is Map) {
              parsedVariants.add(
                MenuItemVariant.fromMap(Map<String, dynamic>.from(v)),
              );
            }
          }
        }
      } catch (_) {}
    }

    final tags = <String>[];
    final rawTags = map['dietary_tags'];
    if (rawTags is List) {
      for (final t in rawTags) {
        final s = t?.toString().trim() ?? '';
        if (s.isNotEmpty) tags.add(s);
      }
    }

    Map<String, dynamic> parsedTranslations = {};
    final rawTr = map['translations'];
    if (rawTr is Map) {
      parsedTranslations = Map<String, dynamic>.from(rawTr);
    } else if (rawTr is String && rawTr.isNotEmpty) {
      try {
        final decoded = json.decode(rawTr);
        if (decoded is Map) {
          parsedTranslations = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    // Preserve explicit null for "Other" diet type!
    bool? resolvedIsVeg;
    if (map.containsKey('is_veg')) {
      resolvedIsVeg = map['is_veg'] as bool?;
    } else if (map.containsKey('isVeg')) {
      resolvedIsVeg = map['isVeg'] as bool?;
    } else {
      resolvedIsVeg = true;
    }

    return MenuItem(
      id: map['id']?.toString() ?? '',
      restaurantId: map['restaurant_id']?.toString() ??
          map['restaurantId']?.toString() ??
          '',
      name: map['name']?.toString() ?? '',
      price: (map['price'] as num?)?.toDouble() ??
          double.tryParse(map['price']?.toString() ?? '') ??
          0.0,
      category: map['category']?.toString() ?? 'General',
      description: map['description']?.toString(),
      isAvailable:
          map['is_available'] as bool? ?? map['isAvailable'] as bool? ?? true,
      imageUrl: map['image_url']?.toString() ?? map['imageUrl']?.toString(),
      variants: parsedVariants,
      isVeg: resolvedIsVeg,
      isSpecial:
          map['is_special'] as bool? ?? map['isSpecial'] as bool? ?? false,
      dietaryTags: tags,
      translations: parsedTranslations,
      pricingType:
          map['pricing_type']?.toString() ?? map['pricingType']?.toString(),
      pricingUnit:
          map['pricing_unit']?.toString() ?? map['pricingUnit']?.toString(),
      baseUnitQuantity: (map['base_unit_quantity'] as num?)?.toDouble() ??
          (map['baseUnitQuantity'] as num?)?.toDouble(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : null,
    );
  }

  String toJson() => json.encode(toMap());

  factory MenuItem.fromJson(String source) =>
      MenuItem.fromMap(json.decode(source) as Map<String, dynamic>);

  String translationField(String lang, String field) {
    final block = translations[lang];
    if (block is Map) return block[field]?.toString() ?? '';
    return '';
  }

  bool get hasTranslations =>
      translationField('hi', 'name').isNotEmpty ||
      translationField('hi', 'description').isNotEmpty ||
      translationField('mr', 'name').isNotEmpty ||
      translationField('mr', 'description').isNotEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          restaurantId == other.restaurantId &&
          name == other.name &&
          description == other.description &&
          price == other.price &&
          category == other.category &&
          isAvailable == other.isAvailable &&
          imageUrl == other.imageUrl &&
          isVeg == other.isVeg &&
          isSpecial == other.isSpecial &&
          pricingType == other.pricingType &&
          pricingUnit == other.pricingUnit &&
          baseUnitQuantity == other.baseUnitQuantity &&
          createdAt == other.createdAt &&
          listEquals(dietaryTags, other.dietaryTags) &&
          listEquals(variants, other.variants);

  @override
  int get hashCode => Object.hash(
        id,
        restaurantId,
        name,
        description,
        price,
        category,
        isAvailable,
        imageUrl,
        isVeg,
        isSpecial,
        pricingType,
        pricingUnit,
        baseUnitQuantity,
        createdAt,
        Object.hashAll(dietaryTags),
        Object.hashAll(variants),
      );
}
