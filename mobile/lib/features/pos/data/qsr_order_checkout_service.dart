import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/services/whatsapp_service.dart';
import '../models/pos_models.dart';

// ─── RESULT MODELS ──────────────────────────────────────────────────────

class CustomerLoyaltyProfile {
  final String id;
  final String name;
  final String phone;
  final int loyaltyPoints;
  final bool loyaltyEnrolled;
  final double totalSpent;
  final int visitCount;
  final String? loyaltyTierId;

  const CustomerLoyaltyProfile({
    required this.id,
    required this.name,
    required this.phone,
    this.loyaltyPoints = 0,
    this.loyaltyEnrolled = true,
    this.totalSpent = 0.0,
    this.visitCount = 0,
    this.loyaltyTierId,
  });

  factory CustomerLoyaltyProfile.fromJson(Map<String, dynamic> json) {
    return CustomerLoyaltyProfile(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      loyaltyPoints: (json['loyalty_points'] as num?)?.toInt() ?? 0,
      loyaltyEnrolled: json['loyalty_enrolled'] as bool? ?? true,
      totalSpent: (json['total_spent'] as num?)?.toDouble() ?? 0.0,
      visitCount: (json['visit_count'] as num?)?.toInt() ?? 0,
      loyaltyTierId: json['loyalty_tier_id']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'loyalty_points': loyaltyPoints,
        'loyalty_enrolled': loyaltyEnrolled,
        'total_spent': totalSpent,
        'visit_count': visitCount,
        if (loyaltyTierId != null) 'loyalty_tier_id': loyaltyTierId,
      };
}

class LoyaltyProgramConfig {
  final bool isEnabled;
  final double pointsPerAmount;
  final double spendThreshold;
  final double amountPerPoint;
  final double redemptionValuePerPoint;
  final double maxRedemptionPercentage;
  final int? freeOrderInterval;

  const LoyaltyProgramConfig({
    this.isEnabled = true,
    this.pointsPerAmount = 1.0,
    this.spendThreshold = 10.0,
    this.amountPerPoint = 1.0,
    this.redemptionValuePerPoint = 0.1,
    this.maxRedemptionPercentage = 100.0,
    this.freeOrderInterval,
  });

  /// Effective rupee value per redeemed loyalty point (prefers web `amount_per_point`).
  double get effectivePointValue {
    if (amountPerPoint > 0) return amountPerPoint;
    if (redemptionValuePerPoint > 0) return redemptionValuePerPoint;
    return 1.0;
  }

  factory LoyaltyProgramConfig.fromJson(Map<String, dynamic> json) {
    return LoyaltyProgramConfig(
      isEnabled: json['is_enabled'] as bool? ?? true,
      pointsPerAmount: (json['points_per_amount'] as num?)?.toDouble() ?? 1.0,
      spendThreshold: (json['spend_threshold'] as num?)?.toDouble() ?? 10.0,
      amountPerPoint: (json['amount_per_point'] as num?)?.toDouble() ?? 0.0,
      redemptionValuePerPoint:
          (json['redemption_value_per_point'] as num?)?.toDouble() ?? 0.1,
      maxRedemptionPercentage:
          (json['max_redemption_percentage'] as num?)?.toDouble() ?? 100.0,
      freeOrderInterval: (json['free_order_interval'] as num?)?.toInt(),
    );
  }
}

class CustomerLoyaltyLookupResult {
  final bool found;
  final CustomerLoyaltyProfile? customer;
  final LoyaltyProgramConfig? program;
  final bool isOffline;
  final String? error;

  const CustomerLoyaltyLookupResult({
    this.found = false,
    this.customer,
    this.program,
    this.isOffline = false,
    this.error,
  });

  /// Computes maximum redeemable points matching web `PaymentDialog.tsx`.
  int computeMaxRedeemablePoints(double eligibleAmount) {
    final cust = customer;
    final prog = program;
    if (cust == null || prog == null || !prog.isEnabled) return 0;
    if (cust.loyaltyPoints <= 0 || eligibleAmount <= 0) return 0;
    final maxPct = prog.maxRedemptionPercentage.clamp(0.0, 100.0);
    final maxRupees = math.min(eligibleAmount, eligibleAmount * maxPct / 100.0);
    final ptVal = prog.effectivePointValue;
    if (ptVal <= 0) return 0;
    return math.min(cust.loyaltyPoints, (maxRupees / ptVal).floor());
  }

  double pointsToRupees(int points) {
    final prog = program;
    if (prog == null || points <= 0) return 0.0;
    return points * prog.effectivePointValue;
  }
}

class PromoValidationResult {
  final bool valid;
  final String? error;
  final bool isNetworkError;
  final String? campaignId;
  final String? name;
  final String? code;
  final double discountPercentage;
  final double discountAmount;
  final double calculatedDiscount;

  const PromoValidationResult({
    required this.valid,
    this.error,
    this.isNetworkError = false,
    this.campaignId,
    this.name,
    this.code,
    this.discountPercentage = 0.0,
    this.discountAmount = 0.0,
    this.calculatedDiscount = 0.0,
  });

  Map<String, dynamic> toMap() => {
        'valid': valid,
        'error': error,
        'isNetworkError': isNetworkError,
        'campaignId': campaignId,
        'name': name,
        'code': code,
        'discountPercentage': discountPercentage,
        'discountAmount': discountAmount,
        'calculatedDiscount': calculatedDiscount,
      };
}

class KitchenSendResult {
  final bool success;
  final bool queuedOffline;
  final bool nothingNew;
  final String? orderId;
  final String? kitchenOrderId;
  final int orderNumber;
  final int roundNumber;
  final bool isAddition;
  final List<Map<String, dynamic>> itemsToPrint;
  final bool kotPrinted;
  final bool kotPrintQueued;
  final String? error;

  const KitchenSendResult({
    required this.success,
    this.queuedOffline = false,
    this.nothingNew = false,
    this.orderId,
    this.kitchenOrderId,
    this.orderNumber = 0,
    this.roundNumber = 1,
    this.isAddition = false,
    this.itemsToPrint = const [],
    this.kotPrinted = false,
    this.kotPrintQueued = false,
    this.error,
  });
}

class OrderSettlementResult {
  final bool success;
  final bool queuedOffline;
  final String? orderId;
  final String? kitchenOrderId;
  final String? txnId;
  final int orderNumber;
  final double finalTotal;
  final int loyaltyPointsEarned;
  final int loyaltyPointsRedeemed;
  final bool whatsappSent;
  final bool whatsappQueued;
  final String? error;

  const OrderSettlementResult({
    required this.success,
    this.queuedOffline = false,
    this.orderId,
    this.kitchenOrderId,
    this.txnId,
    this.orderNumber = 0,
    this.finalTotal = 0.0,
    this.loyaltyPointsEarned = 0,
    this.loyaltyPointsRedeemed = 0,
    this.whatsappSent = false,
    this.whatsappQueued = false,
    this.error,
  });
}

// ─── SERVICE ────────────────────────────────────────────────────────────

/// Unified online+offline QSR checkout, KOT, loyalty, promo, and history service
/// aligned 1:1 with web `QSRPosMain.tsx`, `PaymentDialog.tsx`, and `syncManager.ts`.
class QsrOrderCheckoutService {
  static const _uuid = Uuid();

  static const _activeOrderStatuses = [
    'pending',
    'confirmed',
    'preparing',
    'ready',
    'held',
    'pending_approval',
  ];

  static const _pastOrderStatuses = [
    'completed',
    'cancelled',
    'nc',
  ];

  static String normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('0') && digits.length == 11) {
      digits = digits.substring(1);
    }
    return digits;
  }

  /// Normalizes order mode for `kitchen_orders.order_type` (matches DB trigger `trg_normalize_kitchen_order_type`).
  static String normalizeKitchenOrderType(String raw) {
    final norm = raw.trim().toLowerCase();
    switch (norm) {
      case 'non-chargeable':
      case 'non_chargeable':
      case 'nc':
        return 'nc';
      case 'dine-in':
      case 'dine in':
      case 'dine_in':
        return 'dine_in';
      case 'take-away':
      case 'take_away':
      case 'takeaway':
        return 'takeaway';
      case 'delivery':
        return 'delivery';
      case 'room-service':
      case 'room service':
      case 'room_service':
        return 'room_service';
      default:
        return norm.isEmpty ? 'dine_in' : norm;
    }
  }

  static String normalizeOrdersOrderType(String raw) {
    final norm = raw.trim().toLowerCase();
    switch (norm) {
      case 'nc':
      case 'non_chargeable':
      case 'non-chargeable':
        return 'non-chargeable';
      case 'takeaway':
      case 'take-away':
      case 'take_away':
        return 'takeaway';
      case 'delivery':
        return 'delivery';
      default:
        return 'dine_in';
    }
  }

  /// Builds rich kitchen item JSON preserving QSR modifiers, half, comp, custom price, and priority.
  static List<Map<String, dynamic>> buildRichKitchenItems(
      List<CartItem> items) {
    return items
        .map((i) => <String, dynamic>{
              'id': i.menuItemId,
              'menuItemId': i.menuItemId,
              'name': i.name,
              'quantity': i.quantity,
              'price': i.unitPrice,
              'original_price': i.originalPrice ?? i.price,
              if (i.customPrice != null) 'custom_price': i.customPrice,
              'is_complimentary': i.isComplimentary,
              'is_half': i.isHalf,
              'priority': i.priority,
              'is_custom': i.isCustom,
              'notes': i.notes,
              'printed_qty': i.quantity,
              if (i.selectedModifiers.isNotEmpty)
                'modifiers': i.selectedModifiers.map((m) => m.toJson()).toList(),
            })
        .toList();
  }

  static List<String> _buildOrderItemStrings(List<CartItem> items) {
    return items.map((i) {
      final priceStr = i.unitPrice == i.unitPrice.roundToDouble()
          ? i.unitPrice.toStringAsFixed(0)
          : i.unitPrice.toStringAsFixed(2);
      final tags = <String>[];
      if (i.isComplimentary) tags.add('COMP');
      if (i.notes.trim().isNotEmpty) tags.add(i.notes.trim());
      final base = '${i.quantity}x ${i.name} @₹$priceStr';
      return tags.isEmpty ? base : '$base (${tags.join(', ')})';
    }).toList();
  }

  static bool _isMissingColumnError(Object err) {
    final msg = err.toString().toLowerCase();
    return msg.contains('42703') ||
        msg.contains('pgrst204') ||
        msg.contains('does not exist') ||
        (msg.contains('could not find') && msg.contains('column'));
  }

  static bool _isNetworkError(Object err) {
    final msg = err.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network') ||
        msg.contains('connection refused') ||
        msg.contains('timed out') ||
        msg.contains('timeout') ||
        msg.contains('clientexception');
  }

  static DateTime? _dateFilterStart(String? dateFilter) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    switch ((dateFilter ?? 'today').toLowerCase()) {
      case 'today':
        return todayStart;
      case 'yesterday':
        return todayStart.subtract(const Duration(days: 1));
      case 'week':
      case '7d':
        return todayStart.subtract(const Duration(days: 6));
      case 'month':
      case '30d':
        return todayStart.subtract(const Duration(days: 29));
      case 'all':
        return null;
      default:
        return todayStart;
    }
  }

  static DateTime? _dateFilterEnd(String? dateFilter) {
    if ((dateFilter ?? '').toLowerCase() == 'yesterday') {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day);
    }
    return null;
  }

  static String _formatEntityName(String orderMode, String? tableName) {
    final cleanTable = (tableName ?? '').trim();
    if (orderMode == 'dine_in' && cleanTable.isNotEmpty) {
      return RegExp(r'^table\s+', caseSensitive: false).hasMatch(cleanTable)
          ? cleanTable
          : 'Table $cleanTable';
    }
    switch (orderMode) {
      case 'takeaway':
        return 'Takeaway';
      case 'delivery':
        return 'Delivery';
      case 'nc':
        return 'NC';
      default:
        return cleanTable.isNotEmpty ? cleanTable : 'POS';
    }
  }

  // ─── 1. Customer Loyalty Lookup ─────────────────────────────────────────

  Future<CustomerLoyaltyLookupResult> lookupCustomerLoyalty(
    String restaurantId,
    String phone,
  ) async {
    final cleaned = normalizePhone(phone);
    if (cleaned.length < 10) {
      return const CustomerLoyaltyLookupResult(
        found: false,
        error: 'Enter a valid 10-digit phone number',
      );
    }
    if (!ConnectivityService().isOnline.value) {
      return const CustomerLoyaltyLookupResult(
        found: false,
        isOffline: true,
        error: 'Offline — loyalty lookup unavailable',
      );
    }

    try {
      final client = SupabaseConfig.client;
      final last10 = cleaned.length > 10
          ? cleaned.substring(cleaned.length - 10)
          : cleaned;
      final candidates = <String>{cleaned, last10, '91$last10', '+91$last10'}
          .toList();

      final progFuture = client
          .from('loyalty_programs')
          .select(
            'is_enabled, points_per_amount, spend_threshold, amount_per_point, redemption_value_per_point, max_redemption_percentage, free_order_interval',
          )
          .eq('restaurant_id', restaurantId)
          .maybeSingle();

      final custFuture = client
          .from('customers')
          .select(
            'id, name, phone, loyalty_points, loyalty_enrolled, total_spent, visit_count, loyalty_tier_id',
          )
          .eq('restaurant_id', restaurantId)
          .inFilter('phone', candidates)
          .limit(1)
          .maybeSingle();

      final results = await Future.wait([progFuture, custFuture]);
      final progRow = results[0];
      final custRow = results[1];

      final program = progRow != null
          ? LoyaltyProgramConfig.fromJson(Map<String, dynamic>.from(progRow))
          : const LoyaltyProgramConfig(isEnabled: false);
      final customer = custRow != null
          ? CustomerLoyaltyProfile.fromJson(Map<String, dynamic>.from(custRow))
          : null;

      ConnectivityService().reportNetworkSuccess();
      return CustomerLoyaltyLookupResult(
        found: customer != null,
        customer: customer,
        program: program,
      );
    } catch (e) {
      debugPrint('[QsrCheckout] lookupCustomerLoyalty error: $e');
      if (_isNetworkError(e)) {
        ConnectivityService().reportNetworkFailure();
        return CustomerLoyaltyLookupResult(
          found: false,
          isOffline: true,
          error: 'Network error during loyalty lookup',
        );
      }
      return CustomerLoyaltyLookupResult(
        found: false,
        error: e.toString(),
      );
    }
  }

  // ─── 2. Promo Code Validation ───────────────────────────────────────────

  Future<PromoValidationResult> validatePromoCode({
    required String restaurantId,
    required String code,
    required double subtotal,
  }) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      return const PromoValidationResult(
        valid: false,
        error: 'Enter a promo code',
      );
    }
    if (!ConnectivityService().isOnline.value) {
      return const PromoValidationResult(
        valid: false,
        isNetworkError: true,
        error: 'Offline — cannot validate promo code',
      );
    }

    try {
      final res = await SupabaseConfig.client.functions.invoke(
        'validate-promo-code',
        body: {
          'code': trimmed,
          'orderSubtotal': subtotal,
          'restaurantId': restaurantId,
        },
      );

      final data = res.data;
      if (data is Map) {
        if (data['valid'] == true && data['promotion'] is Map) {
          final p = Map<String, dynamic>.from(data['promotion'] as Map);
          final pct = (p['discount_percentage'] as num?)?.toDouble() ?? 0.0;
          final amt = (p['discount_amount'] as num?)?.toDouble() ?? 0.0;
          final calc = (p['calculated_discount'] as num?)?.toDouble() ??
              (pct > 0 ? (subtotal * pct) / 100.0 : amt);
          ConnectivityService().reportNetworkSuccess();
          return PromoValidationResult(
            valid: true,
            campaignId: p['id']?.toString(),
            name: p['name']?.toString(),
            code: p['code']?.toString() ?? trimmed.toUpperCase(),
            discountPercentage: pct,
            discountAmount: amt,
            calculatedDiscount: calc > subtotal ? subtotal : calc,
          );
        }
        ConnectivityService().reportNetworkSuccess();
        return PromoValidationResult(
          valid: false,
          isNetworkError: false,
          error: data['error']?.toString() ?? 'Invalid or expired promo code',
        );
      }

      return const PromoValidationResult(
        valid: false,
        isNetworkError: true,
        error: 'Unexpected promo validation response',
      );
    } catch (e) {
      debugPrint('[QsrCheckout] validate-promo-code error: $e');
      if (_isNetworkError(e)) {
        ConnectivityService().reportNetworkFailure();
        return const PromoValidationResult(
          valid: false,
          isNetworkError: true,
          error: 'Network error — could not reach promo service',
        );
      }

      // Honest fallback query against `promotion_campaigns` only when edge fn is unavailable
      try {
        final today = DateTime.now().toIso8601String().split('T').first;
        final promo = await SupabaseConfig.client
            .from('promotion_campaigns')
            .select(
              'id, name, promotion_code, is_active, discount_percentage, discount_amount, start_date, end_date',
            )
            .eq('restaurant_id', restaurantId)
            .eq('is_active', true)
            .ilike('promotion_code', trimmed)
            .lte('start_date', today)
            .gte('end_date', today)
            .maybeSingle();

        if (promo == null) {
          return const PromoValidationResult(
            valid: false,
            isNetworkError: false,
            error: 'Invalid or expired promotion code',
          );
        }
        final pct = (promo['discount_percentage'] as num?)?.toDouble() ?? 0.0;
        final amt = (promo['discount_amount'] as num?)?.toDouble() ?? 0.0;
        final calc = pct > 0 ? (subtotal * pct) / 100.0 : amt;
        return PromoValidationResult(
          valid: true,
          campaignId: promo['id']?.toString(),
          name: promo['name']?.toString(),
          code: promo['promotion_code']?.toString() ?? trimmed.toUpperCase(),
          discountPercentage: pct,
          discountAmount: amt,
          calculatedDiscount: calc > subtotal ? subtotal : calc,
        );
      } catch (fallbackErr) {
        if (_isNetworkError(fallbackErr)) {
          ConnectivityService().reportNetworkFailure();
        }
        return PromoValidationResult(
          valid: false,
          isNetworkError: true,
          error: 'Could not validate promo code: $fallbackErr',
        );
      }
    }
  }

  // ─── 3. Send to Kitchen (Writes BOTH `orders` + `kitchen_orders`) ──────

  /// Sends order to kitchen without deducting inventory (deduction runs ONLY on paid settlement).
  Future<KitchenSendResult> sendToKitchen({
    required String restaurantId,
    required List<CartItem> items,
    required String orderMode,
    String? tableId,
    String? tableName,
    String? customerName,
    String? customerPhone,
    String? serverName,
    String? ncReason,
    String? existingOrderId,
    String? existingKitchenOrderId,
    double subtotal = 0.0,
    double discountAmount = 0.0,
    double taxAmount = 0.0,
    double total = 0.0,
    String priority = 'normal',
    bool printKot = true,
    void Function(bool ok)? onKotPrintResult,
  }) async {
    if (items.isEmpty) {
      return const KitchenSendResult(
        success: false,
        error: 'Cart is empty',
      );
    }

    final normMode = normalizeKitchenOrderType(orderMode);
    final ordersType = normalizeOrdersOrderType(orderMode);
    final isNc = normMode == 'nc';
    final isDirect = normMode == 'takeaway' ||
        normMode == 'delivery' ||
        normMode == 'nc';
    final cleanTable = (tableName ?? '').trim();
    final tableNum =
        isDirect ? null : OrderPayloadHelper.extractTableNumber(cleanTable);
    final entityName = _formatEntityName(normMode, cleanTable);
    final effectiveServer = (serverName != null && serverName.trim().isNotEmpty)
        ? serverName.trim()
        : (AccessController().serverName ?? 'Staff');
    final sourceLabel =
        isDirect ? entityName.toUpperCase() : 'QSR-$entityName';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final effectiveCustomerName =
        (customerName != null && customerName.trim().isNotEmpty)
            ? customerName.trim()
            : (isDirect ? entityName : (entityName.isNotEmpty ? entityName : 'Walk-in Guest'));
    final cleanPhone =
        customerPhone != null ? normalizePhone(customerPhone) : '';

    final kotItems = buildRichKitchenItems(items);
    final orderItemStrings = _buildOrderItemStrings(items);
    final effectiveSubtotal = subtotal > 0
        ? subtotal
        : items.fold(0.0, (sum, i) => sum + i.totalPrice);
    final effectiveTotal = isNc
        ? 0.0
        : (total > 0
            ? total
            : math.max(0.0, effectiveSubtotal - discountAmount + taxAmount));

    String orderId = (existingOrderId != null && existingOrderId.isNotEmpty)
        ? existingOrderId
        : _uuid.v4();
    String kitchenOrderId =
        (existingKitchenOrderId != null && existingKitchenOrderId.isNotEmpty)
            ? existingKitchenOrderId
            : _uuid.v4();
    int orderNumber = await OfflineSyncManager()
        .nextOfflineOrderNumber(restaurantId);
    int roundNumber = 1;
    bool isAddition = false;
    List<Map<String, dynamic>> itemsToPrint = kotItems;
    bool savedOnline = false;
    bool queuedOffline = false;

    final orderFields = <String, dynamic>{
      'id': orderId,
      'restaurant_id': restaurantId,
      'customer_name': effectiveCustomerName,
      if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
      'order_type': ordersType,
      'source': 'pos',
      'status': 'pending',
      'payment_status': 'pending',
      'payment_method': null,
      'entity_name': entityName,
      if (tableId != null && tableId.isNotEmpty) 'table_id': tableId,
      if (isNc && ncReason != null && ncReason.isNotEmpty)
        'nc_reason': ncReason,
      'discount_amount': discountAmount,
      'total': effectiveTotal,
      'items': orderItemStrings,
      'kitchen_items': kotItems,
      'server_name': effectiveServer,
      'attendant': effectiveServer,
      'priority': priority,
      'updated_at': nowIso,
    };

    if (ConnectivityService().isOnline.value) {
      try {
        final client = SupabaseConfig.client;

        // 1. Check for existing active kitchen order (append round 2+ with delta)
        Map<String, dynamic>? prevKo;
        if (existingKitchenOrderId != null &&
            existingKitchenOrderId.isNotEmpty) {
          prevKo = await client
              .from('kitchen_orders')
              .select('*')
              .eq('id', existingKitchenOrderId)
              .neq('status', 'completed')
              .neq('status', 'cancelled')
              .maybeSingle();
        } else if (!isDirect && tableNum != null && tableNum.isNotEmpty) {
          final rows = await client
              .from('kitchen_orders')
              .select('*')
              .eq('restaurant_id', restaurantId)
              .eq('table_number', tableNum)
              .neq('status', 'completed')
              .neq('status', 'cancelled')
              .order('created_at', ascending: false)
              .limit(1);
          if (rows.isNotEmpty) {
            prevKo = Map<String, dynamic>.from(rows.first);
          }
        }

        if (prevKo != null) {
          kitchenOrderId = prevKo['id']?.toString() ?? kitchenOrderId;
          final linkedOrderId = prevKo['order_id']?.toString();
          if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
            orderId = linkedOrderId;
            orderFields['id'] = orderId;
          }
          final prevRound = (prevKo['round_number'] as num?)?.toInt() ?? 1;
          roundNumber = prevRound + 1;
          isAddition = true;

          final delta = _computeKotDelta(prevKo['items'], items);
          if (delta.isEmpty) {
            return KitchenSendResult(
              success: true,
              nothingNew: true,
              orderId: orderId,
              kitchenOrderId: kitchenOrderId,
              roundNumber: prevRound,
              isAddition: true,
            );
          }
          itemsToPrint = delta;

          // Upsert parent `orders` keeping status='pending', payment_status='pending', payment_method=null
          if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
            final updateOrder = Map<String, dynamic>.from(orderFields)
              ..remove('id');
            await client.from('orders').update(updateOrder).eq('id', orderId);
          } else {
            orderFields['order_number'] = orderNumber;
            orderFields['created_at'] = nowIso;
            await client
                .from('orders')
                .upsert(orderFields, onConflict: 'id');
          }

          // Preserve 'preparing' / 'cooking' status when appending round 2+
          final prevStatus = (prevKo['status'] ?? '').toString().toLowerCase();
          final nextKoStatus =
              (prevStatus == 'preparing' || prevStatus == 'cooking')
                  ? prevStatus
                  : 'new';

          // Parallelize kitchen_orders update and table status update after parent order write
          await Future.wait<void>([
            client.from('kitchen_orders').update({
              'order_id': orderId,
              'items': kotItems,
              'status': nextKoStatus,
              'round_number': roundNumber,
              'priority': priority,
              if (isNc && ncReason != null && ncReason.isNotEmpty)
                'nc_reason': ncReason,
              'updated_at': nowIso,
            }).eq('id', kitchenOrderId),
            if (tableId != null && tableId.isNotEmpty)
              client
                  .from('restaurant_tables')
                  .update({'status': 'occupied', 'updated_at': nowIso})
                  .eq('id', tableId),
          ]);
        } else {
          // Brand new order + KOT
          orderFields['order_number'] = orderNumber;
          orderFields['created_at'] = nowIso;
          await client.from('orders').upsert(orderFields, onConflict: 'id');

          final koPayload = <String, dynamic>{
            'id': kitchenOrderId,
            'restaurant_id': restaurantId,
            'order_id': orderId,
            'source': sourceLabel,
            if (tableNum != null && tableNum.isNotEmpty)
              'table_number': tableNum,
            'customer_name': effectiveCustomerName,
            if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
            'order_type': normMode,
            if (isNc && ncReason != null && ncReason.isNotEmpty)
              'nc_reason': ncReason,
            'items': kotItems,
            'status': 'new',
            'server_name': effectiveServer,
            'round_number': 1,
            'priority': priority,
            'created_at': nowIso,
            'updated_at': nowIso,
          };
          // Parallelize kitchen_orders insert and table occupied update
          await Future.wait<void>([
            client
                .from('kitchen_orders')
                .upsert(koPayload, onConflict: 'id'),
            if (tableId != null && tableId.isNotEmpty)
              client
                  .from('restaurant_tables')
                  .update({'status': 'occupied', 'updated_at': nowIso})
                  .eq('id', tableId),
          ]);
          itemsToPrint = kotItems;
        }

        savedOnline = true;
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[QsrCheckout] sendToKitchen fallback to offline: $e');
        if (_isNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    if (!savedOnline) {
      queuedOffline = true;
      orderFields['order_number'] = orderNumber;
      orderFields['created_at'] = nowIso;

      final koPayload = <String, dynamic>{
        'id': kitchenOrderId,
        'restaurant_id': restaurantId,
        'order_id': orderId,
        'source': sourceLabel,
        if (tableNum != null && tableNum.isNotEmpty) 'table_number': tableNum,
        'customer_name': effectiveCustomerName,
        if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
        'order_type': normMode,
        if (isNc && ncReason != null && ncReason.isNotEmpty)
          'nc_reason': ncReason,
        'items': kotItems,
        'status': 'new',
        'server_name': effectiveServer,
        'round_number': roundNumber,
        'priority': priority,
        'created_at': nowIso,
        'updated_at': nowIso,
      };

      final sync = OfflineSyncManager();
      await Future.wait<void>([
        sync.enqueueWrite(
          type: 'order',
          operation: 'upsert',
          payload: orderFields,
        ),
        sync.upsertLocalMirror(
          'orders',
          restaurantId,
          {...orderFields, '_offline': true},
        ),
        sync.enqueueWrite(
          type: 'kitchen_order',
          operation: 'upsert',
          payload: koPayload,
        ),
        sync.upsertLocalMirror(
          'kitchen_orders',
          restaurantId,
          {...koPayload, '_offline': true},
        ),
        if (tableId != null && tableId.isNotEmpty)
          sync.enqueueWrite(
            type: 'restaurant_table',
            operation: 'update',
            payload: {
              'id': tableId,
              'status': 'occupied',
              'updated_at': nowIso,
            },
          ),
      ]);
    }

    // Fire KOT printing in background so offline/sleeping printers NEVER stall UI.
    // Keep kotPrinted false until confirmed via onKotPrintResult; track dispatch via kotPrintQueued.
    bool kotPrintQueued = false;
    if (printKot && itemsToPrint.isNotEmpty) {
      try {
        final kotBytes = ThermalPrinterService().buildKOTBytes(
          tableName: entityName,
          serverName: effectiveServer,
          orderType: normMode,
          roundNumber: roundNumber,
          items: itemsToPrint,
          isAddition: isAddition,
        );
        kotPrintQueued = true;
        ThermalPrinterService().printBufferBackground(
          bytes: kotBytes,
          onDone: onKotPrintResult,
        );
      } catch (e) {
        debugPrint('[QsrCheckout] KOT print skipped: $e');
        onKotPrintResult?.call(false);
      }
    }

    return KitchenSendResult(
      success: true,
      queuedOffline: queuedOffline,
      orderId: orderId,
      kitchenOrderId: kitchenOrderId,
      orderNumber: orderNumber,
      roundNumber: roundNumber,
      isAddition: isAddition,
      itemsToPrint: itemsToPrint,
      kotPrinted: false,
      kotPrintQueued: kotPrintQueued,
    );
  }

  /// Diffs current cart items against previously printed KOT items by `menuItemId` (fallback `name`).
  List<Map<String, dynamic>> _computeKotDelta(
    dynamic prevRawItems,
    List<CartItem> currentItems,
  ) {
    final prevList = prevRawItems is List ? prevRawItems : const [];
    final printedById = <String, int>{};
    final printedByName = <String, int>{};

    for (final pi in prevList) {
      if (pi is Map) {
        final qty = (pi['quantity'] as num?)?.toInt() ??
            int.tryParse(pi['quantity']?.toString() ?? '0') ??
            0;
        final id = (pi['menuItemId'] ?? pi['id'] ?? '').toString().trim();
        final name = (pi['name'] ?? '').toString().trim();
        if (id.isNotEmpty) {
          printedById[id] = (printedById[id] ?? 0) + qty;
        }
        if (name.isNotEmpty) {
          printedByName[name] = (printedByName[name] ?? 0) + qty;
        }
      }
    }

    final delta = <Map<String, dynamic>>[];
    for (final i in currentItems) {
      final keyId = i.menuItemId.trim();
      final alreadyPrinted = printedById.containsKey(keyId)
          ? (printedById[keyId] ?? 0)
          : (printedByName[i.name.trim()] ?? 0);
      final diff = i.quantity - alreadyPrinted;
      if (diff > 0) {
        delta.add({
          'id': i.menuItemId,
          'menuItemId': i.menuItemId,
          'name': i.name,
          'quantity': diff,
          'price': i.unitPrice,
          'notes': i.notes,
          'is_complimentary': i.isComplimentary,
          'is_half': i.isHalf,
          'priority': i.priority,
        });
      }
    }
    return delta;
  }

  // ─── 4. Settle Order (Cash/UPI/Card/Split/Pay Later/NC) ────────────────

  Future<OrderSettlementResult> settleOrder({
    required String restaurantId,
    required List<CartItem> items,
    required String paymentMethod, // cash|upi|card|split|pay_later|nc
    required String orderMode, // dine_in|takeaway|delivery|nc
    required double subtotal,
    required double finalTotal,
    double discountAmount = 0.0,
    double promoDiscountAmount = 0.0,
    double manualDiscountAmount = 0.0,
    double loyaltyDiscountAmount = 0.0,
    double taxAmount = 0.0,
    double? gstRate,
    String? gstRegistrationType,
    bool? pricesIncludeTax,
    String? buyerGstin,
    double tipAmount = 0.0,
    double roundOffAmount = 0.0,
    double customAdjustmentAmount = 0.0,
    String? tableId,
    String? tableName,
    String? customerName,
    String? customerPhone,
    String? customerId,
    String? serverName,
    String? ncReason,
    String? existingOrderId,
    String? existingKitchenOrderId,
    String? billNumber,
    List<Map<String, dynamic>>? splitPayments,
    String? promoId,
    String? promoCode,
    int loyaltyPointsRedeemed = 0,
    bool autoSendWhatsApp = false,
    void Function(int earned)? onLoyaltyEarned,
    void Function(bool sent)? onWhatsAppResult,
  }) async {
    final normPay = paymentMethod.trim().toLowerCase();
    final isNc = normPay == 'nc' ||
        normPay == 'non-chargeable' ||
        orderMode.trim().toLowerCase() == 'nc';
    final isPayLater = normPay == 'pay_later' || normPay == 'pay later';
    final isPaidCompleted = !isNc && !isPayLater;

    final effectiveMode = isNc ? 'nc' : normalizeKitchenOrderType(orderMode);
    final ordersType = isNc ? 'non-chargeable' : normalizeOrdersOrderType(orderMode);
    final isDirect = effectiveMode == 'takeaway' ||
        effectiveMode == 'delivery' ||
        effectiveMode == 'nc';
    final cleanTable = (tableName ?? '').trim();
    final tableNum =
        isDirect ? null : OrderPayloadHelper.extractTableNumber(cleanTable);
    final entityName = _formatEntityName(effectiveMode, cleanTable);
    final effectiveServer = (serverName != null && serverName.trim().isNotEmpty)
        ? serverName.trim()
        : (AccessController().serverName ?? 'Staff');
    final access = AccessController();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final effectiveCustomerName =
        (customerName != null && customerName.trim().isNotEmpty)
            ? customerName.trim()
            : (isDirect ? entityName : (entityName.isNotEmpty ? entityName : 'Walk-in Guest'));
    final cleanPhone =
        customerPhone != null ? normalizePhone(customerPhone) : '';

    final orderId = (existingOrderId != null && existingOrderId.isNotEmpty)
        ? existingOrderId
        : _uuid.v4();
    final txnId = _uuid.v4();
    String? kitchenOrderId =
        (existingKitchenOrderId != null && existingKitchenOrderId.isNotEmpty)
            ? existingKitchenOrderId
            : null;
    final parsedOrderNum = int.tryParse(billNumber ?? '') ??
        await OfflineSyncManager().nextOfflineOrderNumber(restaurantId);
    final savedTotal = isNc ? 0.0 : finalTotal;
    final cleanGstReg = (gstRegistrationType ?? '').trim().toLowerCase();
    final hasValidGstReg = cleanGstReg == 'none' ||
        cleanGstReg == 'composition' ||
        cleanGstReg == 'regular';
    final cleanBuyerGstin = (buyerGstin ?? '').trim().toUpperCase();
    final savedTaxAmount = isNc ? 0.0 : taxAmount;

    final kitchenItems = buildRichKitchenItems(items);
    final orderItemStrings = _buildOrderItemStrings(items);

    final orderPayload = <String, dynamic>{
      'id': orderId,
      'restaurant_id': restaurantId,
      'order_number': parsedOrderNum,
      'customer_name': effectiveCustomerName,
      if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
      'order_type': ordersType,
      'source': 'pos',
      'entity_name': entityName,
      'status': isNc ? 'nc' : 'completed',
      'payment_status': isNc ? 'nc' : (isPayLater ? 'pending' : 'paid'),
      'payment_method': isNc ? 'nc' : (isPayLater ? 'pay_later' : normPay),
      if (isNc) 'original_subtotal': subtotal,
      if (isNc && ncReason != null && ncReason.isNotEmpty)
        'nc_reason': ncReason,
      if (splitPayments != null && splitPayments.isNotEmpty)
        'split_payments': splitPayments,
      'discount_amount': isNc ? subtotal : discountAmount,
      'tax_amount': savedTaxAmount,
      if (hasValidGstReg) 'gst_registration_type': cleanGstReg,
      if (isNc)
        'gst_rate': 0.0
      else if (hasValidGstReg)
        'gst_rate': cleanGstReg == 'regular' ? (gstRate ?? 0.0) : 0.0
      else
        'gst_rate': ?gstRate,
      'prices_include_tax': ?pricesIncludeTax,
      if (!isNc &&
          cleanBuyerGstin.isNotEmpty &&
          (!hasValidGstReg || cleanGstReg == 'regular'))
        'buyer_gstin': cleanBuyerGstin
      else if (existingOrderId != null && existingOrderId.isNotEmpty)
        'buyer_gstin': null,
      'total': savedTotal,
      'items': orderItemStrings,
      'kitchen_items': kitchenItems,
      if (tableId != null && tableId.isNotEmpty) 'table_id': tableId,
      'server_name': effectiveServer,
      'attendant': effectiveServer,
      'updated_at': nowIso,
      'completed_at': nowIso,
    };

    final txnPayload = <String, dynamic>{
      'id': txnId,
      'restaurant_id': restaurantId,
      'order_id': orderId,
      'kitchen_order_id': ?kitchenOrderId,
      'amount': savedTotal,
      'payment_method': isPayLater ? 'pay_later' : normPay,
      'status': isPayLater ? 'pending' : 'completed',
      'customer_name': effectiveCustomerName,
      if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
      'discount_amount': discountAmount,
      if (access.userId != null && access.userId!.isNotEmpty)
        'staff_id': access.userId,
      if (splitPayments != null && splitPayments.isNotEmpty)
        'split_payments': splitPayments,
      'created_at': nowIso,
    };

    bool savedOnline = false;
    bool queuedOffline = false;
    int loyaltyEarned = 0;

    if (ConnectivityService().isOnline.value) {
      try {
        final client = SupabaseConfig.client;

        // 1. Upsert parent `orders` first (FK requirement for txn & KOT)
        final orderToSave = Map<String, dynamic>.from(orderPayload);
        if (existingOrderId == null || existingOrderId.isEmpty) {
          orderToSave['created_at'] = nowIso;
        }
        try {
          await client.from('orders').upsert(orderToSave, onConflict: 'id');
        } catch (upsertErr) {
          if (!_isMissingColumnError(upsertErr)) rethrow;
          final withoutNewGstCols = Map<String, dynamic>.from(orderToSave)
            ..remove('gst_rate')
            ..remove('gst_registration_type')
            ..remove('prices_include_tax')
            ..remove('buyer_gstin');
          try {
            await client
                .from('orders')
                .upsert(withoutNewGstCols, onConflict: 'id');
          } catch (retryErr) {
            if (!_isMissingColumnError(retryErr)) rethrow;
            final withoutTaxCol = Map<String, dynamic>.from(withoutNewGstCols)
              ..remove('tax_amount');
            await client.from('orders').upsert(withoutTaxCol, onConflict: 'id');
          }
        }

        // 2. Parallelize pos_transactions, kitchen_orders completion & table release
        Future<void> completeKitchenOrder() async {
          if (kitchenOrderId != null) {
            await client
                .from('kitchen_orders')
                .update({
                  'order_id': orderId,
                  'status': 'completed',
                  'bumped_at': nowIso,
                  'updated_at': nowIso,
                })
                .eq('id', kitchenOrderId!);
          } else if (existingOrderId != null && existingOrderId.isNotEmpty) {
            final existingKos = await client
                .from('kitchen_orders')
                .select('id')
                .eq('order_id', existingOrderId)
                .neq('status', 'cancelled')
                .limit(1);
            if (existingKos.isNotEmpty) {
              kitchenOrderId = existingKos.first['id']?.toString();
              await client
                  .from('kitchen_orders')
                  .update({
                    'status': 'completed',
                    'bumped_at': nowIso,
                    'updated_at': nowIso,
                  })
                  .eq('id', kitchenOrderId!);
            }
          } else if (!isDirect && tableNum != null && tableNum.isNotEmpty) {
            final tableKos = await client
                .from('kitchen_orders')
                .select('id')
                .eq('restaurant_id', restaurantId)
                .eq('table_number', tableNum)
                .neq('status', 'completed')
                .neq('status', 'cancelled')
                .order('created_at', ascending: false)
                .limit(1);
            if (tableKos.isNotEmpty) {
              kitchenOrderId = tableKos.first['id']?.toString();
              await client
                  .from('kitchen_orders')
                  .update({
                    'order_id': orderId,
                    'status': 'completed',
                    'bumped_at': nowIso,
                    'updated_at': nowIso,
                  })
                  .eq('restaurant_id', restaurantId)
                  .eq('table_number', tableNum)
                  .neq('status', 'completed')
                  .neq('status', 'cancelled');
            }
          }

          if (kitchenOrderId == null && isPaidCompleted && items.isNotEmpty) {
            kitchenOrderId = _uuid.v4();
            await client.from('kitchen_orders').upsert({
              'id': kitchenOrderId,
              'restaurant_id': restaurantId,
              'order_id': orderId,
              'source': entityName.toUpperCase(),
              if (tableNum != null && tableNum.isNotEmpty)
                'table_number': tableNum,
              'customer_name': effectiveCustomerName,
              if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
              'order_type': effectiveMode,
              'items': kitchenItems,
              'status': 'completed',
              'server_name': effectiveServer,
              'round_number': 1,
              'bumped_at': nowIso,
              'created_at': nowIso,
              'updated_at': nowIso,
            }, onConflict: 'id');
          }
        }

        await Future.wait<void>([
          if (!isNc)
            client
                .from('pos_transactions')
                .upsert(txnPayload, onConflict: 'id'),
          completeKitchenOrder(),
          if (tableId != null && tableId.isNotEmpty)
            client
                .from('restaurant_tables')
                .update({'status': 'available', 'updated_at': nowIso})
                .eq('id', tableId),
        ]);

        savedOnline = true;
        ConnectivityService().reportNetworkSuccess();

        // 5. Post-settlement hooks — fire-and-forget so UI shows Success immediately
        if (isPaidCompleted) {
          if (kitchenOrderId != null && kitchenOrderId!.isNotEmpty) {
            _invokeDeductInventory(kitchenOrderId!);
          }

          // Run redemption THEN earning sequentially inside one background task
          // so _earnLoyaltyPoints never reads a stale pre-redemption balance.
          final shouldRedeem = loyaltyPointsRedeemed > 0 &&
              customerId != null &&
              customerId.isNotEmpty;
          final shouldEarn = savedTotal > 0 && cleanPhone.isNotEmpty;
          if (shouldRedeem || shouldEarn) {
            unawaited(() async {
              if (shouldRedeem) {
                try {
                  await _redeemLoyaltyPoints(
                    restaurantId: restaurantId,
                    txnId: txnId,
                    orderId: orderId,
                    customerId: customerId,
                    customerPhone: cleanPhone,
                    points: loyaltyPointsRedeemed,
                    discountRupees: loyaltyDiscountAmount,
                    userId: access.userId,
                  );
                } catch (e) {
                  debugPrint('[QsrCheckout] bg loyalty redeem note: $e');
                }
              }
              if (shouldEarn) {
                try {
                  final earned = await _earnLoyaltyPoints(
                    restaurantId: restaurantId,
                    orderId: orderId,
                    customerId: customerId,
                    customerPhone: cleanPhone,
                    customerName: effectiveCustomerName,
                    orderTotal: savedTotal,
                    userId: access.userId,
                  );
                  if (earned > 0) onLoyaltyEarned?.call(earned);
                } catch (e) {
                  debugPrint('[QsrCheckout] bg loyalty earn note: $e');
                }
              }
            }());
          }

          if (promoId != null && promoId.isNotEmpty) {
            _invokeLogPromoUsage(
              orderId: orderId,
              promotionId: promoId,
              restaurantId: restaurantId,
              customerName: effectiveCustomerName,
              customerPhone: cleanPhone,
              orderTotal: savedTotal,
              discountAmount: promoDiscountAmount > 0
                  ? promoDiscountAmount
                  : discountAmount,
            );
          }
        }
      } catch (e) {
        debugPrint('[QsrCheckout] settleOrder fallback to offline: $e');
        if (_isNetworkError(e)) {
          ConnectivityService().reportNetworkFailure();
        }
      }
    }

    if (!savedOnline) {
      queuedOffline = true;
      final sync = OfflineSyncManager();
      final offlineOrder = {
        ...orderPayload,
        'created_at': orderPayload['created_at'] ?? nowIso,
      };
      final offlineWrites = <Future<void>>[
        sync.enqueueWrite(
          type: 'order',
          operation: 'upsert',
          payload: offlineOrder,
        ),
        sync.upsertLocalMirror(
          'orders',
          restaurantId,
          {...offlineOrder, '_offline': true},
        ),
        if (!isNc)
          sync.enqueueWrite(
            type: 'pos_transaction',
            operation: 'upsert',
            payload: txnPayload,
          ),
      ];

      if (kitchenOrderId != null) {
        offlineWrites.add(
          sync.enqueueWrite(
            type: 'kitchen_order',
            operation: 'update',
            payload: {
              'id': kitchenOrderId,
              'order_id': orderId,
              'status': 'completed',
              'bumped_at': nowIso,
              'updated_at': nowIso,
              if (isPaidCompleted) '_deductInventory': true,
            },
          ),
        );
      } else if (isPaidCompleted && items.isNotEmpty) {
        kitchenOrderId = _uuid.v4();
        final koPayload = <String, dynamic>{
          'id': kitchenOrderId,
          'restaurant_id': restaurantId,
          'order_id': orderId,
          'source': entityName.toUpperCase(),
          if (tableNum != null && tableNum.isNotEmpty) 'table_number': tableNum,
          'customer_name': effectiveCustomerName,
          if (cleanPhone.isNotEmpty) 'customer_phone': cleanPhone,
          'order_type': effectiveMode,
          'items': kitchenItems,
          'status': 'completed',
          'server_name': effectiveServer,
          'round_number': 1,
          'bumped_at': nowIso,
          'created_at': nowIso,
          'updated_at': nowIso,
          '_deductInventory': true,
        };
        offlineWrites.add(
          sync.enqueueWrite(
            type: 'kitchen_order',
            operation: 'upsert',
            payload: koPayload,
          ),
        );
      }

      if (tableId != null && tableId.isNotEmpty) {
        offlineWrites.add(
          sync.enqueueWrite(
            type: 'restaurant_table',
            operation: 'update',
            payload: {
              'id': tableId,
              'status': 'available',
              'updated_at': nowIso,
            },
          ),
        );
      }
      await Future.wait<void>(offlineWrites);
    }

    // Fire WhatsApp bill in background so UI never waits on edge function latency.
    // Keep whatsappSent false until provider confirms via onWhatsAppResult.
    bool whatsappQueued = false;
    if (autoSendWhatsApp &&
        cleanPhone.length >= 10 &&
        ConnectivityService().isOnline.value) {
      whatsappQueued = true;
      unawaited(
        WhatsAppBillService.sendOrderBill(
          phone: cleanPhone,
          total: savedTotal,
          customerName: effectiveCustomerName,
          orderId: orderId,
        ).then((ok) {
          onWhatsAppResult?.call(ok);
          return ok;
        }).catchError((Object e) {
          debugPrint('[QsrCheckout] bg WhatsApp bill note: $e');
          onWhatsAppResult?.call(false);
          return false;
        }),
      );
    }

    return OrderSettlementResult(
      success: true,
      queuedOffline: queuedOffline,
      orderId: orderId,
      kitchenOrderId: kitchenOrderId,
      txnId: isNc ? null : txnId,
      orderNumber: parsedOrderNum,
      finalTotal: savedTotal,
      loyaltyPointsEarned: loyaltyEarned,
      loyaltyPointsRedeemed: loyaltyPointsRedeemed,
      whatsappSent: false,
      whatsappQueued: whatsappQueued,
    );
  }

  void _invokeDeductInventory(String kitchenOrderId) {
    unawaited(_runDeductInventory(kitchenOrderId));
  }

  Future<void> _runDeductInventory(String kitchenOrderId) async {
    try {
      await SupabaseConfig.client.functions.invoke(
        'deduct-inventory-on-prep',
        body: {'order_id': kitchenOrderId},
      );
    } catch (e) {
      debugPrint('[QsrCheckout] deduct-inventory-on-prep skipped: $e');
    }
  }

  void _invokeLogPromoUsage({
    required String orderId,
    required String promotionId,
    required String restaurantId,
    required String customerName,
    required String customerPhone,
    required double orderTotal,
    required double discountAmount,
  }) {
    unawaited(
      _runLogPromoUsage(
        orderId: orderId,
        promotionId: promotionId,
        restaurantId: restaurantId,
        customerName: customerName,
        customerPhone: customerPhone,
        orderTotal: orderTotal,
        discountAmount: discountAmount,
      ),
    );
  }

  Future<void> _runLogPromoUsage({
    required String orderId,
    required String promotionId,
    required String restaurantId,
    required String customerName,
    required String customerPhone,
    required double orderTotal,
    required double discountAmount,
  }) async {
    try {
      await SupabaseConfig.client.functions.invoke('log-promotion-usage', body: {
        'orderId': orderId,
        'promotionId': promotionId,
        'restaurantId': restaurantId,
        'customerName': customerName,
        if (customerPhone.isNotEmpty) 'customerPhone': customerPhone,
        'orderTotal': orderTotal,
        'discountAmount': discountAmount,
      });
    } catch (e) {
      debugPrint('[QsrCheckout] log-promotion-usage skipped: $e');
    }
  }

  Future<void> _redeemLoyaltyPoints({
    required String restaurantId,
    required String txnId,
    required String orderId,
    required String customerId,
    required String customerPhone,
    required int points,
    required double discountRupees,
    String? userId,
  }) async {
    final client = SupabaseConfig.client;
    try {
      await client.rpc('redeem_loyalty_points_atomic', params: {
        'p_tx_id': '${txnId}_loyalty',
        'p_restaurant_id': restaurantId,
        'p_customer_id': customerId,
        'p_customer_phone': customerPhone,
        'p_points': points,
        'p_transaction_type': 'redeem',
        'p_source': 'pos',
        'p_source_id': orderId,
        'p_notes':
            'Redeemed $points points for Rs.${discountRupees.toStringAsFixed(2)} discount',
        'p_created_by': userId,
      });
    } catch (rpcErr) {
      debugPrint(
        '[QsrCheckout] redeem_loyalty_points_atomic fallback: $rpcErr',
      );
      try {
        final cust = await client
            .from('customers')
            .select('loyalty_points')
            .eq('id', customerId)
            .maybeSingle();
        final current = (cust?['loyalty_points'] as num?)?.toInt() ?? 0;
        final nextPts = math.max(0, current - points);
        await client
            .from('customers')
            .update({'loyalty_points': nextPts})
            .eq('id', customerId);
        await client.from('loyalty_transactions').insert({
          'restaurant_id': restaurantId,
          'customer_id': customerId,
          'transaction_type': 'redeem',
          'points': -points,
          'source': 'pos',
          'source_id': orderId,
          'notes':
              'Redeemed $points points for Rs.${discountRupees.toStringAsFixed(2)} discount',
          'created_by': userId,
        });
      } catch (fallbackErr) {
        debugPrint('[QsrCheckout] direct loyalty redeem error: $fallbackErr');
      }
    }
  }

  Future<int> _earnLoyaltyPoints({
    required String restaurantId,
    required String orderId,
    String? customerId,
    required String customerPhone,
    required String customerName,
    required double orderTotal,
    String? userId,
  }) async {
    try {
      final client = SupabaseConfig.client;
      final progRow = await SupabaseConfig.runRead(
        () => client
            .from('loyalty_programs')
            .select('is_enabled, points_per_amount, spend_threshold')
            .eq('restaurant_id', restaurantId)
            .maybeSingle(),
      );
      if (progRow != null && progRow['is_enabled'] == false) return 0;

      // Read mutable loyalty balance only after program check passes.
      final custRow = (customerId != null && customerId.isNotEmpty)
          ? await SupabaseConfig.runRead(
              () => client
                  .from('customers')
                  .select('id, loyalty_points, loyalty_tier_id')
                  .eq('id', customerId)
                  .maybeSingle(),
            )
          : await SupabaseConfig.runRead(
              () => client
                  .from('customers')
                  .select('id, loyalty_points, loyalty_tier_id')
                  .eq('restaurant_id', restaurantId)
                  .eq('phone', customerPhone)
                  .maybeSingle(),
            );
      if (custRow == null) return 0;

      final resolvedCustId = custRow['id']?.toString() ?? '';
      if (resolvedCustId.isEmpty) return 0;

      final pointsPerAmount =
          (progRow?['points_per_amount'] as num?)?.toDouble() ?? 1.0;
      final spendThreshold =
          (progRow?['spend_threshold'] as num?)?.toDouble() ?? 10.0;
      if (spendThreshold <= 0) return 0;

      double multiplier = 1.0;
      final tierId = custRow['loyalty_tier_id']?.toString();
      if (tierId != null && tierId.isNotEmpty) {
        final tier = await client
            .from('loyalty_tiers')
            .select('points_multiplier')
            .eq('id', tierId)
            .maybeSingle();
        if (tier?['points_multiplier'] != null) {
          multiplier = (tier!['points_multiplier'] as num).toDouble();
        }
      }

      final earned =
          ((orderTotal / spendThreshold) * pointsPerAmount * multiplier)
              .floor();
      if (earned <= 0) return 0;

      final currentPoints = (custRow['loyalty_points'] as num?)?.toInt() ?? 0;
      // Update balance before writing earn ledger row so failed update never logs phantom points.
      await client
          .from('customers')
          .update({'loyalty_points': currentPoints + earned})
          .eq('id', resolvedCustId);
      await client.from('loyalty_transactions').insert({
        'restaurant_id': restaurantId,
        'customer_id': resolvedCustId,
        'transaction_type': 'earn',
        'points': earned,
        'source': 'pos',
        'source_id': orderId,
        'notes':
            'Earned $earned points from pos order of Rs.${orderTotal.toStringAsFixed(2)}',
        'created_by': userId,
      });
      return earned;
    } catch (e) {
      debugPrint('[QsrCheckout] _earnLoyaltyPoints skipped: $e');
      return 0;
    }
  }

  // ─── 5. Revenue, Active Orders & Past Orders Queries ────────────────────

  Future<double> fetchTodayRevenue(String restaurantId) async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day).toUtc();
    List<Map<String, dynamic>> rows = [];

    if (ConnectivityService().isOnline.value) {
      try {
        final data = await SupabaseConfig.client
            .from('orders')
            .select(
              'id, total, status, payment_status, payment_method, created_at',
            )
            .eq('restaurant_id', restaurantId)
            .gte('created_at', todayStart.toIso8601String())
            .order('created_at', ascending: false);
        rows = List<Map<String, dynamic>>.from(data);
        await OfflineSyncManager().saveSnapshot('qsr_today_rev', restaurantId, rows);
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[QsrCheckout] fetchTodayRevenue fallback: $e');
        if (_isNetworkError(e)) ConnectivityService().reportNetworkFailure();
        rows = await OfflineSyncManager().loadSnapshot('qsr_today_rev', restaurantId);
      }
    } else {
      rows = await OfflineSyncManager().loadSnapshot('qsr_today_rev', restaurantId);
    }

    final merged =
        await OfflineSyncManager().mergeWithMirrors('orders', restaurantId, rows);
    double sum = 0.0;
    for (final o in merged) {
      final createdRaw = o['created_at']?.toString();
      if (createdRaw != null) {
        final dt = DateTime.tryParse(createdRaw)?.toLocal();
        if (dt != null &&
            (dt.year != now.year ||
                dt.month != now.month ||
                dt.day != now.day)) {
          continue;
        }
      }
      final status = (o['status'] ?? '').toString().toLowerCase();
      final payStatus = (o['payment_status'] ?? '').toString().toLowerCase();
      final payMethod = (o['payment_method'] ?? '').toString().toLowerCase();
      if (status == 'cancelled' || status == 'nc' || payStatus == 'nc') {
        continue;
      }
      if (status == 'completed' &&
          payStatus != 'pending' &&
          payMethod != 'pay_later') {
        sum += (o['total'] as num?)?.toDouble() ?? 0.0;
      }
    }
    return sum;
  }

  Future<List<Map<String, dynamic>>> fetchActiveOrders(
    String restaurantId, {
    String? dateFilter,
    String? search,
  }) async {
    final start = _dateFilterStart(dateFilter);
    final end = _dateFilterEnd(dateFilter);
    List<Map<String, dynamic>> serverOrders = [];
    List<Map<String, dynamic>> serverKos = [];

    if (ConnectivityService().isOnline.value) {
      try {
        final client = SupabaseConfig.client;
        var oQuery = client
            .from('orders')
            .select('*')
            .eq('restaurant_id', restaurantId)
            .inFilter('status', _activeOrderStatuses);
        if (start != null) {
          oQuery = oQuery.gte('created_at', start.toUtc().toIso8601String());
        }
        if (end != null) {
          oQuery = oQuery.lt('created_at', end.toUtc().toIso8601String());
        }

        final koQuery = client
            .from('kitchen_orders')
            .select('*')
            .eq('restaurant_id', restaurantId)
            .neq('status', 'completed')
            .neq('status', 'cancelled');

        final results = await Future.wait([
          SupabaseConfig.runRead(
            () => oQuery.order('created_at', ascending: false).limit(150),
          ),
          SupabaseConfig.runRead(
            () => koQuery.order('created_at', ascending: false).limit(150),
          ),
        ]);
        serverOrders = List<Map<String, dynamic>>.from(results[0]);
        serverKos = List<Map<String, dynamic>>.from(results[1]);
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('qsr_active_orders', restaurantId, serverOrders),
        );
        unawaited(
          OfflineSyncManager()
              .saveSnapshot('qsr_active_kos', restaurantId, serverKos),
        );
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[QsrCheckout] fetchActiveOrders fallback: $e');
        if (_isNetworkError(e)) ConnectivityService().reportNetworkFailure();
        serverOrders = await OfflineSyncManager()
            .loadSnapshot('qsr_active_orders', restaurantId);
        serverKos = await OfflineSyncManager()
            .loadSnapshot('qsr_active_kos', restaurantId);
      }
    } else {
      serverOrders = await OfflineSyncManager()
          .loadSnapshot('qsr_active_orders', restaurantId);
      serverKos = await OfflineSyncManager()
          .loadSnapshot('qsr_active_kos', restaurantId);
    }

    final mergedOrders = await OfflineSyncManager()
        .mergeWithMirrors('orders', restaurantId, serverOrders);
    final mergedKos = await OfflineSyncManager()
        .mergeWithMirrors('kitchen_orders', restaurantId, serverKos);

    final activeOrders = mergedOrders.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      return _activeOrderStatuses.contains(st);
    }).toList();

    final closedOrderIds = mergedOrders
        .where((o) {
          final st = (o['status'] ?? '').toString().toLowerCase();
          return _pastOrderStatuses.contains(st);
        })
        .map((o) => o['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();

    final koByOrderId = <String, Map<String, dynamic>>{};
    final orphanKos = <Map<String, dynamic>>[];
    final activeOrderIds =
        activeOrders.map((o) => o['id']?.toString() ?? '').toSet();

    for (final ko in mergedKos) {
      final st = (ko['status'] ?? '').toString().toLowerCase();
      if (st == 'completed' || st == 'cancelled') continue;
      final oid = ko['order_id']?.toString() ?? '';
      if (oid.isNotEmpty && closedOrderIds.contains(oid)) continue;
      if (oid.isNotEmpty && activeOrderIds.contains(oid)) {
        koByOrderId[oid] = ko;
      } else {
        orphanKos.add(ko);
      }
    }

    final combined = <Map<String, dynamic>>[];
    for (final o in activeOrders) {
      final id = o['id']?.toString() ?? '';
      final ko = koByOrderId[id];
      combined.add({
        ...o,
        if (ko != null) 'kitchen_order_id': ko['id'],
        if (ko != null && ko['status'] != null) 'kitchen_status': ko['status'],
        if (ko != null && ko['round_number'] != null)
          'round_number': ko['round_number'],
        if (ko != null && ko['table_number'] != null)
          'table_number': ko['table_number'],
      });
    }
    for (final ko in orphanKos) {
      combined.add({
        ...ko,
        'kitchen_order_id': ko['id'],
        'kitchen_status': ko['status'],
        'is_kot_only': true,
      });
    }

    return _filterOrders(combined, start: start, end: end, search: search);
  }

  Future<List<Map<String, dynamic>>> fetchPastOrders(
    String restaurantId, {
    String? dateFilter,
    String? search,
  }) async {
    final start = _dateFilterStart(dateFilter);
    final end = _dateFilterEnd(dateFilter);
    List<Map<String, dynamic>> serverOrders = [];

    if (ConnectivityService().isOnline.value) {
      try {
        var q = SupabaseConfig.client
            .from('orders')
            .select('*')
            .eq('restaurant_id', restaurantId)
            .inFilter('status', _pastOrderStatuses);
        if (start != null) {
          q = q.gte('created_at', start.toUtc().toIso8601String());
        }
        if (end != null) {
          q = q.lt('created_at', end.toUtc().toIso8601String());
        }
        final data = await q.order('created_at', ascending: false).limit(200);
        serverOrders = List<Map<String, dynamic>>.from(data);
        await OfflineSyncManager()
            .saveSnapshot('qsr_past_orders', restaurantId, serverOrders);
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[QsrCheckout] fetchPastOrders fallback: $e');
        if (_isNetworkError(e)) ConnectivityService().reportNetworkFailure();
        serverOrders = await OfflineSyncManager()
            .loadSnapshot('qsr_past_orders', restaurantId);
      }
    } else {
      serverOrders = await OfflineSyncManager()
          .loadSnapshot('qsr_past_orders', restaurantId);
    }

    final merged = await OfflineSyncManager()
        .mergeWithMirrors('orders', restaurantId, serverOrders);
    final past = merged.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      return _pastOrderStatuses.contains(st);
    }).toList();

    return _filterOrders(past, start: start, end: end, search: search);
  }

  List<Map<String, dynamic>> _filterOrders(
    List<Map<String, dynamic>> rows, {
    DateTime? start,
    DateTime? end,
    String? search,
  }) {
    final needle = (search ?? '').trim().toLowerCase();
    final filtered = rows.where((row) {
      if (start != null || end != null) {
        final raw = row['created_at']?.toString();
        final dt = raw != null ? DateTime.tryParse(raw)?.toLocal() : null;
        if (dt != null) {
          if (start != null && dt.isBefore(start)) return false;
          if (end != null && !dt.isBefore(end)) return false;
        }
      }
      if (needle.isNotEmpty) {
        final hay = [
          row['order_number'],
          row['id'],
          row['customer_name'],
          row['customer_phone'],
          row['entity_name'],
          row['table_number'],
          row['source'],
          row['payment_method'],
          row['items']?.toString(),
        ].map((v) => (v ?? '').toString().toLowerCase()).join(' ');
        if (!hay.contains(needle)) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) => (b['created_at'] ?? '')
        .toString()
        .compareTo((a['created_at'] ?? '').toString()));
    return filtered;
  }
}
