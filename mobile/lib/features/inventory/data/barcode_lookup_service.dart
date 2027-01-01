import 'dart:async';
import 'dart:convert';
import 'dart:io';

class BarcodeProductInfo {
  final String barcode;
  final String name;
  final String? brand;
  final String? packSize;
  final String category;
  final String suggestedUnit;

  const BarcodeProductInfo({
    required this.barcode,
    required this.name,
    this.brand,
    this.packSize,
    required this.category,
    required this.suggestedUnit,
  });
}

/// Free OpenFoodFacts lookup (no API key required; covers many `890...` Indian goods).
class BarcodeLookupService {
  static final RegExp _validCode = RegExp(r'^[A-Za-z0-9\-]{4,32}$');

  static const Set<String> _broadNonBeverageTags = {
    'en:plant-based-foods-and-beverages',
    'en:foods-and-beverages',
    'en:plant-based-foods',
    'plant-based-foods-and-beverages',
    'foods-and-beverages',
  };

  static bool _isSpecificBeverageTag(String raw) {
    final tag = raw.toLowerCase().trim();
    if (_broadNonBeverageTags.contains(tag)) return false;
    final clean = tag.contains(':') ? tag.split(':').last : tag;
    if (clean == 'plant-based-foods-and-beverages' ||
        clean == 'foods-and-beverages') {
      return false;
    }
    return RegExp(
      r'^(beverages?|drinks?|soft-drinks?|juices?|fruit-juices?|waters?|mineral-waters?|flavored-waters?|teas?|iced-teas?|coffees?|energy-drinks?|sodas?|carbonated-drinks?|dairy-drinks?|non-alcoholic-beverages?|alcoholic-beverages?|sports-drinks?)$',
    ).hasMatch(clean);
  }

  static bool _isSpecificDairyTag(String raw) {
    final tag = raw.toLowerCase().trim();
    final clean = tag.contains(':') ? tag.split(':').last : tag;
    if (clean.contains('peanut') ||
        clean.contains('almond') ||
        clean.contains('cashew') ||
        clean.contains('nut-butter') ||
        clean.contains('nut-butters') ||
        clean.contains('cocoa-butter') ||
        clean.contains('shea-butter') ||
        clean.contains('plant-based') ||
        clean.contains('soy-milk') ||
        clean.contains('oat-milk') ||
        clean.contains('almond-milk') ||
        clean.contains('coconut-milk')) {
      return false;
    }
    return RegExp(
      r'^(dairies|dairy|milks?|dairy-drinks?|cheeses?|butters?|salted-butters?|unsalted-butters?|yogurts?|yoghurt|curds?|paneers?|ghees?|creams?|dairy-desserts?|condensed-milks?|evaporated-milks?|buttermilks?)$',
    ).hasMatch(clean);
  }

  static String mapCategory(List<dynamic>? tags) {
    if (tags == null || tags.isEmpty) return 'Other';
    final normalizedTags =
        tags.map((t) => t.toString().toLowerCase().trim()).toList();
    final filtered =
        normalizedTags.where((t) => !_broadNonBeverageTags.contains(t)).toList();
    final joined = filtered.join(' ');
    if (normalizedTags.any(_isSpecificDairyTag)) {
      return 'Dairy';
    }
    if (normalizedTags.any(_isSpecificBeverageTag)) {
      return 'Beverages';
    }
    if (joined.contains('bread') ||
        joined.contains('bakery') ||
        joined.contains('biscuit') ||
        joined.contains('cookie') ||
        joined.contains('cake') ||
        joined.contains('pastry')) {
      return 'Bakery';
    }
    if (joined.contains('spice') ||
        joined.contains('seasoning') ||
        joined.contains('condiment') ||
        joined.contains('sauce') ||
        joined.contains('masala') ||
        joined.contains('pickle')) {
      return 'Spices';
    }
    if (joined.contains('meat') ||
        joined.contains('seafood') ||
        joined.contains('fish') ||
        joined.contains('poultry') ||
        joined.contains('chicken')) {
      return 'Meat & Seafood';
    }
    if (joined.contains('vegetable')) return 'Vegetables';
    if (joined.contains('fruit')) return 'Fruits';
    if (joined.contains('cereal') ||
        joined.contains('flour') ||
        joined.contains('rice') ||
        joined.contains('pasta') ||
        joined.contains('noodle') ||
        joined.contains('oil') ||
        joined.contains('pulse') ||
        joined.contains('grain') ||
        joined.contains('snack') ||
        joined.contains('sugar') ||
        joined.contains('salt') ||
        joined.contains('grocer')) {
      return 'Groceries';
    }
    return 'Other';
  }

  /// Pure parser for OpenFoodFacts v2 response — directly unit-testable.
  static BarcodeProductInfo? parseOpenFoodFactsResponse(
    String barcode,
    Map<String, dynamic> json,
  ) {
    final status = json['status'];
    if (status != 1 && status != '1') return null;
    final rawProduct = json['product'];
    if (rawProduct is! Map) return null;
    final product = Map<String, dynamic>.from(rawProduct);

    final rawName = (product['product_name']?.toString().trim().isNotEmpty == true)
        ? product['product_name'].toString().trim()
        : (product['product_name_en']?.toString().trim() ?? '');
    final rawBrand = product['brands']?.toString().trim() ?? '';
    final primaryBrand = rawBrand.isNotEmpty
        ? rawBrand.split(',').first.trim()
        : '';
    final packSize = product['quantity']?.toString().trim() ?? '';

    if (rawName.isEmpty && primaryBrand.isEmpty) return null;

    String combinedName = rawName.isNotEmpty ? rawName : primaryBrand;
    if (primaryBrand.isNotEmpty &&
        !combinedName.toLowerCase().contains(primaryBrand.toLowerCase())) {
      combinedName = '$primaryBrand $combinedName';
    }
    if (packSize.isNotEmpty &&
        !combinedName.toLowerCase().contains(packSize.toLowerCase())) {
      combinedName = '$combinedName $packSize';
    }

    final tags = product['categories_tags'];
    final category = mapCategory(tags is List ? tags : null);

    // Packaged retail barcodes are safest counted as `pack` unless clearly sold by piece.
    final suggestedUnit =
        packSize.toLowerCase().contains('pc') ||
                packSize.toLowerCase().contains('piece')
            ? 'piece'
            : 'pack';

    return BarcodeProductInfo(
      barcode: barcode.trim(),
      name: combinedName.trim(),
      brand: primaryBrand.isEmpty ? null : primaryBrand,
      packSize: packSize.isEmpty ? null : packSize,
      category: category,
      suggestedUnit: suggestedUnit,
    );
  }

  static Future<BarcodeProductInfo?> lookupBarcode(String rawCode) async {
    final code = rawCode.trim();
    if (!_validCode.hasMatch(code)) return null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.https(
        'world.openfoodfacts.org',
        '/api/v2/product/${Uri.encodeComponent(code)}.json',
        {'fields': 'product_name,product_name_en,brands,quantity,categories_tags'},
      );
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 5));
      req.headers.set(HttpHeaders.userAgentHeader, 'SwadeshiPOS/1.0');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      return parseOpenFoodFactsResponse(
        code,
        Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
