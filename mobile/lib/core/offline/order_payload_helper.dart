import '../../features/pos/models/pos_models.dart';

/// Shared formatter & parser bridging web `orders.items` (`string[]`) +
/// `orders.kitchen_items` (`Json`) + `kitchen_orders.table_number` schemas.
class OrderPayloadHelper {
  static List<String> formatOrderItemStrings(List<CartItem> items) {
    return items.map((i) {
      final base = '${i.quantity}x ${i.name} @₹${i.unitPrice.toStringAsFixed(0)}';
      if (i.notes.trim().isNotEmpty) {
        return '$base (${i.notes.trim()})';
      }
      return base;
    }).toList();
  }

  static List<Map<String, dynamic>> buildKitchenItemsJson(List<CartItem> items) {
    return items
        .map((i) => {
              'id': i.menuItemId,
              'menuItemId': i.menuItemId,
              'name': i.name,
              'quantity': i.quantity,
              'price': i.unitPrice,
              'notes': i.notes,
              'printed_qty': i.quantity,
            })
        .toList();
  }

  /// Extracts a normalized table number (e.g. "Table Stone 2" -> "Stone 2").
  static String? extractTableNumber(String? customerOrTable) {
    if (customerOrTable == null) return null;
    final trimmed = customerOrTable.trim();
    if (trimmed.isEmpty) return null;
    final upper = trimmed.toUpperCase();
    if (upper == 'TAKEAWAY' || upper == 'DELIVERY' || upper == 'NC' || upper == 'POS') {
      return null;
    }
    if (upper.startsWith('TABLE ')) {
      return trimmed.substring(6).trim();
    }
    return trimmed;
  }

  /// Parses structured items from `kitchen_items`, `order_items`, or formatted `items` strings.
  static List<Map<String, dynamic>> parseOrderItems(Map<String, dynamic> order) {
    final structured = order['kitchen_items'] ?? order['order_items'];
    if (structured is List && structured.isNotEmpty) {
      return structured.map<Map<String, dynamic>>((entry) {
        if (entry is Map) {
          return {
            'id': entry['id'] ?? entry['menuItemId'] ?? '',
            'name': entry['name'] ?? entry['item_name'] ?? 'Item',
            'quantity': (entry['quantity'] as num?)?.toInt() ??
                int.tryParse(entry['quantity']?.toString() ?? '1') ??
                1,
            'price': (entry['price'] as num?)?.toDouble() ??
                (entry['unit_price'] as num?)?.toDouble() ??
                0.0,
            'notes': entry['notes'] is List
                ? (entry['notes'] as List).join(', ')
                : (entry['notes']?.toString() ?? ''),
          };
        }
        return _parseItemString(entry.toString());
      }).toList();
    }

    final rawItems = order['items'];
    if (rawItems is List && rawItems.isNotEmpty) {
      return rawItems.map<Map<String, dynamic>>((entry) {
        if (entry is Map) {
          return {
            'id': entry['id'] ?? entry['menuItemId'] ?? '',
            'name': entry['name'] ?? entry['item_name'] ?? 'Item',
            'quantity': (entry['quantity'] as num?)?.toInt() ??
                int.tryParse(entry['quantity']?.toString() ?? '1') ??
                1,
            'price': (entry['price'] as num?)?.toDouble() ??
                (entry['unit_price'] as num?)?.toDouble() ??
                0.0,
            'notes': entry['notes']?.toString() ?? '',
          };
        }
        return _parseItemString(entry.toString());
      }).toList();
    }

    return const [];
  }

  static Map<String, dynamic> _parseItemString(String raw) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d+)\s*x\s+(.+?)(?:\s+@₹?([\d.]+))?(?:\s+\((.+)\))?$')
        .firstMatch(trimmed);
    if (match != null) {
      return {
        'id': '',
        'name': match.group(2)?.trim() ?? trimmed,
        'quantity': int.tryParse(match.group(1) ?? '1') ?? 1,
        'price': double.tryParse(match.group(3) ?? '0') ?? 0.0,
        'notes': match.group(4)?.trim() ?? '',
      };
    }
    return {'id': '', 'name': trimmed, 'quantity': 1, 'price': 0.0, 'notes': ''};
  }

  static String resolveOrderLocation(Map<String, dynamic> order) {
    final tName = order['table_name']?.toString().trim();
    if (tName != null && tName.isNotEmpty) return tName;
    final tNum = order['table_number']?.toString().trim();
    if (tNum != null && tNum.isNotEmpty) return 'Table $tNum';
    final src = order['source']?.toString().trim();
    if (src != null && src.isNotEmpty) return src;
    final type = (order['order_type'] ?? '').toString().toLowerCase();
    if (type == 'takeaway') return 'Takeaway';
    if (type == 'delivery') return 'Delivery';
    return 'Counter / POS';
  }
}
