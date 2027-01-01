import 'dart:convert';
import 'dart:math' as math;
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../financial/data/financial_models.dart' show calculateBillTax;
import '../models/pos_models.dart';

// ─── TOTALS CALCULATION (Matches Web paymentCalculations.ts) ────────────

class CalculatedOrderTotals extends Equatable {
  final double subtotal;
  final double promoDiscountAmount;
  final double manualDiscountAmount;
  final double loyaltyDiscountAmount;
  final double totalDiscountAmount;
  final double netTaxableAmount;
  final double gstPercent;
  final double taxAmount;
  final double cgstAmount;
  final double sgstAmount;
  final double tipAmount;
  final double roundOffAmount;
  final double customAdjustmentAmount;
  final double total;

  const CalculatedOrderTotals({
    required this.subtotal,
    required this.promoDiscountAmount,
    required this.manualDiscountAmount,
    required this.loyaltyDiscountAmount,
    required this.totalDiscountAmount,
    required this.netTaxableAmount,
    required this.gstPercent,
    required this.taxAmount,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.tipAmount,
    required this.roundOffAmount,
    required this.customAdjustmentAmount,
    required this.total,
  });

  @override
  List<Object?> get props => [
        subtotal,
        promoDiscountAmount,
        manualDiscountAmount,
        loyaltyDiscountAmount,
        totalDiscountAmount,
        netTaxableAmount,
        gstPercent,
        taxAmount,
        cgstAmount,
        sgstAmount,
        tipAmount,
        roundOffAmount,
        customAdjustmentAmount,
        total,
      ];
}

/// Pure order totals formula matching web `PaymentDialog/utils/paymentCalculations.ts`.
/// Stacking order: Promo -> exclusive manual (% OR flat) on remaining -> Loyalty on remaining -> GST -> Tip -> Round-off / Override.
CalculatedOrderTotals calculateOrderTotals({
  required double subtotal,
  double promoDiscount = 0.0,
  double manualDiscountPct = 0.0,
  double manualDiscountFlat = 0.0,
  double loyaltyDiscount = 0.0,
  double tipAmount = 0.0,
  bool isAutoRoundOff = true,
  double gstPercent = 5.0,
  bool isTaxInclusive = false,
  String registrationType = 'regular',
  double? netTotalOverride,
  bool isNonChargeable = false,
}) {
  final safeSubtotal = subtotal > 0 ? subtotal : 0.0;
  if (isNonChargeable) {
    return CalculatedOrderTotals(
      subtotal: safeSubtotal,
      promoDiscountAmount: 0.0,
      manualDiscountAmount: 0.0,
      loyaltyDiscountAmount: 0.0,
      totalDiscountAmount: safeSubtotal,
      netTaxableAmount: 0.0,
      gstPercent: 0.0,
      taxAmount: 0.0,
      cgstAmount: 0.0,
      sgstAmount: 0.0,
      tipAmount: 0.0,
      roundOffAmount: 0.0,
      customAdjustmentAmount: 0.0,
      total: 0.0,
    );
  }

  // 1. Promotion discount first
  final promoDiscountAmount =
      promoDiscount > 0 ? math.min(promoDiscount, safeSubtotal) : 0.0;

  // 2. Manual discount (mutually exclusive: % takes precedence if > 0) on remaining
  final afterPromo = math.max(0.0, safeSubtotal - promoDiscountAmount);
  double manualDiscountAmount = 0.0;
  if (manualDiscountPct > 0) {
    manualDiscountAmount = (afterPromo * manualDiscountPct) / 100.0;
  } else if (manualDiscountFlat > 0) {
    manualDiscountAmount = math.min(manualDiscountFlat, afterPromo);
  }

  // 3. Loyalty discount on remaining after promo + manual
  final afterManual = math.max(0.0, afterPromo - manualDiscountAmount);
  final loyaltyDiscountAmount =
      loyaltyDiscount > 0 ? math.min(loyaltyDiscount, afterManual) : 0.0;

  // 4. Total discount & net taxable amount
  final totalDiscountAmount = math.min(
    safeSubtotal,
    promoDiscountAmount + manualDiscountAmount + loyaltyDiscountAmount,
  );
  final netTaxableAmount = math.max(0.0, safeSubtotal - totalDiscountAmount);

  // 5. GST (CGST / SGST) — Non-GST & Composition always produce 0.0
  final normRegType = registrationType.trim().toLowerCase();
  final isRegularGst = normRegType == 'regular';
  final effectiveGstPct = isRegularGst && gstPercent > 0 ? gstPercent : 0.0;
  final taxResult = calculateBillTax(
    amount: netTaxableAmount,
    rate: effectiveGstPct,
    inclusive: isTaxInclusive,
    registrationType: isRegularGst ? 'regular' : normRegType,
  );
  final taxAmount = taxResult.tax;
  final cgstAmount = taxResult.cgst;
  final sgstAmount = taxResult.sgst;

  // 6. Tip added before round-off
  final safeTip = math.max(0.0, tipAmount);
  final baseOrderTotal =
      isTaxInclusive ? netTaxableAmount : netTaxableAmount + taxAmount;
  final rawTotalWithTip = baseOrderTotal + safeTip;

  // 7. Round-off or custom net total override
  double roundOffAmount = 0.0;
  double customAdjustmentAmount = 0.0;
  double total = rawTotalWithTip;

  if (netTotalOverride != null &&
      !netTotalOverride.isNaN &&
      netTotalOverride >= 0) {
    total = netTotalOverride;
    customAdjustmentAmount = netTotalOverride - rawTotalWithTip;
    roundOffAmount = 0.0;
  } else if (isAutoRoundOff) {
    final rounded = rawTotalWithTip.roundToDouble();
    roundOffAmount = rounded - rawTotalWithTip;
    total = rounded;
  }

  return CalculatedOrderTotals(
    subtotal: safeSubtotal,
    promoDiscountAmount: promoDiscountAmount,
    manualDiscountAmount: manualDiscountAmount,
    loyaltyDiscountAmount: loyaltyDiscountAmount,
    totalDiscountAmount: totalDiscountAmount,
    netTaxableAmount: netTaxableAmount,
    gstPercent: effectiveGstPct,
    taxAmount: taxAmount,
    cgstAmount: cgstAmount,
    sgstAmount: sgstAmount,
    tipAmount: safeTip,
    roundOffAmount: roundOffAmount,
    customAdjustmentAmount: customAdjustmentAmount,
    total: total,
  );
}

// ─── EVENTS ─────────────────────────────────────────────────────────────

abstract class CartEvent extends Equatable {
  const CartEvent();

  @override
  List<Object?> get props => [];
}

class CartItemAdded extends CartEvent {
  final CartItem item;
  const CartItemAdded(this.item);

  @override
  List<Object?> get props => [item];
}

class CartItemRemoved extends CartEvent {
  final String cartItemId;
  const CartItemRemoved(this.cartItemId);

  @override
  List<Object?> get props => [cartItemId];
}

class CartItemQuantityUpdated extends CartEvent {
  final String cartItemId;
  final int quantity;
  const CartItemQuantityUpdated(this.cartItemId, this.quantity);

  @override
  List<Object?> get props => [cartItemId, quantity];
}

class CartItemNotesUpdated extends CartEvent {
  final String cartItemId;
  final String notes;
  const CartItemNotesUpdated(this.cartItemId, this.notes);

  @override
  List<Object?> get props => [cartItemId, notes];
}

class CartItemHalfToggled extends CartEvent {
  final String lineId;
  const CartItemHalfToggled(this.lineId);

  @override
  List<Object?> get props => [lineId];
}

class CartItemComplimentaryToggled extends CartEvent {
  final String lineId;
  const CartItemComplimentaryToggled(this.lineId);

  @override
  List<Object?> get props => [lineId];
}

class CartItemPriorityCycled extends CartEvent {
  final String lineId;
  const CartItemPriorityCycled(this.lineId);

  @override
  List<Object?> get props => [lineId];
}

class CartItemCustomPriceUpdated extends CartEvent {
  final String lineId;
  final double? price;
  const CartItemCustomPriceUpdated(this.lineId, this.price);

  @override
  List<Object?> get props => [lineId, price];
}

class CartDiscountApplied extends CartEvent {
  final DiscountType type;
  final double value;
  const CartDiscountApplied({required this.type, required this.value});

  @override
  List<Object?> get props => [type, value];
}

class CartDiscountRemoved extends CartEvent {
  const CartDiscountRemoved();
}

class CartManualDiscountUpdated extends CartEvent {
  final double? pct;
  final double? flat;
  const CartManualDiscountUpdated({this.pct, this.flat});

  @override
  List<Object?> get props => [pct, flat];
}

class CartPromoUpdated extends CartEvent {
  final String? code;
  final double discount;
  final String? promoId;
  const CartPromoUpdated({this.code, this.discount = 0.0, this.promoId});

  @override
  List<Object?> get props => [code, discount, promoId];
}

class CartLoyaltyRedemptionUpdated extends CartEvent {
  final int points;
  final double rupees;
  const CartLoyaltyRedemptionUpdated({this.points = 0, this.rupees = 0.0});

  @override
  List<Object?> get props => [points, rupees];
}

class CartTipUpdated extends CartEvent {
  final double amount;
  const CartTipUpdated(this.amount);

  @override
  List<Object?> get props => [amount];
}

class CartAutoRoundOffUpdated extends CartEvent {
  final bool enabled;
  const CartAutoRoundOffUpdated(this.enabled);

  @override
  List<Object?> get props => [enabled];
}

class CartNetTotalOverrideUpdated extends CartEvent {
  final double? overrideAmount;
  const CartNetTotalOverrideUpdated(this.overrideAmount);

  @override
  List<Object?> get props => [overrideAmount];
}

class CartAutoSendWhatsAppUpdated extends CartEvent {
  final bool enabled;
  const CartAutoSendWhatsAppUpdated(this.enabled);

  @override
  List<Object?> get props => [enabled];
}

class CartCustomerDetailsUpdated extends CartEvent {
  final String? name;
  final String? phone;
  const CartCustomerDetailsUpdated({this.name, this.phone});

  @override
  List<Object?> get props => [name, phone];
}

class CartNcReasonUpdated extends CartEvent {
  final String? reason;
  const CartNcReasonUpdated(this.reason);

  @override
  List<Object?> get props => [reason];
}

class CartGstRateUpdated extends CartEvent {
  final double gstRate;
  const CartGstRateUpdated(this.gstRate);

  @override
  List<Object?> get props => [gstRate];
}

class CartTaxInclusiveUpdated extends CartEvent {
  final bool isTaxInclusive;
  const CartTaxInclusiveUpdated(this.isTaxInclusive);

  @override
  List<Object?> get props => [isTaxInclusive];
}

class CartGstConfigSynced extends CartEvent {
  final double gstRate;
  final bool isTaxInclusive;
  final String registrationType;
  const CartGstConfigSynced({
    required this.gstRate,
    required this.isTaxInclusive,
    required this.registrationType,
  });

  @override
  List<Object?> get props => [gstRate, isTaxInclusive, registrationType];
}

class CartCustomerOrTableUpdated extends CartEvent {
  final String customerOrTable;
  final String? tableId;
  const CartCustomerOrTableUpdated(this.customerOrTable, {this.tableId});

  @override
  List<Object?> get props => [customerOrTable, tableId];
}

class CartHeldOrdersHydrated extends CartEvent {
  final List<HeldOrder> heldOrders;
  const CartHeldOrdersHydrated(this.heldOrders);

  @override
  List<Object?> get props => [heldOrders];
}

class CartOrderHeld extends CartEvent {
  final String? customerOrTable;
  const CartOrderHeld({this.customerOrTable});

  @override
  List<Object?> get props => [customerOrTable];
}

class CartHeldOrderRestored extends CartEvent {
  final String heldOrderId;
  const CartHeldOrderRestored(this.heldOrderId);

  @override
  List<Object?> get props => [heldOrderId];
}

class CartHeldOrderDeleted extends CartEvent {
  final String heldOrderId;
  const CartHeldOrderDeleted(this.heldOrderId);

  @override
  List<Object?> get props => [heldOrderId];
}

class CartCleared extends CartEvent {
  const CartCleared();
}

// ─── STATE ──────────────────────────────────────────────────────────────

class CartState extends Equatable {
  final List<CartItem> items;
  final List<HeldOrder> heldOrders;
  final String customerOrTable;
  final String? tableId;
  final String customerPhone;
  final String customerName;
  final String? ncReason;
  final DiscountType discountType;
  final double discountValue;
  final String? promoCode;
  final String? promoId;
  final double promoDiscount;
  final double manualDiscountPct;
  final double manualDiscountFlat;
  final int loyaltyPointsRedeemed;
  final double loyaltyDiscountRupees;
  final double tipAmount;
  final bool isAutoRoundOff;
  final bool isTaxInclusive;
  final double? netTotalOverride;
  final bool autoSendWhatsApp;
  final double gstRate; // Kept backwards-compatible; synced from AccessController in POS screens
  final String gstRegistrationType; // 'none' | 'composition' | 'regular'

  const CartState({
    this.items = const [],
    this.heldOrders = const [],
    this.customerOrTable = '',
    this.tableId,
    this.customerPhone = '',
    this.customerName = '',
    this.ncReason,
    this.discountType = DiscountType.percentage,
    this.discountValue = 0.0,
    this.promoCode,
    this.promoId,
    this.promoDiscount = 0.0,
    this.manualDiscountPct = 0.0,
    this.manualDiscountFlat = 0.0,
    this.loyaltyPointsRedeemed = 0,
    this.loyaltyDiscountRupees = 0.0,
    this.tipAmount = 0.0,
    this.isAutoRoundOff = true,
    this.isTaxInclusive = false,
    this.netTotalOverride,
    this.autoSendWhatsApp = false,
    this.gstRate = 5.0,
    this.gstRegistrationType = 'regular',
  });

  /// Total sum of all items in cart before discounts and tax
  double get subtotal =>
      items.fold(0.0, (sum, item) => sum + item.totalPrice);

  double get _effectiveManualPct {
    if (manualDiscountPct > 0) return manualDiscountPct;
    if (manualDiscountFlat <= 0 &&
        discountType == DiscountType.percentage &&
        discountValue > 0) {
      return discountValue;
    }
    return 0.0;
  }

  double get _effectiveManualFlat {
    if (manualDiscountPct > 0) return 0.0;
    if (manualDiscountFlat > 0) return manualDiscountFlat;
    if (discountType == DiscountType.fixed && discountValue > 0) {
      return discountValue;
    }
    return 0.0;
  }

  /// Stacked totals following exact web `paymentCalculations.ts` order.
  CalculatedOrderTotals get totals => calculateOrderTotals(
        subtotal: subtotal,
        promoDiscount: promoDiscount,
        manualDiscountPct: _effectiveManualPct,
        manualDiscountFlat: _effectiveManualFlat,
        loyaltyDiscount: loyaltyDiscountRupees,
        tipAmount: tipAmount,
        isAutoRoundOff: isAutoRoundOff,
        gstPercent: gstRate,
        isTaxInclusive: isTaxInclusive,
        registrationType: gstRegistrationType,
        netTotalOverride: netTotalOverride,
      );

  /// Promo discount amount applied first.
  double get promoDiscountAmount => totals.promoDiscountAmount;

  /// Manual discount amount (% or flat) applied to remaining after promo.
  double get manualDiscountAmount => totals.manualDiscountAmount;

  /// Loyalty discount amount applied to remaining after promo + manual.
  double get loyaltyDiscountAmount => totals.loyaltyDiscountAmount;

  /// Total combined discount value in currency units.
  double get discountAmount => totals.totalDiscountAmount;

  /// Taxable amount (subtotal - totalDiscountAmount).
  double get taxableAmount => totals.netTaxableAmount;

  /// Central GST (half of total GST).
  double get cgst => totals.cgstAmount;

  /// State GST (half of total GST).
  double get sgst => totals.sgstAmount;

  /// Total GST tax.
  double get gstAmount => totals.taxAmount;

  /// Raw total before round-off (includes tip).
  double get rawTotal =>
      (isTaxInclusive ? taxableAmount : taxableAmount + gstAmount) +
      math.max(0.0, tipAmount);

  /// Round-off difference to nearest integer (`0.0` when `netTotalOverride != null` or disabled).
  double get roundOff => totals.roundOffAmount;

  /// Custom adjustment delta when `netTotalOverride` is active (`override - rawTotal`).
  double get customAdjustmentAmount => totals.customAdjustmentAmount;

  /// Final Grand Total (respects `isAutoRoundOff` and `netTotalOverride`).
  double get grandTotal => totals.total;

  /// Total count of individual physical items.
  int get totalQuantity =>
      items.fold(0, (sum, item) => sum + item.quantity);

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;

  CartState copyWith({
    List<CartItem>? items,
    List<HeldOrder>? heldOrders,
    String? customerOrTable,
    String? tableId,
    bool clearTableId = false,
    String? customerPhone,
    String? customerName,
    String? ncReason,
    bool clearNcReason = false,
    DiscountType? discountType,
    double? discountValue,
    String? promoCode,
    String? promoId,
    bool clearPromo = false,
    double? promoDiscount,
    double? manualDiscountPct,
    double? manualDiscountFlat,
    int? loyaltyPointsRedeemed,
    double? loyaltyDiscountRupees,
    double? tipAmount,
    bool? isAutoRoundOff,
    bool? isTaxInclusive,
    double? netTotalOverride,
    bool clearNetTotalOverride = false,
    bool? autoSendWhatsApp,
    double? gstRate,
    String? gstRegistrationType,
  }) {
    return CartState(
      items: items ?? this.items,
      heldOrders: heldOrders ?? this.heldOrders,
      customerOrTable: customerOrTable ?? this.customerOrTable,
      tableId: clearTableId ? null : (tableId ?? this.tableId),
      customerPhone: customerPhone ?? this.customerPhone,
      customerName: customerName ?? this.customerName,
      ncReason: clearNcReason ? null : (ncReason ?? this.ncReason),
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      promoCode: clearPromo ? null : (promoCode ?? this.promoCode),
      promoId: clearPromo ? null : (promoId ?? this.promoId),
      promoDiscount:
          clearPromo ? 0.0 : (promoDiscount ?? this.promoDiscount),
      manualDiscountPct: manualDiscountPct ?? this.manualDiscountPct,
      manualDiscountFlat: manualDiscountFlat ?? this.manualDiscountFlat,
      loyaltyPointsRedeemed:
          loyaltyPointsRedeemed ?? this.loyaltyPointsRedeemed,
      loyaltyDiscountRupees:
          loyaltyDiscountRupees ?? this.loyaltyDiscountRupees,
      tipAmount: tipAmount ?? this.tipAmount,
      isAutoRoundOff: isAutoRoundOff ?? this.isAutoRoundOff,
      isTaxInclusive: isTaxInclusive ?? this.isTaxInclusive,
      netTotalOverride: clearNetTotalOverride
          ? null
          : (netTotalOverride ?? this.netTotalOverride),
      autoSendWhatsApp: autoSendWhatsApp ?? this.autoSendWhatsApp,
      gstRate: gstRate ?? this.gstRate,
      gstRegistrationType: gstRegistrationType ?? this.gstRegistrationType,
    );
  }

  @override
  List<Object?> get props => [
        items,
        heldOrders,
        customerOrTable,
        tableId,
        customerPhone,
        customerName,
        ncReason,
        discountType,
        discountValue,
        promoCode,
        promoId,
        promoDiscount,
        manualDiscountPct,
        manualDiscountFlat,
        loyaltyPointsRedeemed,
        loyaltyDiscountRupees,
        tipAmount,
        isAutoRoundOff,
        isTaxInclusive,
        netTotalOverride,
        autoSendWhatsApp,
        gstRate,
        gstRegistrationType,
      ];
}

// ─── BLOC IMPLEMENTATION ────────────────────────────────────────────────

class CartBloc extends Bloc<CartEvent, CartState> {
  static const _uuid = Uuid();
  static const _heldOrdersKey = 'pos_held_orders_v1';
  static const _autoRoundOffKey = 'pos_auto_round_off_v1';
  static const _autoWhatsAppKey = 'pos_auto_whatsapp_v1';

  CartBloc() : super(const CartState()) {
    on<CartItemAdded>(_onItemAdded);
    on<CartItemRemoved>(_onItemRemoved);
    on<CartItemQuantityUpdated>(_onQuantityUpdated);
    on<CartItemNotesUpdated>(_onNotesUpdated);
    on<CartItemHalfToggled>(_onItemHalfToggled);
    on<CartItemComplimentaryToggled>(_onItemComplimentaryToggled);
    on<CartItemPriorityCycled>(_onItemPriorityCycled);
    on<CartItemCustomPriceUpdated>(_onItemCustomPriceUpdated);
    on<CartDiscountApplied>(_onDiscountApplied);
    on<CartDiscountRemoved>(_onDiscountRemoved);
    on<CartManualDiscountUpdated>(_onManualDiscountUpdated);
    on<CartPromoUpdated>(_onPromoUpdated);
    on<CartLoyaltyRedemptionUpdated>(_onLoyaltyRedemptionUpdated);
    on<CartTipUpdated>(_onTipUpdated);
    on<CartAutoRoundOffUpdated>(_onAutoRoundOffUpdated);
    on<CartNetTotalOverrideUpdated>(_onNetTotalOverrideUpdated);
    on<CartAutoSendWhatsAppUpdated>(_onAutoSendWhatsAppUpdated);
    on<CartCustomerDetailsUpdated>(_onCustomerDetailsUpdated);
    on<CartNcReasonUpdated>(_onNcReasonUpdated);
    on<CartGstRateUpdated>(_onGstRateUpdated);
    on<CartTaxInclusiveUpdated>(_onTaxInclusiveUpdated);
    on<CartGstConfigSynced>(_onGstConfigSynced);
    on<CartCustomerOrTableUpdated>(_onCustomerOrTableUpdated);
    on<CartHeldOrdersHydrated>(_onHeldOrdersHydrated);
    on<CartOrderHeld>(_onOrderHeld);
    on<CartHeldOrderRestored>(_onHeldOrderRestored);
    on<CartHeldOrderDeleted>(_onHeldOrderDeleted);
    on<CartCleared>(_onCartCleared);
    hydrateHeldOrders();
  }

  Future<void> hydrateHeldOrders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedRoundOff = prefs.getBool(_autoRoundOffKey);
      if (savedRoundOff != null && savedRoundOff != state.isAutoRoundOff) {
        add(CartAutoRoundOffUpdated(savedRoundOff));
      }
      final savedWa = prefs.getBool(_autoWhatsAppKey);
      if (savedWa != null && savedWa != state.autoSendWhatsApp) {
        add(CartAutoSendWhatsAppUpdated(savedWa));
      }
      final raw = prefs.getString(_heldOrdersKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw);
      if (list is List) {
        final parsed = list
            .whereType<Map>()
            .map((m) => HeldOrder.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        if (parsed.isNotEmpty) {
          add(CartHeldOrdersHydrated(parsed));
        }
      }
    } catch (_) {}
  }

  Future<void> _persistHeldOrders(List<HeldOrder> held) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _heldOrdersKey,
        jsonEncode(held.map((h) => h.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _persistBoolPref(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  void _onHeldOrdersHydrated(
      CartHeldOrdersHydrated event, Emitter<CartState> emit) {
    if (state.heldOrders.isEmpty && event.heldOrders.isNotEmpty) {
      emit(state.copyWith(heldOrders: event.heldOrders));
    }
  }

  void _onItemAdded(CartItemAdded event, Emitter<CartState> emit) {
    final newItem = event.item;
    final currentList = List<CartItem>.from(state.items);

    // Check if duplicate item exists (matching menuItemId, modifiers, notes, and line flags)
    final existingIndex = currentList.indexWhere(
      (item) =>
          item.menuItemId == newItem.menuItemId &&
          _areModifiersEqual(
              item.selectedModifiers, newItem.selectedModifiers) &&
          item.notes.trim() == newItem.notes.trim() &&
          item.isHalf == newItem.isHalf &&
          item.isComplimentary == newItem.isComplimentary &&
          item.customPrice == newItem.customPrice &&
          item.priority == newItem.priority &&
          item.isCustom == newItem.isCustom,
    );

    if (existingIndex >= 0) {
      final existing = currentList[existingIndex];
      currentList[existingIndex] = existing.copyWith(
        quantity: existing.quantity + newItem.quantity,
      );
    } else {
      currentList.add(newItem);
    }

    emit(state.copyWith(items: currentList, clearNetTotalOverride: true));
  }

  void _onItemRemoved(CartItemRemoved event, Emitter<CartState> emit) {
    final updated =
        state.items.where((item) => item.id != event.cartItemId).toList();
    emit(state.copyWith(items: updated, clearNetTotalOverride: true));
  }

  void _onQuantityUpdated(
      CartItemQuantityUpdated event, Emitter<CartState> emit) {
    if (event.quantity <= 0) {
      add(CartItemRemoved(event.cartItemId));
      return;
    }

    final updated = state.items.map((item) {
      if (item.id == event.cartItemId) {
        return item.copyWith(quantity: event.quantity);
      }
      return item;
    }).toList();

    emit(state.copyWith(items: updated, clearNetTotalOverride: true));
  }

  void _onNotesUpdated(CartItemNotesUpdated event, Emitter<CartState> emit) {
    final updated = state.items.map((item) {
      if (item.id == event.cartItemId) {
        return item.copyWith(notes: event.notes);
      }
      return item;
    }).toList();

    emit(state.copyWith(items: updated));
  }

  String _toggleHalfInNotes(String notes, bool enableHalf) {
    final parts = notes
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final hasHalf = parts.any((p) => p == '1/2' || p.toLowerCase() == 'half');
    if (enableHalf && !hasHalf) {
      parts.insert(0, '1/2');
    } else if (!enableHalf && hasHalf) {
      parts.removeWhere((p) => p == '1/2' || p.toLowerCase() == 'half');
    }
    return parts.join(', ');
  }

  void _onItemHalfToggled(CartItemHalfToggled event, Emitter<CartState> emit) {
    final updated = state.items.map((item) {
      if (item.id == event.lineId) {
        final nextHalf = !item.isHalf;
        return item.copyWith(
          isHalf: nextHalf,
          notes: _toggleHalfInNotes(item.notes, nextHalf),
        );
      }
      return item;
    }).toList();

    emit(state.copyWith(items: updated));
  }

  void _onItemComplimentaryToggled(
      CartItemComplimentaryToggled event, Emitter<CartState> emit) {
    final updated = state.items.map((item) {
      if (item.id == event.lineId) {
        final nextComp = !item.isComplimentary;
        return item.copyWith(
          isComplimentary: nextComp,
          originalPrice: item.originalPrice ?? item.price,
        );
      }
      return item;
    }).toList();

    emit(state.copyWith(items: updated, clearNetTotalOverride: true));
  }

  void _onItemPriorityCycled(
      CartItemPriorityCycled event, Emitter<CartState> emit) {
    final updated = state.items.map((item) {
      if (item.id == event.lineId) {
        final next = switch (item.priority) {
          'normal' => 'first',
          'first' => 'last',
          _ => 'normal',
        };
        return item.copyWith(priority: next);
      }
      return item;
    }).toList();

    emit(state.copyWith(items: updated));
  }

  void _onItemCustomPriceUpdated(
      CartItemCustomPriceUpdated event, Emitter<CartState> emit) {
    final updated = state.items.map((item) {
      if (item.id == event.lineId) {
        if (event.price == null || event.price! < 0) {
          return item.copyWith(clearCustomPrice: true);
        }
        return item.copyWith(
          originalPrice: item.originalPrice ?? item.price,
          customPrice: event.price,
        );
      }
      return item;
    }).toList();

    emit(state.copyWith(items: updated, clearNetTotalOverride: true));
  }

  void _onDiscountApplied(
      CartDiscountApplied event, Emitter<CartState> emit) {
    if (event.value <= 0) {
      emit(state.copyWith(
        discountValue: 0.0,
        manualDiscountPct: 0.0,
        manualDiscountFlat: 0.0,
        clearNetTotalOverride: true,
      ));
      return;
    }
    if (event.type == DiscountType.percentage) {
      emit(state.copyWith(
        discountType: DiscountType.percentage,
        discountValue: event.value,
        manualDiscountPct: event.value,
        manualDiscountFlat: 0.0,
        clearNetTotalOverride: true,
      ));
    } else {
      emit(state.copyWith(
        discountType: DiscountType.fixed,
        discountValue: event.value,
        manualDiscountPct: 0.0,
        manualDiscountFlat: event.value,
        clearNetTotalOverride: true,
      ));
    }
  }

  void _onDiscountRemoved(
      CartDiscountRemoved event, Emitter<CartState> emit) {
    emit(state.copyWith(
      discountValue: 0.0,
      manualDiscountPct: 0.0,
      manualDiscountFlat: 0.0,
      clearNetTotalOverride: true,
    ));
  }

  void _onManualDiscountUpdated(
      CartManualDiscountUpdated event, Emitter<CartState> emit) {
    final pct = (event.pct ?? 0.0) > 0 ? event.pct! : 0.0;
    final flat = (event.flat ?? 0.0) > 0 ? event.flat! : 0.0;
    if (pct > 0) {
      emit(state.copyWith(
        discountType: DiscountType.percentage,
        discountValue: pct,
        manualDiscountPct: pct,
        manualDiscountFlat: 0.0,
        clearNetTotalOverride: true,
      ));
    } else if (flat > 0) {
      emit(state.copyWith(
        discountType: DiscountType.fixed,
        discountValue: flat,
        manualDiscountPct: 0.0,
        manualDiscountFlat: flat,
        clearNetTotalOverride: true,
      ));
    } else {
      emit(state.copyWith(
        discountValue: 0.0,
        manualDiscountPct: 0.0,
        manualDiscountFlat: 0.0,
        clearNetTotalOverride: true,
      ));
    }
  }

  void _onPromoUpdated(CartPromoUpdated event, Emitter<CartState> emit) {
    final trimmed = event.code?.trim();
    if (trimmed == null || trimmed.isEmpty || event.discount <= 0) {
      emit(state.copyWith(clearPromo: true, clearNetTotalOverride: true));
    } else {
      emit(state.copyWith(
        promoCode: trimmed,
        promoId: event.promoId,
        promoDiscount: event.discount,
        clearNetTotalOverride: true,
      ));
    }
  }

  void _onLoyaltyRedemptionUpdated(
      CartLoyaltyRedemptionUpdated event, Emitter<CartState> emit) {
    final pts = event.points > 0 ? event.points : 0;
    final rs = event.rupees > 0 ? event.rupees : 0.0;
    emit(state.copyWith(
      loyaltyPointsRedeemed: pts,
      loyaltyDiscountRupees: rs,
      clearNetTotalOverride: true,
    ));
  }

  void _onTipUpdated(CartTipUpdated event, Emitter<CartState> emit) {
    emit(state.copyWith(
      tipAmount: event.amount > 0 ? event.amount : 0.0,
      clearNetTotalOverride: true,
    ));
  }

  void _onAutoRoundOffUpdated(
      CartAutoRoundOffUpdated event, Emitter<CartState> emit) {
    _persistBoolPref(_autoRoundOffKey, event.enabled);
    emit(state.copyWith(isAutoRoundOff: event.enabled));
  }

  void _onNetTotalOverrideUpdated(
      CartNetTotalOverrideUpdated event, Emitter<CartState> emit) {
    final val = event.overrideAmount;
    if (val == null || val.isNaN || val < 0) {
      emit(state.copyWith(clearNetTotalOverride: true));
    } else {
      emit(state.copyWith(netTotalOverride: val));
    }
  }

  void _onAutoSendWhatsAppUpdated(
      CartAutoSendWhatsAppUpdated event, Emitter<CartState> emit) {
    _persistBoolPref(_autoWhatsAppKey, event.enabled);
    emit(state.copyWith(autoSendWhatsApp: event.enabled));
  }

  void _onCustomerDetailsUpdated(
      CartCustomerDetailsUpdated event, Emitter<CartState> emit) {
    emit(state.copyWith(
      customerName: event.name ?? state.customerName,
      customerPhone: event.phone ?? state.customerPhone,
    ));
  }

  void _onNcReasonUpdated(CartNcReasonUpdated event, Emitter<CartState> emit) {
    final trimmed = event.reason?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      emit(state.copyWith(clearNcReason: true));
    } else {
      emit(state.copyWith(ncReason: trimmed));
    }
  }

  void _onGstRateUpdated(CartGstRateUpdated event, Emitter<CartState> emit) {
    emit(state.copyWith(gstRate: event.gstRate));
  }

  void _onTaxInclusiveUpdated(
      CartTaxInclusiveUpdated event, Emitter<CartState> emit) {
    emit(state.copyWith(isTaxInclusive: event.isTaxInclusive));
  }

  void _onGstConfigSynced(
      CartGstConfigSynced event, Emitter<CartState> emit) {
    final norm = event.registrationType.trim().toLowerCase();
    final resolvedType =
        (norm == 'none' || norm == 'composition' || norm == 'regular')
            ? norm
            : 'none';
    final resolvedRate =
        resolvedType == 'regular' && event.gstRate > 0 ? event.gstRate : 0.0;
    if (state.gstRate == resolvedRate &&
        state.isTaxInclusive == event.isTaxInclusive &&
        state.gstRegistrationType == resolvedType) {
      return;
    }
    emit(state.copyWith(
      gstRate: resolvedRate,
      isTaxInclusive: event.isTaxInclusive,
      gstRegistrationType: resolvedType,
    ));
  }

  void _onCustomerOrTableUpdated(
      CartCustomerOrTableUpdated event, Emitter<CartState> emit) {
    emit(state.copyWith(
      customerOrTable: event.customerOrTable,
      tableId: event.tableId,
      clearTableId: event.tableId == null,
    ));
  }

  void _onOrderHeld(CartOrderHeld event, Emitter<CartState> emit) {
    if (state.items.isEmpty) return;

    final targetName = (event.customerOrTable?.trim().isNotEmpty ?? false)
        ? event.customerOrTable!.trim()
        : (state.customerOrTable.trim().isNotEmpty
            ? state.customerOrTable.trim()
            : 'Order #${state.heldOrders.length + 1}');

    final held = HeldOrder(
      id: _uuid.v4(),
      tableOrCustomer: targetName,
      items: List.unmodifiable(state.items),
      timestamp: DateTime.now(),
      subtotal: state.subtotal,
      discountAmount: state.discountAmount,
      tax: state.gstAmount,
      total: state.grandTotal,
    );

    final updatedHeldOrders = List<HeldOrder>.from(state.heldOrders)..add(held);
    _persistHeldOrders(updatedHeldOrders);

    emit(state.copyWith(
      items: const [],
      heldOrders: updatedHeldOrders,
      customerOrTable: '',
      clearTableId: true,
      customerPhone: '',
      customerName: '',
      clearNcReason: true,
      discountValue: 0.0,
      manualDiscountPct: 0.0,
      manualDiscountFlat: 0.0,
      clearPromo: true,
      loyaltyPointsRedeemed: 0,
      loyaltyDiscountRupees: 0.0,
      tipAmount: 0.0,
      clearNetTotalOverride: true,
    ));
  }

  void _onHeldOrderRestored(
      CartHeldOrderRestored event, Emitter<CartState> emit) {
    final matchIndex =
        state.heldOrders.indexWhere((h) => h.id == event.heldOrderId);
    if (matchIndex < 0) return;

    final held = state.heldOrders[matchIndex];
    final updatedHeldOrders = List<HeldOrder>.from(state.heldOrders)
      ..removeAt(matchIndex);

    // If active cart is non-empty, park current cart as a held order so it is not lost
    if (state.items.isNotEmpty) {
      updatedHeldOrders.add(HeldOrder(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        tableOrCustomer: state.customerOrTable.isEmpty
            ? 'Parked Cart'
            : state.customerOrTable,
        items: List<CartItem>.from(state.items),
        timestamp: DateTime.now(),
        subtotal: state.subtotal,
        discountAmount: state.discountAmount,
        tax: state.gstAmount,
        total: state.grandTotal,
      ));
    }
    _persistHeldOrders(updatedHeldOrders);

    emit(state.copyWith(
      items: List<CartItem>.from(held.items),
      heldOrders: updatedHeldOrders,
      customerOrTable: held.tableOrCustomer,
      clearTableId: true,
      discountValue: held.discountAmount > 0 ? held.discountAmount : 0.0,
      discountType: DiscountType.fixed,
      manualDiscountPct: 0.0,
      manualDiscountFlat: held.discountAmount > 0 ? held.discountAmount : 0.0,
      clearPromo: true,
      loyaltyPointsRedeemed: 0,
      loyaltyDiscountRupees: 0.0,
      tipAmount: 0.0,
      clearNetTotalOverride: true,
    ));
  }

  void _onHeldOrderDeleted(
      CartHeldOrderDeleted event, Emitter<CartState> emit) {
    final updatedHeld =
        state.heldOrders.where((h) => h.id != event.heldOrderId).toList();
    _persistHeldOrders(updatedHeld);
    emit(state.copyWith(heldOrders: updatedHeld));
  }

  void _onCartCleared(CartCleared event, Emitter<CartState> emit) {
    emit(state.copyWith(
      items: const [],
      customerOrTable: '',
      clearTableId: true,
      customerPhone: '',
      customerName: '',
      clearNcReason: true,
      discountValue: 0.0,
      manualDiscountPct: 0.0,
      manualDiscountFlat: 0.0,
      clearPromo: true,
      loyaltyPointsRedeemed: 0,
      loyaltyDiscountRupees: 0.0,
      tipAmount: 0.0,
      clearNetTotalOverride: true,
    ));
  }

  bool _areModifiersEqual(
      List<MenuItemModifier> a, List<MenuItemModifier> b) {
    if (a.length != b.length) return false;
    final aIds = a.map((m) => m.id).toSet();
    final bIds = b.map((m) => m.id).toSet();
    return aIds.containsAll(bIds);
  }

  // ─── Convenience Helper Methods for UI ───────────────────────────────

  void addItem(CartItem item) => add(CartItemAdded(item));

  void removeItem(String cartItemId) => add(CartItemRemoved(cartItemId));

  void updateQuantity(String cartItemId, int quantity) =>
      add(CartItemQuantityUpdated(cartItemId, quantity));

  void updateNotes(String cartItemId, String notes) =>
      add(CartItemNotesUpdated(cartItemId, notes));

  void toggleHalf(String lineId) => add(CartItemHalfToggled(lineId));

  void toggleComplimentary(String lineId) =>
      add(CartItemComplimentaryToggled(lineId));

  void cyclePriority(String lineId) => add(CartItemPriorityCycled(lineId));

  void updateItemCustomPrice(String lineId, double? price) =>
      add(CartItemCustomPriceUpdated(lineId, price));

  void updateCustomer({String? name, String? phone}) =>
      add(CartCustomerDetailsUpdated(name: name, phone: phone));

  void setNcReason(String? reason) => add(CartNcReasonUpdated(reason));

  void setPromo({String? code, double discount = 0.0, String? promoId}) =>
      add(CartPromoUpdated(code: code, discount: discount, promoId: promoId));

  void setManualDiscount({double? pct, double? flat}) =>
      add(CartManualDiscountUpdated(pct: pct, flat: flat));

  void setLoyaltyRedemption({int points = 0, double rupees = 0.0}) =>
      add(CartLoyaltyRedemptionUpdated(points: points, rupees: rupees));

  void setTip(double amount) => add(CartTipUpdated(amount));

  void setAutoRoundOff(bool enabled) => add(CartAutoRoundOffUpdated(enabled));

  void setNetTotalOverride(double? override) =>
      add(CartNetTotalOverrideUpdated(override));

  void setAutoSendWhatsApp(bool enabled) =>
      add(CartAutoSendWhatsAppUpdated(enabled));

  void applyDiscount(DiscountType type, double value) =>
      add(CartDiscountApplied(type: type, value: value));

  void removeDiscount() => add(const CartDiscountRemoved());

  void setGstRate(double gstRate) => add(CartGstRateUpdated(gstRate));

  void setTaxInclusive(bool isTaxInclusive) =>
      add(CartTaxInclusiveUpdated(isTaxInclusive));

  void syncGstConfig({
    required double gstRate,
    required bool isTaxInclusive,
    required String registrationType,
  }) =>
      add(CartGstConfigSynced(
        gstRate: gstRate,
        isTaxInclusive: isTaxInclusive,
        registrationType: registrationType,
      ));

  void setCustomerOrTable(String name, {String? tableId}) =>
      add(CartCustomerOrTableUpdated(name, tableId: tableId));

  void holdOrder([String? name]) => add(CartOrderHeld(customerOrTable: name));

  void restoreHeldOrder(String id) => add(CartHeldOrderRestored(id));

  void deleteHeldOrder(String id) => add(CartHeldOrderDeleted(id));

  void clearCart() => add(const CartCleared());
}
