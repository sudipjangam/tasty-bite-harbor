import 'dart:math' as math;
import '../models/inventory_item_model.dart';

/// 1:1 port of `src/utils/billUtils.ts` + clean quantity & CSV helpers.
class BillMatchingUtils {
  static const List<String> inventoryCategories = [
    'Vegetables',
    'Fruits',
    'Groceries',
    'Meat & Seafood',
    'Dairy',
    'Bakery',
    'Beverages',
    'Spices',
    'Packaging',
    'Other',
  ];

  static const List<String> standardUnits = [
    'kg',
    'g',
    'l',
    'ml',
    'piece',
    'dozen',
    'box',
    'pack',
  ];

  static final RegExp _sizeTokens = RegExp(
    r'\b(\d+(\.\d+)?)\s*(ml|l|ltr|litre|liters?|g|gm|gms|gram|grams?|kg|kgs?|pcs?|pieces?|boxes?|packs?|pkts?|bottles?|cans?|nos?)\b',
    caseSensitive: false,
  );

  static final RegExp _brandTokens = RegExp(
    r'\b(aashirvaad|amul|tata|nestle|britannia|mother\s*dairy|patanjali|fortune|saffola|sundrop|dabur|haldiram|mdh|everest|catch|tops|kissan|maggi)\b',
    caseSensitive: false,
  );

  /// Clean floating point display (avoids `4.960000000000001`).
  static String formatQty(num value) {
    final rounded = (value * 100).round() / 100;
    if (rounded == rounded.roundToDouble()) {
      return rounded.toInt().toString();
    }
    var s = rounded.toStringAsFixed(2);
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return s;
  }

  static String normalizeUnitString(String unit) {
    final u = unit.toLowerCase().trim();
    switch (u) {
      case 'kg':
      case 'kgs':
      case 'kilogram':
      case 'kilograms':
        return 'kg';
      case 'g':
      case 'gm':
      case 'gms':
      case 'gram':
      case 'grams':
        return 'g';
      case 'l':
      case 'ltr':
      case 'ltrs':
      case 'liter':
      case 'liters':
      case 'litre':
      case 'litres':
        return 'l';
      case 'ml':
      case 'milliliter':
      case 'milliliters':
        return 'ml';
      case 'pc':
      case 'pcs':
      case 'piece':
      case 'pieces':
      case 'no':
      case 'nos':
      case 'unit':
      case 'units':
        return 'piece';
      case 'dozen':
      case 'doz':
        return 'dozen';
      case 'box':
      case 'boxes':
      case 'carton':
        return 'box';
      case 'pack':
      case 'packs':
      case 'pkt':
      case 'pkts':
      case 'packet':
      case 'packets':
      case 'bundle':
      case 'can':
      case 'bottle':
        return 'pack';
      default:
        return u.isEmpty ? 'kg' : u;
    }
  }

  static String normalizeForMatching(String name) {
    return name
        .toLowerCase()
        .replaceAll(_sizeTokens, '')
        .replaceAll(_brandTokens, '')
        .replaceAll(RegExp(r'\bpet\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^a-z\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> _getProductTokens(String name) {
    return normalizeForMatching(name)
        .split(RegExp(r'\s+'))
        .where((t) => t.length > 1)
        .toList();
  }

  static int levenshteinDistance(String a, String b) {
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    final matrix = List.generate(
      b.length + 1,
      (i) => List<int>.filled(a.length + 1, 0),
    );
    for (var i = 0; i <= b.length; i++) {
      matrix[i][0] = i;
    }
    for (var j = 0; j <= a.length; j++) {
      matrix[0][j] = j;
    }
    for (var i = 1; i <= b.length; i++) {
      for (var j = 1; j <= a.length; j++) {
        if (b[i - 1] == a[j - 1]) {
          matrix[i][j] = matrix[i - 1][j - 1];
        } else {
          matrix[i][j] = 1 +
              math.min(
                matrix[i - 1][j - 1],
                math.min(matrix[i][j - 1], matrix[i - 1][j]),
              );
        }
      }
    }
    return matrix[b.length][a.length];
  }

  static SupplierModel? findBestSupplierMatch(
    String? extractedName,
    List<SupplierModel> suppliers,
  ) {
    if (extractedName == null ||
        extractedName.trim().isEmpty ||
        suppliers.isEmpty) {
      return null;
    }
    final norm = extractedName.toLowerCase().trim();
    SupplierModel? best;
    var bestDist = 999999;

    for (final s in suppliers) {
      final sNorm = s.name.toLowerCase().trim();
      if (sNorm == norm) return s;
      if (sNorm.contains(norm) || norm.contains(sNorm)) return s;
      final dist = levenshteinDistance(norm, sNorm);
      final tol = (math.max(norm.length, sNorm.length) * 0.4).floor();
      if (dist < bestDist && dist <= tol) {
        bestDist = dist;
        best = s;
      }
    }
    return best;
  }

  static ({InventoryItem item, int confidence})? findBestInventoryMatch(
    String itemName,
    List<InventoryItem> inventoryItems,
  ) {
    if (itemName.trim().isEmpty || inventoryItems.isEmpty) return null;
    final normItem = normalizeForMatching(itemName);
    final itemTokens = _getProductTokens(itemName);

    InventoryItem? bestItem;
    double bestScore = 0;

    for (final inv in inventoryItems) {
      final normInv = normalizeForMatching(inv.name);
      final invTokens = _getProductTokens(inv.name);
      double score = 0;

      if (normInv == normItem && normInv.isNotEmpty) {
        return (item: inv, confidence: 100);
      }

      if (normInv.isNotEmpty && normItem.isNotEmpty) {
        if (normInv.contains(normItem) || normItem.contains(normInv)) {
          final ratio = math.min(normInv.length, normItem.length) /
              math.max(normInv.length, normItem.length);
          score = math.max(score, ratio * 90);
        }
      }

      if (itemTokens.isNotEmpty && invTokens.isNotEmpty) {
        final overlap = invTokens
            .where((invT) => itemTokens.any(
                (itemT) => invT.contains(itemT) || itemT.contains(invT)))
            .length;
        final tokenScore =
            (overlap / math.max(invTokens.length, itemTokens.length)) * 85;
        score = math.max(score, tokenScore);
      }

      if (normItem.isNotEmpty && normInv.isNotEmpty) {
        final dist = levenshteinDistance(normItem, normInv);
        final maxLen = math.max(normItem.length, normInv.length);
        final tol = (maxLen * 0.25).floor();
        if (tol > 0 && dist <= tol) {
          final fuzzyScore = ((tol - dist) / tol) * 70;
          score = math.max(score, fuzzyScore);
        }
      }

      if (score > bestScore && score >= 40) {
        bestScore = score;
        bestItem = inv;
      }
    }

    if (bestItem == null) return null;
    return (item: bestItem, confidence: bestScore.round());
  }

  static ExtractedBillItem normalizeExtractedItem(ExtractedBillItem item) {
    if (item.actualQuantity != null && item.actualUnit != null) {
      item.actualUnit = normalizeUnitString(item.actualUnit!);
      return item;
    }

    final uLow = item.unit.toLowerCase().trim();
    const pcsUnits = {
      'pcs',
      'pc',
      'piece',
      'pieces',
      'nos',
      'no',
      'bottle',
      'bottles',
      'box',
      'boxes',
      'pack',
      'packs',
      'pkt',
      'pkts',
      'can',
      'cans',
    };

    if (!pcsUnits.contains(uLow)) {
      item.actualQuantity = item.quantity;
      item.actualUnit = normalizeUnitString(item.unit);
      return item;
    }

    final match = RegExp(
      r'(\d+(?:\.\d+)?)\s*(ml|l|ltr|litre|g|gm|gms|gram|kg|kgs?)\b',
      caseSensitive: false,
    ).firstMatch(item.itemName);

    if (match != null && item.packageSize == null) {
      final size = double.tryParse(match.group(1)!) ?? 1;
      final sizeUnit = normalizeUnitString(match.group(2)!);
      item.packageSize = size;
      item.packageUnit = sizeUnit;
      item.actualQuantity = item.quantity * size;
      item.actualUnit = sizeUnit;
      return item;
    }

    if (item.packageSize != null && item.packageUnit != null) {
      item.actualQuantity = item.quantity * item.packageSize!;
      item.actualUnit = normalizeUnitString(item.packageUnit!);
      return item;
    }

    item.actualQuantity = item.quantity;
    item.actualUnit = normalizeUnitString(item.unit);
    return item;
  }

  static String _csvCell(Object? v) {
    final s = (v ?? '').toString();
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  static String buildInventoryCsv(
    List<InventoryItem> items, {
    String currencySymbol = '₹',
  }) {
    final lines = <String>[
      'Name,Category,Quantity,Unit,Reorder Level,Cost Per Unit ($currencySymbol),Total Value ($currencySymbol),Status',
    ];
    for (final it in items) {
      final status = it.isOutOfStock
          ? 'Out of Stock'
          : it.isLowStock
              ? 'Low Stock'
              : 'In Stock';
      lines.add([
        _csvCell(it.name),
        _csvCell(it.category),
        formatQty(it.quantity),
        _csvCell(it.unit),
        it.reorderLevel != null ? formatQty(it.reorderLevel!) : '',
        it.costPerUnit.toStringAsFixed(2),
        it.totalValuation.toStringAsFixed(2),
        status,
      ].join(','));
    }
    return lines.join('\n');
  }
}
