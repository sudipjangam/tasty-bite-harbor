import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/services/whatsapp_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart'
    show GstRegistrationMode, getDocumentTitle, isMeaningfulGstin;
import '../../pos/models/pos_models.dart';
import '../../pos/presentation/payment_dialog.dart';
import '../../pos/presentation/widgets/qsr_bill_preview_dialog.dart';

/// Parsed order line item preserving rich metadata from `kitchen_items` JSONB
/// as well as legacy `orders.items` string arrays.
class OrderParsedItem {
  final String id;
  final String menuItemId;
  final String name;
  final double quantity;
  final double unitPrice;
  final double? originalPrice;
  final double? customPrice;
  final bool isComplimentary;
  final bool isHalf;
  final String priority;
  final bool isCustom;
  final List<MenuItemModifier> modifiers;
  final String notes;

  const OrderParsedItem({
    required this.id,
    required this.menuItemId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.originalPrice,
    this.customPrice,
    this.isComplimentary = false,
    this.isHalf = false,
    this.priority = 'normal',
    this.isCustom = false,
    this.modifiers = const [],
    this.notes = '',
  });

  double get modifiersTotal =>
      modifiers.fold(0.0, (sum, mod) => sum + mod.price);

  double get effectiveUnitPrice =>
      isComplimentary ? 0.0 : (customPrice ?? unitPrice);

  double get lineTotal =>
      isComplimentary ? 0.0 : ((customPrice ?? unitPrice) + modifiersTotal) * quantity;

  String? get modifiersSummary {
    if (modifiers.isEmpty) return null;
    return modifiers
        .map((m) => m.price > 0
            ? '${m.name} (+${m.price.toStringAsFixed(m.price == m.price.roundToDouble() ? 0 : 2)})'
            : m.name)
        .join(', ');
  }

  Map<String, dynamic> toReceiptMap() {
    final noteParts = <String>[];
    if (isHalf && !name.toLowerCase().contains('half')) {
      noteParts.add('Half');
    }
    final modSummary = modifiersSummary;
    if (modSummary != null && modSummary.isNotEmpty) {
      noteParts.add(modSummary);
    }
    if (notes.trim().isNotEmpty) {
      noteParts.add(notes.trim());
    }

    return {
      'id': id,
      'menuItemId': menuItemId,
      'name': name,
      'qty': quantity,
      'quantity': quantity,
      'rate': effectiveUnitPrice + modifiersTotal,
      'price': effectiveUnitPrice + modifiersTotal,
      'custom_price': customPrice != null ? customPrice! + modifiersTotal : null,
      'amount': lineTotal,
      'is_complimentary': isComplimentary,
      'is_half': isHalf,
      'notes': noteParts.join(' · '),
    };
  }
}

double _toDouble(dynamic value, [double fallback = 0.0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim()) ?? fallback;
}

double? _toNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim());
}

bool _toBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final s = value?.toString().trim().toLowerCase();
  return s == 'true' || s == '1' || s == 'yes';
}

String _normalizeTablePrefix(String raw) {
  var cleaned = raw.trim();
  while (RegExp(r'^table\s+table\s+', caseSensitive: false).hasMatch(cleaned)) {
    cleaned = cleaned.replaceFirst(RegExp(r'^table\s+', caseSensitive: false), '');
  }
  return cleaned.trim();
}

/// Resolves human-friendly location/target label from an order row without
/// producing duplicate `"Table Table X"` prefixes.
String resolveOrderLocation(Map<String, dynamic> order) {
  final entityName = order['entity_name']?.toString().trim();
  if (entityName != null && entityName.isNotEmpty) {
    return _normalizeTablePrefix(entityName);
  }

  final tableName = order['table_name']?.toString().trim();
  if (tableName != null && tableName.isNotEmpty) {
    return _normalizeTablePrefix(tableName);
  }

  final tableNumber = order['table_number']?.toString().trim();
  if (tableNumber != null && tableNumber.isNotEmpty) {
    final normalized = _normalizeTablePrefix(tableNumber);
    if (RegExp(r'^table\s+', caseSensitive: false).hasMatch(normalized)) {
      return normalized;
    }
    return 'Table $normalized';
  }

  final customerName = order['customer_name']?.toString().trim();
  if (customerName != null && customerName.isNotEmpty) {
    return _normalizeTablePrefix(customerName);
  }

  final orderType = (order['order_type'] ?? '').toString().trim().toLowerCase();
  if (orderType == 'takeaway' || orderType == 'take_away') return 'Takeaway';
  if (orderType == 'delivery') return 'Delivery';
  if (orderType == 'non-chargeable' || orderType == 'nc') return 'NC Order';

  final source = order['source']?.toString().trim();
  if (source != null && source.isNotEmpty) return orderSourceLabel(source);

  return 'Counter / POS';
}

/// Display label for order source channel (`pos`, `qr`, `swiggy`, etc.).
String orderSourceLabel(String? source) {
  final key = (source ?? '').trim().toLowerCase();
  switch (key) {
    case '':
    case 'pos':
    case 'qsr':
      return 'POS';
    case 'quickserve':
    case 'quick_serve':
      return 'QuickServe';
    case 'qr':
    case 'nfc':
    case 'qr_order':
      return 'QR Order';
    case 'table':
    case 'dine_in':
    case 'dine-in':
      return 'Table';
    case 'takeaway':
    case 'take_away':
    case 'take-away':
      return 'Takeaway';
    case 'delivery':
      return 'Delivery';
    case 'room_service':
    case 'room-service':
    case 'room':
      return 'Room Service';
    case 'swiggy':
      return 'Swiggy';
    case 'zomato':
      return 'Zomato';
    case 'magicpin':
      return 'Magicpin';
    case 'urbanpiper':
      return 'UrbanPiper';
    case 'manual':
      return 'Manual';
    case 'nc':
    case 'non-chargeable':
    case 'non_chargeable':
      return 'NC';
    default:
      final words = key.replaceAll('_', ' ').replaceAll('-', ' ').split(' ');
      return words
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
  }
}

/// Display label for order status matching web Orders Management terminology.
String orderStatusLabel(String? status) {
  final key = (status ?? '').trim().toLowerCase();
  switch (key) {
    case 'pending_approval':
      return 'QR Pending';
    case 'pending':
    case 'new':
      return 'New';
    case 'confirmed':
      return 'Confirmed';
    case 'preparing':
    case 'cooking':
      return 'Preparing';
    case 'ready':
      return 'Ready';
    case 'served':
      return 'Served';
    case 'completed':
      return 'Completed';
    case 'held':
      return 'Held';
    case 'cancelled':
    case 'canceled':
      return 'Cancelled';
    case 'nc':
    case 'non-chargeable':
    case 'non_chargeable':
      return 'NC';
    default:
      if (key.isEmpty) return 'New';
      return '${key[0].toUpperCase()}${key.substring(1).replaceAll('_', ' ')}';
  }
}

/// Semantic badge color for order status (1:1 web parity).
Color orderStatusColor(String? status) {
  final key = (status ?? '').trim().toLowerCase();
  switch (key) {
    case 'pending_approval':
      return const Color(0xFF7C3AED); // Purple / Indigo
    case 'pending':
    case 'new':
      return const Color(0xFFF59E0B); // Amber
    case 'confirmed':
      return const Color(0xFF6366F1); // Indigo
    case 'preparing':
    case 'cooking':
      return const Color(0xFF2563EB); // Blue
    case 'ready':
      return const Color(0xFF10B981); // Emerald
    case 'served':
      return const Color(0xFF0D9488); // Teal
    case 'completed':
      return const Color(0xFF059669); // Deep Emerald
    case 'held':
      return const Color(0xFF8B5CF6); // Violet
    case 'cancelled':
    case 'canceled':
      return const Color(0xFFEF4444); // Red
    case 'nc':
    case 'non-chargeable':
    case 'non_chargeable':
      return const Color(0xFFF97316); // Orange
    default:
      return const Color(0xFF64748B); // Slate
  }
}

final RegExp _orderItemStringRegex =
    RegExp(r'^(\d+)\s*x\s+(.+?)(?:\s+@₹?(\d+(?:\.\d+)?))?$');

final RegExp _trailingNoteRegex = RegExp(r'^(.+?)\s+\(([^()]+)\)$');

OrderParsedItem _parseItemString(String raw, int index) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return OrderParsedItem(
      id: 'item_$index',
      menuItemId: '',
      name: 'Item',
      quantity: 1,
      unitPrice: 0.0,
    );
  }

  // Peel optional trailing "(note)" before running the web-parity regex.
  String working = trimmed;
  String note = '';
  final noteMatch = _trailingNoteRegex.firstMatch(working);
  if (noteMatch != null &&
      RegExp(r'^\d+\s*x\s+.+@').hasMatch(noteMatch.group(1) ?? '')) {
    working = noteMatch.group(1)!.trim();
    note = noteMatch.group(2)?.trim() ?? '';
  }

  final match = _orderItemStringRegex.firstMatch(working);
  if (match != null) {
    final qty = double.tryParse(match.group(1) ?? '1') ?? 1.0;
    var name = (match.group(2) ?? working).trim();
    final price = double.tryParse(match.group(3) ?? '0') ?? 0.0;

    // Extract trailing "(note)" if there was no "@price" token.
    if (note.isEmpty) {
      final innerNote = _trailingNoteRegex.firstMatch(name);
      if (innerNote != null) {
        final candidate = innerNote.group(2)?.trim().toLowerCase() ?? '';
        // Preserve portion suffixes like "(Half)" / "(Full)" in item name.
        if (candidate != 'half' && candidate != 'full' && candidate != 'large' && candidate != 'small' && candidate != 'regular') {
          name = innerNote.group(1)!.trim();
          note = innerNote.group(2)!.trim();
        }
      }
    }

    final lowerName = name.toLowerCase();
    final isComp = lowerName.contains('[comp]') || lowerName.contains('(comp)');
    final isHalf = lowerName.contains('(half)') || lowerName.contains('[half]');

    return OrderParsedItem(
      id: 'item_$index',
      menuItemId: '',
      name: name,
      quantity: qty > 0 ? qty : 1.0,
      unitPrice: isComp ? 0.0 : price,
      isComplimentary: isComp,
      isHalf: isHalf,
      notes: note,
    );
  }

  final lower = trimmed.toLowerCase();
  return OrderParsedItem(
    id: 'item_$index',
    menuItemId: '',
    name: trimmed,
    quantity: 1.0,
    unitPrice: 0.0,
    isComplimentary: lower.contains('[comp]'),
    isHalf: lower.contains('(half)'),
  );
}

List<MenuItemModifier> _parseModifiers(dynamic rawMods) {
  if (rawMods == null) return const [];
  dynamic decoded = rawMods;
  if (decoded is String) {
    final s = decoded.trim();
    if (s.isEmpty) return const [];
    try {
      decoded = jsonDecode(s);
    } catch (_) {
      return [MenuItemModifier(id: s, name: s, price: 0.0)];
    }
  }
  if (decoded is! List) return const [];
  final result = <MenuItemModifier>[];
  for (var i = 0; i < decoded.length; i++) {
    final entry = decoded[i];
    if (entry is Map) {
      final name = (entry['name'] ?? entry['label'] ?? entry['title'] ?? '')
          .toString()
          .trim();
      if (name.isEmpty) continue;
      result.add(MenuItemModifier(
        id: (entry['id'] ?? 'mod_$i').toString(),
        name: name,
        price: _toDouble(entry['price'] ?? entry['amount']),
      ));
    } else if (entry != null && entry.toString().trim().isNotEmpty) {
      final s = entry.toString().trim();
      result.add(MenuItemModifier(id: 'mod_$i', name: s, price: 0.0));
    }
  }
  return result;
}

OrderParsedItem _parseItemMap(Map<dynamic, dynamic> entry, int index) {
  final rawId = (entry['id'] ?? entry['line_id'] ?? '').toString().trim();
  final rawMenuItemId = (entry['menuItemId'] ??
          entry['menu_item_id'] ??
          entry['item_id'] ??
          rawId)
      .toString()
      .trim();
  final name = (entry['name'] ?? entry['item_name'] ?? 'Item').toString().trim();
  final qty = _toDouble(entry['quantity'] ?? entry['qty'], 1.0);
  final unitPrice = _toDouble(
    entry['price'] ?? entry['unit_price'] ?? entry['unitPrice'] ?? entry['rate'],
  );
  final originalPrice =
      _toNullableDouble(entry['originalPrice'] ?? entry['original_price']);
  final customPrice =
      _toNullableDouble(entry['customPrice'] ?? entry['custom_price']);
  final isComp = _toBool(
    entry['isComplimentary'] ??
        entry['is_complimentary'] ??
        entry['complimentary'] ??
        entry['comp'],
  );
  final isHalf = _toBool(
    entry['isHalf'] ?? entry['is_half'] ?? entry['half'],
  ) ||
      name.toLowerCase().contains('(half)');
  final priority = (entry['priority'] ?? 'normal').toString().trim().toLowerCase();
  final isCustom = _toBool(entry['isCustom'] ?? entry['is_custom']);
  final modifiers = _parseModifiers(
    entry['selectedModifiers'] ?? entry['selected_modifiers'] ?? entry['modifiers'],
  );

  final rawNotes = entry['notes'] ?? entry['note'] ?? entry['special_instructions'];
  String notes = '';
  if (rawNotes is List) {
    notes = rawNotes
        .map((e) => e?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .join(', ');
  } else if (rawNotes != null) {
    notes = rawNotes.toString().trim();
  }

  return OrderParsedItem(
    id: rawId.isNotEmpty ? rawId : 'item_$index',
    menuItemId: rawMenuItemId,
    name: name.isNotEmpty ? name : 'Item',
    quantity: qty > 0 ? qty : 1.0,
    unitPrice: unitPrice,
    originalPrice: originalPrice,
    customPrice: customPrice,
    isComplimentary: isComp,
    isHalf: isHalf,
    priority: priority.isNotEmpty ? priority : 'normal',
    isCustom: isCustom,
    modifiers: modifiers,
    notes: notes,
  );
}

/// Parses order line items from `kitchen_items` / `order_items` JSONB arrays
/// with fallback to `orders.items` (`string[]` or JSON list).
List<OrderParsedItem> parseOrderItems(Map<String, dynamic> order) {
  dynamic structured = order['kitchen_items'] ?? order['order_items'];
  if (structured is String && structured.trim().isNotEmpty) {
    try {
      structured = jsonDecode(structured);
    } catch (_) {
      structured = null;
    }
  }

  if (structured is List && structured.isNotEmpty) {
    return [
      for (var i = 0; i < structured.length; i++)
        if (structured[i] is Map)
          _parseItemMap(structured[i] as Map<dynamic, dynamic>, i)
        else
          _parseItemString(structured[i].toString(), i),
    ];
  }

  dynamic rawItems = order['items'];
  if (rawItems is String && rawItems.trim().isNotEmpty) {
    final trimmed = rawItems.trim();
    if (trimmed.startsWith('[')) {
      try {
        rawItems = jsonDecode(trimmed);
      } catch (_) {
        rawItems = [trimmed];
      }
    } else {
      rawItems = trimmed.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
  }

  if (rawItems is List && rawItems.isNotEmpty) {
    return [
      for (var i = 0; i < rawItems.length; i++)
        if (rawItems[i] is Map)
          _parseItemMap(rawItems[i] as Map<dynamic, dynamic>, i)
        else
          _parseItemString(rawItems[i].toString(), i),
    ];
  }

  return const [];
}

/// Converts parsed order items into [BillPreviewLineItem] list for [QsrBillPreviewDialog].
List<BillPreviewLineItem> toBillPreviewItems(List<OrderParsedItem> items) {
  return items
      .map(
        (item) => BillPreviewLineItem(
          name: item.isHalf && !item.name.toLowerCase().contains('half')
              ? '${item.name} (Half)'
              : item.name,
          quantity: item.quantity,
          unitPrice: item.effectiveUnitPrice + item.modifiersTotal,
          lineTotalOverride: item.lineTotal,
          isComplimentary: item.isComplimentary,
          modifiersSummary: item.modifiersSummary,
          note: item.notes.isNotEmpty ? item.notes : null,
        ),
      )
      .toList();
}

/// Converts parsed order items into [CartItem] list for [PaymentDialog].
List<CartItem> toCartItems(List<OrderParsedItem> items) {
  return [
    for (var i = 0; i < items.length; i++)
      CartItem(
        id: items[i].id.isNotEmpty ? items[i].id : 'order_item_$i',
        menuItemId: items[i].menuItemId.isNotEmpty
            ? items[i].menuItemId
            : (items[i].id.isNotEmpty ? items[i].id : 'order_item_$i'),
        name: items[i].name,
        price: items[i].unitPrice,
        quantity: items[i].quantity.round().clamp(1, 9999),
        selectedModifiers: items[i].modifiers,
        notes: items[i].notes,
        originalPrice: items[i].originalPrice,
        customPrice: items[i].customPrice,
        isComplimentary: items[i].isComplimentary,
        isHalf: items[i].isHalf,
        priority: items[i].priority,
        isCustom: items[i].isCustom,
      ),
  ];
}

String _normalizeOrderMode(Map<String, dynamic> order) {
  final rawType = (order['order_type'] ?? '').toString().trim().toLowerCase();
  if (rawType == 'non-chargeable' || rawType == 'non_chargeable' || rawType == 'nc') {
    return 'nc';
  }
  if (rawType == 'takeaway' || rawType == 'take_away' || rawType == 'take-away') {
    return 'takeaway';
  }
  if (rawType == 'delivery') {
    return 'delivery';
  }
  if (rawType == 'dine_in' || rawType == 'dine-in' || rawType == 'dinein') {
    return 'dine_in';
  }
  final tableId = order['table_id']?.toString().trim() ?? '';
  final tableNum = order['table_number']?.toString().trim() ?? '';
  final entity = (order['entity_name'] ?? order['table_name'] ?? '')
      .toString()
      .trim()
      .toLowerCase();
  if (tableId.isNotEmpty || tableNum.isNotEmpty || entity.startsWith('table')) {
    return 'dine_in';
  }
  return 'takeaway';
}

/// Opens [QsrBillPreviewDialog] (matching Web Bill Preview) wired to
/// [ThermalPrinterService.buildReceiptBytes] and [WhatsAppBillService.sendOrderBill].
///
/// When user taps `Choose Payment Method →`, opens [PaymentDialog.show] with
/// all real order identifiers and amounts (`existingOrderId`, `restaurantId`,
/// `orderMode`, `tableId`, `tableName`, `initialCustomerName`,
/// `initialCustomerMobile`, `subtotal`, `discount`, `tax`, `total`, `items`,
/// `onEditItems`, `useCheckoutService: true`) and guards
/// `details['settledByService'] == true` so callers never double-write.
Future<void> openBillPreviewAndSettle(
  BuildContext context, {
  required Map<String, dynamic> order,
  String? restaurantName,
  String currencySymbol = '₹',
  VoidCallback? onSettled,
  VoidCallback? onEditRequested,
}) async {
  final access = AccessController();
  final resolvedRestaurantName = (restaurantName != null &&
          restaurantName.trim().isNotEmpty)
      ? restaurantName.trim()
      : ((access.restaurantName != null && access.restaurantName!.trim().isNotEmpty)
          ? access.restaurantName!.trim()
          : 'Restaurant');
  final resolvedRestaurantId =
      (order['restaurant_id']?.toString().trim().isNotEmpty == true)
          ? order['restaurant_id'].toString().trim()
          : access.restaurantId;

  final parsedItems = parseOrderItems(order);
  final previewItems = toBillPreviewItems(parsedItems);
  final cartItems = toCartItems(parsedItems);

  final total = _toDouble(order['total'] ?? order['total_amount']);
  final promoDiscount = _toDouble(
    order['promo_discount_amount'] ?? order['promotion_discount'],
  );
  final manualDiscount = _toDouble(order['manual_discount_amount']);
  final loyaltyDiscount = _toDouble(order['loyalty_discount_amount']);
  final discount = _toDouble(order['discount_amount'] ?? order['discount']);
  final effectiveDiscount = discount > 0
      ? discount
      : (promoDiscount + manualDiscount + loyaltyDiscount);
  final rawTaxField = order['tax_amount'] ?? order['tax'] ?? order['gst_amount'];
  final hasExplicitZeroTax = rawTaxField != null &&
      (rawTaxField is num
          ? rawTaxField.toDouble() == 0
          : double.tryParse(rawTaxField.toString().trim()) == 0);
  final rawTax = _toDouble(rawTaxField);
  final rawSavedReg =
      (order['gst_registration_type'] ?? '').toString().trim().toLowerCase();
  final hasSavedReg = rawSavedReg == 'none' ||
      rawSavedReg == 'composition' ||
      rawSavedReg == 'regular';
  final rawBuyerGstin = order['buyer_gstin']?.toString().trim() ?? '';
  final orderStatus = (order['status'] ?? '').toString().trim().toLowerCase();
  final paymentStatus =
      (order['payment_status'] ?? '').toString().trim().toLowerCase();
  final isHistorical = orderStatus == 'completed' ||
      orderStatus == 'cancelled' ||
      orderStatus == 'nc' ||
      paymentStatus == 'paid' ||
      paymentStatus == 'refunded';
  final GstRegistrationMode gstMode;
  if (hasSavedReg) {
    gstMode = GstRegistrationMode.fromDb(rawSavedReg);
  } else if (rawTax > 0 || rawBuyerGstin.isNotEmpty) {
    gstMode = GstRegistrationMode.regular;
  } else if (isHistorical) {
    gstMode = GstRegistrationMode.none;
  } else {
    gstMode = GstRegistrationMode.fromDb(
      access.gstRegistrationType,
      gstin: access.restaurantGstin,
    );
  }
  final isRegularGst = gstMode == GstRegistrationMode.regular;
  final tax = isRegularGst ? rawTax : 0.0;
  final rawSubtotalForGst = _toDouble(order['subtotal']);
  final tipForGst = _toDouble(order['tip_amount'] ?? order['tip']);
  final roundOffForGst = _toDouble(order['round_off_amount'] ?? order['round_off']);
  final savedRateRaw = order['gst_rate'];
  final savedGstRate = savedRateRaw is num
      ? savedRateRaw.toDouble()
      : double.tryParse(savedRateRaw?.toString() ?? '');
  double? inferredLegacyRate;
  if (isRegularGst && rawTax > 0 && (savedGstRate == null || savedGstRate <= 0)) {
    final taxableBase = (total - rawTax - tipForGst - roundOffForGst);
    if (taxableBase > 0) {
      final rawPct = (rawTax / taxableBase) * 100.0;
      double? snapped;
      for (final slab in const [5.0, 12.0, 18.0, 28.0]) {
        if ((rawPct - slab).abs() <= 0.25) {
          snapped = slab;
          break;
        }
      }
      inferredLegacyRate = snapped ?? ((rawPct * 100).roundToDouble() / 100.0);
    }
  }
  final effectiveGstRate = !isRegularGst
      ? null
      : (hasExplicitZeroTax
          ? 0.0
          : (savedGstRate != null && savedGstRate > 0
              ? savedGstRate
              : (inferredLegacyRate ??
                  ((hasSavedReg || isHistorical)
                      ? null
                      : (access.defaultGstRate > 0 ? access.defaultGstRate : null)))));
  final savedPricesIncludeTax = order['prices_include_tax'];
  final effectivePricesIncludeTax = savedPricesIncludeTax is bool
      ? savedPricesIncludeTax
      : (isRegularGst && rawTax > 0 && rawSubtotalForGst > 0
          ? ((rawSubtotalForGst - effectiveDiscount) - (total - tipForGst - roundOffForGst)).abs() < 0.05
          : ((hasSavedReg || isHistorical) ? null : access.pricesIncludeTax));
  final gstLabel = isRegularGst && effectiveGstRate != null
      ? 'GST (${effectiveGstRate == effectiveGstRate.roundToDouble() ? effectiveGstRate.toInt() : effectiveGstRate.toStringAsFixed(1)}%${effectivePricesIncludeTax == true ? ' incl.' : ''})'
      : 'GST';
  final docTitle = getDocumentTitle(gstMode);
  final visibleRestaurantGstin = gstMode != GstRegistrationMode.none &&
          isMeaningfulGstin(access.restaurantGstin)
      ? access.restaurantGstin
      : null;
  final buyerGstin =
      isRegularGst && rawBuyerGstin.isNotEmpty ? rawBuyerGstin : null;
  final tip = _toDouble(order['tip_amount'] ?? order['tip']);
  final roundOff = _toDouble(order['round_off_amount'] ?? order['round_off']);
  final manualDiscountPct = _toDouble(order['discount_percentage']);
  final loyaltyPointsRedeemed =
      _toDouble(order['loyalty_points_redeemed']).round();

  final rawSubtotal = _toDouble(order['subtotal']);
  final itemsSubtotal =
      parsedItems.fold(0.0, (sum, item) => sum + item.lineTotal);
  final subtotal = rawSubtotal > 0
      ? rawSubtotal
      : (itemsSubtotal > 0
          ? itemsSubtotal
          : (total + effectiveDiscount - tax - tip - roundOff)
              .clamp(0.0, double.infinity));

  final existingOrderId = order['id']?.toString().trim();
  final existingKitchenOrderId = order['kitchen_order_id']?.toString().trim();
  final orderNumber =
      (order['order_number']?.toString().trim().isNotEmpty == true)
          ? order['order_number'].toString().trim()
          : ((existingOrderId != null && existingOrderId.length > 8)
              ? existingOrderId.substring(0, 8)
              : (existingOrderId ?? ''));

  final locationLabel = resolveOrderLocation(order);
  final orderMode = _normalizeOrderMode(order);
  final tableId = order['table_id']?.toString().trim();
  final rawTableName = (order['table_name'] ?? order['table_number'] ?? order['entity_name'])
      ?.toString()
      .trim();
  final tableName = (orderMode == 'dine_in' && rawTableName != null && rawTableName.isNotEmpty)
      ? _normalizeTablePrefix(rawTableName)
      : null;

  var currentCustomerName = order['customer_name']?.toString().trim() ?? '';
  var currentCustomerMobile = (order['customer_phone'] ?? order['customer_mobile'])
          ?.toString()
          .trim() ??
      '';

  final orderDate = DateTime.tryParse(order['created_at']?.toString() ?? '');
  final resolvedManualFlat =
      manualDiscountPct > 0 ? 0.0 : (manualDiscount > 0 ? manualDiscount : (effectiveDiscount - promoDiscount - loyaltyDiscount).clamp(0.0, double.infinity));

  await QsrBillPreviewDialog.show<void>(
    context,
    items: previewItems,
    subtotal: subtotal,
    total: total,
    restaurantName: resolvedRestaurantName,
    tableOrCustomer: locationLabel,
    currencySymbol: currencySymbol,
    promotionDiscountAmount: promoDiscount,
    promoLabel: order['promo_code']?.toString(),
    manualDiscountAmount:
        manualDiscount > 0 ? manualDiscount : (effectiveDiscount - promoDiscount - loyaltyDiscount).clamp(0.0, double.infinity),
    manualDiscountPercent: manualDiscountPct > 0 ? manualDiscountPct : null,
    loyaltyDiscountAmount: loyaltyDiscount,
    gstAmount: tax,
    gstLabel: gstLabel,
    tipAmount: tip,
    roundOffAmount: roundOff,
    initialCustomerMobile: currentCustomerMobile,
    initialCustomerName: currentCustomerName,
    closeOnProceed: true,
    onCustomerChanged: (mobile, name) {
      currentCustomerMobile = mobile;
      currentCustomerName = name;
    },
    onPrint: () async {
      try {
        final service = ThermalPrinterService();
        final bytes = service.buildReceiptBytes(
          restaurantName: resolvedRestaurantName,
          restaurantAddress: access.restaurantAddress,
          restaurantPhone: access.restaurantPhone,
          restaurantGstin: visibleRestaurantGstin,
          documentTitle: docTitle,
          gstRegistrationType: gstMode.dbValue,
          buyerGstin: (buyerGstin != null && buyerGstin.isNotEmpty)
              ? buyerGstin
              : null,
          gstRate: effectiveGstRate,
          orderNumber: orderNumber,
          tableName: tableName ?? locationLabel,
          customerName: currentCustomerName.isNotEmpty
              ? currentCustomerName
              : order['customer_name']?.toString(),
          customerMobile:
              currentCustomerMobile.isNotEmpty ? currentCustomerMobile : null,
          serverName: access.serverName ?? 'Staff',
          orderDate: orderDate,
          items: parsedItems.map((i) => i.toReceiptMap()).toList(),
          subtotal: subtotal,
          discount: effectiveDiscount,
          promoDiscount: promoDiscount,
          manualDiscount: manualDiscount,
          loyaltyDiscount: loyaltyDiscount,
          tax: tax,
          cgst: isRegularGst ? tax / 2.0 : 0.0,
          sgst: isRegularGst ? tax / 2.0 : 0.0,
          tipAmount: tip,
          roundOff: roundOff,
          paymentMethod: order['payment_method']?.toString(),
          total: total,
          upiId: access.restaurantUpiVpa,
        );

        final messenger = ScaffoldMessenger.of(context);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Sending receipt to printer...'),
              duration: Duration(seconds: 2),
            ),
          );
        service.printBufferBackground(
          bytes: bytes,
          onDone: (ok) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Receipt sent to printer! ✓'
                        : 'Printer unreachable. Check Bluetooth or LAN.',
                  ),
                  backgroundColor:
                      ok ? AppColors.available : AppColors.destructive,
                ),
              );
          },
        );
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Print error: $e'),
            backgroundColor: AppColors.destructive,
          ),
        );
      }
    },
    onSendWhatsApp: (mobile, name) async {
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Sending bill on WhatsApp...'),
            duration: Duration(seconds: 2),
          ),
        );
      try {
        final ok = await WhatsAppBillService.sendOrderBill(
          phone: mobile,
          total: total,
          customerName: name.isNotEmpty ? name : currentCustomerName,
          orderId: existingOrderId,
        );
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                ok
                    ? 'Bill sent on WhatsApp ✓'
                    : 'Could not send WhatsApp bill. Check connection or number.',
              ),
              backgroundColor: ok ? AppColors.available : AppColors.destructive,
            ),
          );
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('WhatsApp send failed: $e'),
              backgroundColor: AppColors.destructive,
            ),
          );
      }
    },
    onProceedToPayment: () {
      if (!context.mounted) return;
      PaymentDialog.show(
        context,
        total: total,
        subtotal: subtotal,
        tax: tax,
        discount: effectiveDiscount,
        items: cartItems,
        customerOrTable: locationLabel,
        restaurantId: resolvedRestaurantId,
        orderMode: orderMode,
        tableId: (tableId != null && tableId.isNotEmpty) ? tableId : null,
        tableName: tableName,
        existingOrderId: (existingOrderId != null && existingOrderId.isNotEmpty)
            ? existingOrderId
            : null,
        existingKitchenOrderId:
            (existingKitchenOrderId != null && existingKitchenOrderId.isNotEmpty)
                ? existingKitchenOrderId
                : null,
        initialCustomerName:
            currentCustomerName.isNotEmpty ? currentCustomerName : null,
        initialCustomerMobile:
            currentCustomerMobile.isNotEmpty ? currentCustomerMobile : null,
        initialNcReason: order['nc_reason']?.toString(),
        initialPromoCode: order['promo_code']?.toString(),
        initialPromoId: order['promo_id']?.toString(),
        initialPromoDiscount: promoDiscount,
        initialManualDiscountPct: manualDiscountPct,
        initialManualDiscountFlat: resolvedManualFlat,
        initialLoyaltyPointsRedeemed: loyaltyPointsRedeemed,
        initialLoyaltyDiscount: loyaltyDiscount,
        initialTipAmount: tip,
        gstPercent: effectiveGstRate ?? (isRegularGst && rawTax > 0 ? null : 0.0),
        isTaxInclusive: effectivePricesIncludeTax,
        gstRegistrationType: gstMode.dbValue,
        initialBuyerGstin: (buyerGstin != null && buyerGstin.isNotEmpty)
            ? buyerGstin
            : null,
        onEditItems: onEditRequested,
        useCheckoutService: true,
        onPaymentSuccess: (method, details) async {
          // Guard against double-writes: QsrOrderCheckoutService already
          // persisted orders, kitchen_orders, and pos_transactions when true.
          if (details['settledByService'] == true) {
            onSettled?.call();
            return;
          }

          if (existingOrderId != null && existingOrderId.isNotEmpty) {
            try {
              final nowIso = DateTime.now().toUtc().toIso8601String();
              await SupabaseConfig.client
                  .from('orders')
                  .update({
                    'status': 'completed',
                    'payment_status': 'paid',
                    'payment_method': method.name,
                    'updated_at': nowIso,
                  })
                  .eq('id', existingOrderId);
            } catch (e) {
              debugPrint('[OrdersBillActions] Fallback settlement update failed: $e');
            }
          }
          onSettled?.call();
        },
      );
    },
  );
}

/// Invokes `send-whatsapp-unified` with `templateName: 'payment_reminder'`
/// matching Web `OrderList.tsx`.
Future<bool> sendPayLaterReminder(Map<String, dynamic> order) async {
  final rawPhone =
      (order['customer_phone'] ?? order['customer_mobile'] ?? '').toString();
  final cleanedPhone = WhatsAppBillService.normalizePhone(rawPhone);
  if (cleanedPhone.length < 10) return false;
  if (!ConnectivityService().isOnline.value) return false;

  final access = AccessController();
  final restaurantId =
      (order['restaurant_id']?.toString().trim().isNotEmpty == true)
          ? order['restaurant_id'].toString().trim()
          : access.restaurantId;
  if (restaurantId == null || restaurantId.isEmpty) return false;

  final restaurantName =
      (access.restaurantName != null && access.restaurantName!.trim().isNotEmpty)
          ? access.restaurantName!.trim()
          : 'Restaurant';
  final customerName =
      (order['customer_name']?.toString().trim().isNotEmpty == true)
          ? order['customer_name'].toString().trim()
          : 'Valued Customer';
  final total = _toDouble(order['total'] ?? order['total_amount']);

  try {
    final res = await SupabaseConfig.client.functions.invoke(
      'send-whatsapp-unified',
      body: {
        'restaurantId': restaurantId,
        'phoneNumber': cleanedPhone,
        'customerName': customerName,
        'restaurantName': restaurantName,
        'templateName': 'payment_reminder',
        'amount': total,
        'variables': [
          customerName,
          restaurantName,
          '₹${total.toStringAsFixed(2)}',
        ],
      },
    );
    final data = res.data;
    if (data is Map) {
      return data['success'] != false;
    }
    return true;
  } catch (e) {
    debugPrint('[OrdersBillActions] sendPayLaterReminder failed: $e');
    return false;
  }
}

String _csvEscape(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

String _formatPaymentMethodExport(
  Map<String, dynamic> order,
  String currencySymbol,
) {
  final rawMethod = order['payment_method']?.toString().trim() ?? '';
  if (rawMethod.isEmpty) return '-';
  if (rawMethod.toLowerCase() == 'split' && order['split_payments'] != null) {
    try {
      final rawSplits = order['split_payments'];
      final decoded = rawSplits is String ? jsonDecode(rawSplits) : rawSplits;
      if (decoded is List && decoded.isNotEmpty) {
        final breakdown = decoded
            .whereType<Map>()
            .map((s) {
              final m = (s['method'] ?? '').toString().toUpperCase();
              final amt = _toDouble(s['amount']);
              final amtStr = amt == amt.roundToDouble()
                  ? amt.toInt().toString()
                  : amt.toStringAsFixed(2);
              return '$m: $currencySymbol$amtStr';
            })
            .join(', ');
        if (breakdown.isNotEmpty) return 'SPLIT ($breakdown)';
      }
    } catch (_) {
      // Fallback to plain method name below.
    }
  }
  return rawMethod.toUpperCase();
}

String _formatItemsSummaryForCsv(Map<String, dynamic> order) {
  final rawItems = order['items'];
  if (rawItems is List && rawItems.isNotEmpty && rawItems.every((e) => e is String)) {
    return rawItems.map((e) => e.toString()).join(', ');
  }
  final parsed = parseOrderItems(order);
  if (parsed.isEmpty) return '';
  return parsed.map((i) {
    final qtyStr = i.quantity == i.quantity.roundToDouble()
        ? i.quantity.toInt().toString()
        : i.quantity.toStringAsFixed(1);
    final priceStr = i.effectiveUnitPrice > 0
        ? ' @${i.effectiveUnitPrice.toStringAsFixed(0)}'
        : '';
    return '${qtyStr}x ${i.name}$priceStr';
  }).join(', ');
}

/// Builds web-parity CSV string for exported orders including split payment
/// expansion and trailing `SUMMARY` row.
String buildOrdersCsv(
  List<Map<String, dynamic>> orders, {
  String currencySymbol = '₹',
  String dateRangeLabel = '',
}) {
  final headers = [
    'Order ID',
    'Customer Name',
    'Source',
    'Items',
    'Total Amount ($currencySymbol)',
    'Discount ($currencySymbol)',
    'Payment Method',
    'Status',
    'Created Date',
    'Created Time',
  ];

  final dateFmt = DateFormat('yyyy-MM-dd');
  final timeFmt = DateFormat('hh:mm:ss a');

  double totalEarned = 0.0;
  double totalDiscount = 0.0;

  final buffer = StringBuffer();
  buffer.writeln(headers.map(_csvEscape).join(','));

  for (final order in orders) {
    final total = _toDouble(order['total'] ?? order['total_amount']);
    final discountAmt =
        _toDouble(order['discount_amount'] ?? order['discount']);
    final discountPct = _toDouble(order['discount_percentage']);
    totalEarned += total;
    totalDiscount += discountAmt;

    final createdAt = DateTime.tryParse(order['created_at']?.toString() ?? '')?.toLocal();
    final row = [
      order['id']?.toString() ?? '',
      order['customer_name']?.toString() ?? '',
      orderSourceLabel(order['source']?.toString()),
      _formatItemsSummaryForCsv(order),
      total.toStringAsFixed(2),
      discountAmt > 0
          ? '${discountAmt.toStringAsFixed(2)} (${discountPct.toStringAsFixed(discountPct == discountPct.roundToDouble() ? 0 : 1)}%)'
          : '-',
      _formatPaymentMethodExport(order, currencySymbol),
      order['status']?.toString() ?? '',
      createdAt != null ? dateFmt.format(createdAt) : '',
      createdAt != null ? timeFmt.format(createdAt) : '',
    ];
    buffer.writeln(row.map(_csvEscape).join(','));
  }

  // Blank separator row + SUMMARY row matching Web OrdersView export.
  buffer.writeln(List.filled(headers.length, '').join(','));
  final summaryRow = [
    'SUMMARY',
    'Total Orders: ${orders.length}',
    '',
    '',
    totalEarned.toStringAsFixed(2),
    totalDiscount.toStringAsFixed(2),
    '',
    '',
    dateRangeLabel,
    '',
  ];
  buffer.writeln(summaryRow.map(_csvEscape).join(','));

  return buffer.toString();
}

/// Generates web-parity CSV and copies it to clipboard with SnackBar feedback.
Future<bool> copyOrdersExportToClipboard(
  BuildContext context,
  List<Map<String, dynamic>> orders, {
  String currencySymbol = '₹',
  String dateRangeLabel = '',
}) async {
  if (orders.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No orders to export for the selected filters.'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
    return false;
  }

  try {
    final csv = buildOrdersCsv(
      orders,
      currencySymbol: currencySymbol,
      dateRangeLabel: dateRangeLabel,
    );
    await Clipboard.setData(ClipboardData(text: csv));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Exported ${orders.length} orders as CSV to clipboard ✓',
          ),
          backgroundColor: AppColors.available,
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
    return false;
  }
}
