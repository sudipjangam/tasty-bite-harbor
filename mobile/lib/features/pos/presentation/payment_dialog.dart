import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/services/whatsapp_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart'
    show GstRegistrationMode, getDocumentTitle, isMeaningfulGstin, isValidGstin;
import '../bloc/cart_bloc.dart';
import '../data/qsr_order_checkout_service.dart';
import '../models/pos_models.dart';

enum _PaymentStep { checkout, qr, split, payLater, success }

class PaymentDialog extends StatefulWidget {
  final double total;
  final double subtotal;
  final double tax;
  final double discount;
  final List<CartItem> items;
  final String customerOrTable;
  final Future<void> Function(
    PaymentMethod method,
    Map<String, dynamic> paymentDetails,
  ) onPaymentSuccess;

  // Optional Wave 2B parity parameters (all optional for full backward compatibility)
  final String? restaurantId;
  final String? orderMode;
  final String? tableId;
  final String? tableName;
  final String? existingOrderId;
  final String? existingKitchenOrderId;
  final String? initialCustomerMobile;
  final String? initialCustomerName;
  final String? initialNcReason;
  final String? initialPromoCode;
  final String? initialPromoId;
  final double initialPromoDiscount;
  final double initialManualDiscountPct;
  final double initialManualDiscountFlat;
  final int initialLoyaltyPointsRedeemed;
  final double initialLoyaltyDiscount;
  final double initialTipAmount;
  final double? initialNetTotalOverride;
  final double? gstPercent;
  final bool? isTaxInclusive;
  final String? gstRegistrationType;
  final String? initialBuyerGstin;
  final bool? isAutoRoundOff;
  final bool initialAutoSendWhatsApp;
  final VoidCallback? onEditItems;
  final bool useCheckoutService;

  const PaymentDialog({
    super.key,
    required this.total,
    required this.subtotal,
    required this.tax,
    required this.discount,
    required this.items,
    required this.customerOrTable,
    required this.onPaymentSuccess,
    this.restaurantId,
    this.orderMode,
    this.tableId,
    this.tableName,
    this.existingOrderId,
    this.existingKitchenOrderId,
    this.initialCustomerMobile,
    this.initialCustomerName,
    this.initialNcReason,
    this.initialPromoCode,
    this.initialPromoId,
    this.initialPromoDiscount = 0.0,
    this.initialManualDiscountPct = 0.0,
    this.initialManualDiscountFlat = 0.0,
    this.initialLoyaltyPointsRedeemed = 0,
    this.initialLoyaltyDiscount = 0.0,
    this.initialTipAmount = 0.0,
    this.initialNetTotalOverride,
    this.gstPercent,
    this.isTaxInclusive,
    this.gstRegistrationType,
    this.initialBuyerGstin,
    this.isAutoRoundOff,
    this.initialAutoSendWhatsApp = false,
    this.onEditItems,
    this.useCheckoutService = true,
  });

  static Future<void> show(
    BuildContext context, {
    required double total,
    required double subtotal,
    required double tax,
    required double discount,
    required List<CartItem> items,
    required String customerOrTable,
    required Future<void> Function(
      PaymentMethod method,
      Map<String, dynamic> paymentDetails,
    ) onPaymentSuccess,
    String? restaurantId,
    String? orderMode,
    String? tableId,
    String? tableName,
    String? existingOrderId,
    String? existingKitchenOrderId,
    String? initialCustomerMobile,
    String? initialCustomerName,
    String? initialNcReason,
    String? initialPromoCode,
    String? initialPromoId,
    double initialPromoDiscount = 0.0,
    double initialManualDiscountPct = 0.0,
    double initialManualDiscountFlat = 0.0,
    int initialLoyaltyPointsRedeemed = 0,
    double initialLoyaltyDiscount = 0.0,
    double initialTipAmount = 0.0,
    double? initialNetTotalOverride,
    double? gstPercent,
    bool? isTaxInclusive,
    String? gstRegistrationType,
    String? initialBuyerGstin,
    bool? isAutoRoundOff,
    bool initialAutoSendWhatsApp = false,
    VoidCallback? onEditItems,
    bool useCheckoutService = true,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PaymentDialog(
        total: total,
        subtotal: subtotal,
        tax: tax,
        discount: discount,
        items: items,
        customerOrTable: customerOrTable,
        onPaymentSuccess: onPaymentSuccess,
        restaurantId: restaurantId,
        orderMode: orderMode,
        tableId: tableId,
        tableName: tableName,
        existingOrderId: existingOrderId,
        existingKitchenOrderId: existingKitchenOrderId,
        initialCustomerMobile: initialCustomerMobile,
        initialCustomerName: initialCustomerName,
        initialNcReason: initialNcReason,
        initialPromoCode: initialPromoCode,
        initialPromoId: initialPromoId,
        initialPromoDiscount: initialPromoDiscount,
        initialManualDiscountPct: initialManualDiscountPct,
        initialManualDiscountFlat: initialManualDiscountFlat,
        initialLoyaltyPointsRedeemed: initialLoyaltyPointsRedeemed,
        initialLoyaltyDiscount: initialLoyaltyDiscount,
        initialTipAmount: initialTipAmount,
        initialNetTotalOverride: initialNetTotalOverride,
        gstPercent: gstPercent,
        isTaxInclusive: isTaxInclusive,
        gstRegistrationType: gstRegistrationType,
        initialBuyerGstin: initialBuyerGstin,
        isAutoRoundOff: isAutoRoundOff,
        initialAutoSendWhatsApp: initialAutoSendWhatsApp,
        onEditItems: onEditItems,
        useCheckoutService: useCheckoutService,
      ),
    );
  }

  @override
  State<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<PaymentDialog> {
  static const _navy = Color(0xFF0F172A);
  static const _emerald = Color(0xFF16A34A);
  static const _emeraldBright = Color(0xFF10B981);
  static const _blue = Color(0xFF2563EB);
  static const _amber = Color(0xFFD97706);

  final _checkoutService = QsrOrderCheckoutService();

  late final String _billNumber;
  late List<CartItem> _items;
  late double _gstPercent;
  late String _gstRegistrationType;
  late bool _isTaxInclusive;
  late bool _isAutoRoundOff;
  bool _showRoundOffDetails = false;

  _PaymentStep _step = _PaymentStep.checkout;
  String _settledMethodKey = 'cash';
  PaymentMethod _settledPaymentMethodEnum = PaymentMethod.cash;
  bool _isProcessing = false;
  bool _savedOffline = false;
  bool _whatsappSent = false;
  bool _isPrinting = false;
  bool _isSendingWhatsApp = false;
  bool _onSuccessInvoked = false;
  int _loyaltyPointsEarned = 0;
  String? _settledOrderId;
  Map<String, dynamic> _finalDetails = const {};

  // Inline item price editing
  String? _editingItemId;
  final TextEditingController _itemPriceController = TextEditingController();

  // Net total override
  bool _editingNetTotal = false;
  double? _netTotalOverride;
  final TextEditingController _netOverrideController = TextEditingController();

  // Customer & Loyalty
  late final TextEditingController _mobileController;
  late final TextEditingController _nameController;
  late final TextEditingController _buyerGstinController;
  String? _buyerGstinError;
  Timer? _loyaltyDebounce;
  bool _isLookingUpLoyalty = false;
  String? _lastLookedUpPhone;
  CustomerLoyaltyLookupResult? _loyaltyResult;
  int _loyaltyPointsRedeemed = 0;
  double _loyaltyDiscountRupees = 0.0;
  bool _autoSendWhatsApp = false;

  // Promo & Discounts
  late final TextEditingController _promoController;
  bool _isValidatingPromo = false;
  String? _promoCode;
  String? _promoId;
  String? _promoLabel;
  double _promoDiscount = 0.0;
  String? _promoError;
  bool _promoIsNetworkError = false;

  late final TextEditingController _discountPctController;
  late final TextEditingController _discountFlatController;
  double _manualDiscountPct = 0.0;
  double _manualDiscountFlat = 0.0;
  bool _syncingDiscountFields = false;

  // Tip / Gratuity
  double _tipAmount = 0.0;
  String _selectedTipChip = 'none'; // none|20|50|100|5%|10%|custom
  final TextEditingController _customTipController = TextEditingController();

  // NC state
  bool _showNcPicker = false;
  String _ncReason = ncReasons.first.value;

  // Split payment controllers
  final TextEditingController _splitCashController = TextEditingController();
  final TextEditingController _splitUpiController = TextEditingController();
  final TextEditingController _splitCardController = TextEditingController();

  // Pay later validation message
  String? _payLaterError;

  @override
  void initState() {
    super.initState();
    _billNumber = (DateTime.now().millisecondsSinceEpoch % 1000000)
        .toString()
        .padLeft(6, '0');
    _items = List<CartItem>.from(widget.items);

    // Resolve GST mode & rate without breaking legacy callers passing explicit gstPercent or tax > 0
    final access = AccessController();
    final explicitReg = widget.gstRegistrationType?.trim().toLowerCase();
    final hasValidExplicitReg = explicitReg == 'none' ||
        explicitReg == 'composition' ||
        explicitReg == 'regular';
    if (hasValidExplicitReg) {
      _gstRegistrationType = explicitReg!;
    } else if (widget.gstPercent != null) {
      _gstRegistrationType = widget.gstPercent! > 0 ? 'regular' : 'none';
    } else if (widget.tax > 0) {
      _gstRegistrationType = 'regular';
    } else {
      _gstRegistrationType = access.gstRegistrationType;
    }

    _isTaxInclusive = widget.isTaxInclusive ??
        ((hasValidExplicitReg || widget.gstPercent != null || widget.tax > 0)
            ? false
            : access.pricesIncludeTax);

    if (_gstRegistrationType != 'regular') {
      _gstPercent = 0.0;
    } else if (widget.gstPercent != null) {
      _gstPercent = widget.gstPercent!;
    } else if (widget.tax > 0) {
      final base = math.max(0.0, widget.subtotal - widget.discount);
      if (base > 0) {
        _gstPercent = _isTaxInclusive
            ? ((widget.tax / math.max(0.01, base - widget.tax)) * 100.0)
            : ((widget.tax / base) * 100.0);
        _gstPercent = (_gstPercent * 100).roundToDouble() / 100.0;
      } else {
        _gstPercent = 0.0;
      }
    } else {
      _gstPercent = access.effectiveGstPercent;
    }

    _isAutoRoundOff = widget.isAutoRoundOff ??
        (widget.items.isNotEmpty ||
            (widget.total - widget.total.roundToDouble()).abs() < 0.005);

    _netTotalOverride = widget.initialNetTotalOverride;
    if (_netTotalOverride != null) {
      _netOverrideController.text = _netTotalOverride!.toStringAsFixed(2);
    }

    // Customer
    _mobileController =
        TextEditingController(text: widget.initialCustomerMobile ?? '');
    _nameController =
        TextEditingController(text: widget.initialCustomerName ?? '');
    _buyerGstinController = TextEditingController(
      text: (widget.initialBuyerGstin ?? '').trim().toUpperCase(),
    );
    _autoSendWhatsApp =
        widget.initialAutoSendWhatsApp && _normalizedMobile.length >= 10;

    // Promo & manual discounts
    _promoCode = widget.initialPromoCode;
    _promoId = widget.initialPromoId;
    _promoDiscount = widget.initialPromoDiscount;
    _promoController = TextEditingController(text: widget.initialPromoCode ?? '');

    if (widget.initialManualDiscountPct > 0) {
      _manualDiscountPct = widget.initialManualDiscountPct;
    } else if (widget.initialManualDiscountFlat > 0) {
      _manualDiscountFlat = widget.initialManualDiscountFlat;
    } else if (widget.initialPromoDiscount <= 0 &&
        widget.initialLoyaltyDiscount <= 0 &&
        widget.discount > 0) {
      _manualDiscountFlat = widget.discount;
    }

    _discountPctController = TextEditingController(
      text: _manualDiscountPct > 0 ? _fmtNum(_manualDiscountPct) : '',
    );
    _discountFlatController = TextEditingController(
      text: _manualDiscountFlat > 0 ? _fmtNum(_manualDiscountFlat) : '',
    );

    // Loyalty
    _loyaltyPointsRedeemed = widget.initialLoyaltyPointsRedeemed;
    _loyaltyDiscountRupees = widget.initialLoyaltyDiscount;

    // Tip
    _tipAmount = widget.initialTipAmount;
    if (_tipAmount > 0) {
      if ((_tipAmount - 20).abs() < 0.01) {
        _selectedTipChip = '20';
      } else if ((_tipAmount - 50).abs() < 0.01) {
        _selectedTipChip = '50';
      } else if ((_tipAmount - 100).abs() < 0.01) {
        _selectedTipChip = '100';
      } else {
        _selectedTipChip = 'custom';
        _customTipController.text = _fmtNum(_tipAmount);
      }
    }

    // NC
    if (widget.initialNcReason != null &&
        widget.initialNcReason!.trim().isNotEmpty) {
      _ncReason = widget.initialNcReason!.trim();
    }
    if (_effectiveOrderMode == 'nc') {
      _showNcPicker = true;
    }

    _mobileController.addListener(_onMobileChanged);
    _splitCashController.addListener(() {
      if (mounted) setState(() {});
    });
    _splitUpiController.addListener(() {
      if (mounted) setState(() {});
    });
    _splitCardController.addListener(() {
      if (mounted) setState(() {});
    });

    if (_normalizedMobile.length >= 10) {
      _scheduleLoyaltyLookup(_normalizedMobile);
    }
  }

  @override
  void dispose() {
    _loyaltyDebounce?.cancel();
    _itemPriceController.dispose();
    _netOverrideController.dispose();
    _mobileController.removeListener(_onMobileChanged);
    _mobileController.dispose();
    _nameController.dispose();
    _buyerGstinController.dispose();
    _promoController.dispose();
    _discountPctController.dispose();
    _discountFlatController.dispose();
    _customTipController.dispose();
    _splitCashController.dispose();
    _splitUpiController.dispose();
    _splitCardController.dispose();
    super.dispose();
  }

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  String get _effectiveRestaurantId {
    final explicit = widget.restaurantId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return AccessController().restaurantId?.trim() ?? '';
  }

  String get _restaurantName {
    final n = AccessController().restaurantName?.trim();
    return (n != null && n.isNotEmpty) ? n : 'SwadeshiPOS';
  }

  String get _effectiveOrderMode {
    final explicit = widget.orderMode?.trim().toLowerCase();
    if (explicit != null && explicit.isNotEmpty) {
      return QsrOrderCheckoutService.normalizeKitchenOrderType(explicit);
    }
    final label = widget.customerOrTable.trim().toLowerCase();
    if (label == 'nc' || label.contains('non-chargeable')) return 'nc';
    if (label.contains('takeaway')) return 'takeaway';
    if (label.contains('delivery')) return 'delivery';
    return 'dine_in';
  }

  String get _effectiveTableName {
    if (widget.tableName != null && widget.tableName!.trim().isNotEmpty) {
      return widget.tableName!.trim();
    }
    return widget.customerOrTable.trim();
  }

  String get _displayHeaderContext {
    final label = _effectiveTableName.isNotEmpty
        ? _effectiveTableName
        : 'Walk-in Customer';
    final count = _totalItemCount;
    return '$label • $count ${count == 1 ? 'item' : 'items'}';
  }

  int get _totalItemCount {
    if (_items.isEmpty) return 0;
    return _items.fold<int>(0, (sum, i) => sum + i.quantity);
  }

  String get _normalizedMobile =>
      QsrOrderCheckoutService.normalizePhone(_mobileController.text);

  double get _effectiveSubtotal {
    if (_items.isNotEmpty) {
      return _items.fold(0.0, (sum, i) => sum + i.totalPrice);
    }
    return widget.subtotal;
  }

  CalculatedOrderTotals get _totals {
    final isNcMode = _showNcPicker;
    return calculateOrderTotals(
      subtotal: _effectiveSubtotal,
      promoDiscount: _promoDiscount,
      manualDiscountPct: _manualDiscountPct,
      manualDiscountFlat: _manualDiscountFlat,
      loyaltyDiscount: _loyaltyDiscountRupees,
      tipAmount: _tipAmount,
      isAutoRoundOff: _isAutoRoundOff,
      gstPercent: _gstPercent,
      isTaxInclusive: _isTaxInclusive,
      registrationType: _gstRegistrationType,
      netTotalOverride: _netTotalOverride,
      isNonChargeable: isNcMode,
    );
  }

  /// Totals calculated WITHOUT NC zeroing (for printing original bill / showing struck-through value).
  CalculatedOrderTotals get _baseTotals => calculateOrderTotals(
        subtotal: _effectiveSubtotal,
        promoDiscount: _promoDiscount,
        manualDiscountPct: _manualDiscountPct,
        manualDiscountFlat: _manualDiscountFlat,
        loyaltyDiscount: _loyaltyDiscountRupees,
        tipAmount: _tipAmount,
        isAutoRoundOff: _isAutoRoundOff,
        gstPercent: _gstPercent,
        isTaxInclusive: _isTaxInclusive,
        registrationType: _gstRegistrationType,
        netTotalOverride: _netTotalOverride,
        isNonChargeable: false,
      );

  double get _splitTotal {
    final cash = double.tryParse(_splitCashController.text) ?? 0.0;
    final upi = double.tryParse(_splitUpiController.text) ?? 0.0;
    final card = double.tryParse(_splitCardController.text) ?? 0.0;
    return cash + upi + card;
  }

  double get _splitRemaining => _baseTotals.total - _splitTotal;

  void _onMobileChanged() {
    final digits = _normalizedMobile;
    if (digits.length < 10 && _autoSendWhatsApp) {
      _autoSendWhatsApp = false;
    }
    if (mounted) setState(() {});

    if (digits.length >= 10) {
      _scheduleLoyaltyLookup(digits);
    } else {
      _loyaltyDebounce?.cancel();
      if (_loyaltyResult != null ||
          _loyaltyPointsRedeemed > 0 ||
          _loyaltyDiscountRupees > 0) {
        setState(() {
          _loyaltyResult = null;
          _lastLookedUpPhone = null;
          _loyaltyPointsRedeemed = 0;
          _loyaltyDiscountRupees = 0.0;
          _netTotalOverride = null;
        });
      }
    }
  }

  void _scheduleLoyaltyLookup(String digits) {
    final last10 =
        digits.length > 10 ? digits.substring(digits.length - 10) : digits;
    if (_lastLookedUpPhone == last10) return;

    _loyaltyDebounce?.cancel();
    _loyaltyDebounce = Timer(const Duration(milliseconds: 420), () {
      _performLoyaltyLookup(last10);
    });
  }

  Future<void> _performLoyaltyLookup(String digits) async {
    final rid = _effectiveRestaurantId;
    if (rid.isEmpty) return;
    if (!mounted) return;
    setState(() {
      _isLookingUpLoyalty = true;
      _lastLookedUpPhone = digits;
    });

    final result = await _checkoutService.lookupCustomerLoyalty(rid, digits);
    if (!mounted) return;

    setState(() {
      _isLookingUpLoyalty = false;
      _loyaltyResult = result;
      if (result.found &&
          result.customer != null &&
          result.customer!.name.trim().isNotEmpty &&
          _nameController.text.trim().isEmpty) {
        _nameController.text = result.customer!.name.trim();
      }
      if (!result.found) {
        _loyaltyPointsRedeemed = 0;
        _loyaltyDiscountRupees = 0.0;
      }
    });
  }

  void _applyLoyaltyRedemption(int maxPts) {
    final res = _loyaltyResult;
    if (res == null || maxPts <= 0) return;
    final rupees = res.pointsToRupees(maxPts);
    setState(() {
      _loyaltyPointsRedeemed = maxPts;
      _loyaltyDiscountRupees = rupees;
      _netTotalOverride = null;
      _editingNetTotal = false;
    });
  }

  void _removeLoyaltyRedemption() {
    setState(() {
      _loyaltyPointsRedeemed = 0;
      _loyaltyDiscountRupees = 0.0;
      _netTotalOverride = null;
    });
  }

  Future<void> _applyPromoCode() async {
    final code = _promoController.text.trim();
    if (code.isEmpty) {
      setState(() {
        _promoError = 'Enter a promo code';
        _promoIsNetworkError = false;
      });
      return;
    }
    final rid = _effectiveRestaurantId;
    if (rid.isEmpty) {
      setState(() {
        _promoError = 'Restaurant not loaded — cannot validate promo';
        _promoIsNetworkError = true;
      });
      return;
    }

    setState(() {
      _isValidatingPromo = true;
      _promoError = null;
      _promoIsNetworkError = false;
    });

    final res = await _checkoutService.validatePromoCode(
      restaurantId: rid,
      code: code,
      subtotal: _effectiveSubtotal,
    );
    if (!mounted) return;

    if (res.valid) {
      setState(() {
        _isValidatingPromo = false;
        _promoCode = res.code ?? code.toUpperCase();
        _promoId = res.campaignId;
        _promoLabel = res.name;
        _promoDiscount = res.calculatedDiscount;
        _promoError = null;
        _promoIsNetworkError = false;
        _netTotalOverride = null;
      });
    } else {
      setState(() {
        _isValidatingPromo = false;
        _promoError = res.error ??
            (res.isNetworkError
                ? 'Network error — could not verify promo code'
                : 'Invalid or expired promo code');
        _promoIsNetworkError = res.isNetworkError;
      });
    }
  }

  void _clearPromo() {
    setState(() {
      _promoController.clear();
      _promoCode = null;
      _promoId = null;
      _promoLabel = null;
      _promoDiscount = 0.0;
      _promoError = null;
      _promoIsNetworkError = false;
      _netTotalOverride = null;
    });
  }

  void _onDiscountPctChanged(String val) {
    if (_syncingDiscountFields) return;
    _syncingDiscountFields = true;
    final parsed = double.tryParse(val.trim()) ?? 0.0;
    final clamped = parsed.clamp(0.0, 100.0);
    if (clamped > 0 && _discountFlatController.text.isNotEmpty) {
      _discountFlatController.clear();
    }
    setState(() {
      _manualDiscountPct = clamped;
      if (clamped > 0) _manualDiscountFlat = 0.0;
      _netTotalOverride = null;
    });
    _syncingDiscountFields = false;
  }

  void _onDiscountFlatChanged(String val) {
    if (_syncingDiscountFields) return;
    _syncingDiscountFields = true;
    final parsed = double.tryParse(val.trim()) ?? 0.0;
    final clamped = math.max(0.0, parsed);
    if (clamped > 0 && _discountPctController.text.isNotEmpty) {
      _discountPctController.clear();
    }
    setState(() {
      _manualDiscountFlat = clamped;
      if (clamped > 0) _manualDiscountPct = 0.0;
      _netTotalOverride = null;
    });
    _syncingDiscountFields = false;
  }

  void _selectDiscountChip(double? pct) {
    _syncingDiscountFields = true;
    _discountFlatController.clear();
    if (pct == null || pct <= 0) {
      _discountPctController.clear();
      setState(() {
        _manualDiscountPct = 0.0;
        _manualDiscountFlat = 0.0;
        _netTotalOverride = null;
      });
    } else {
      _discountPctController.text = _fmtNum(pct);
      setState(() {
        _manualDiscountPct = pct;
        _manualDiscountFlat = 0.0;
        _netTotalOverride = null;
      });
    }
    _syncingDiscountFields = false;
  }

  void _selectTipChip(String chip) {
    final t = _baseTotals;
    final baseForPct =
        t.netTaxableAmount > 0 ? t.netTaxableAmount : _effectiveSubtotal;
    setState(() {
      _selectedTipChip = chip;
      switch (chip) {
        case 'none':
          _tipAmount = 0.0;
          _customTipController.clear();
          break;
        case '20':
          _tipAmount = 20.0;
          break;
        case '50':
          _tipAmount = 50.0;
          break;
        case '100':
          _tipAmount = 100.0;
          break;
        case '5%':
          _tipAmount = ((baseForPct * 0.05) * 100).roundToDouble() / 100.0;
          break;
        case '10%':
          _tipAmount = ((baseForPct * 0.10) * 100).roundToDouble() / 100.0;
          break;
        case 'custom':
          _tipAmount = double.tryParse(_customTipController.text.trim()) ?? 0.0;
          break;
      }
      _netTotalOverride = null;
    });
  }

  void _startEditItemPrice(CartItem item) {
    setState(() {
      _editingItemId = item.id;
      final currentBase = item.customPrice ?? item.price;
      _itemPriceController.text = _fmtNum(currentBase);
    });
  }

  void _saveEditItemPrice(CartItem item) {
    final raw = _itemPriceController.text.trim();
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed < 0) {
      _showSnack('Enter a valid non-negative price', isError: true);
      return;
    }
    setState(() {
      _items = _items.map((it) {
        if (it.id != item.id) return it;
        final orig = it.originalPrice ?? it.price;
        final isSameAsOrig = (parsed - orig).abs() < 0.005;
        return it.copyWith(
          originalPrice: orig,
          customPrice: isSameAsOrig ? null : parsed,
          clearCustomPrice: isSameAsOrig,
        );
      }).toList();
      _editingItemId = null;
      _netTotalOverride = null;
    });
  }

  void _resetItemPrice(CartItem item) {
    setState(() {
      _items = _items.map((it) {
        if (it.id != item.id) return it;
        return it.copyWith(clearCustomPrice: true);
      }).toList();
      _editingItemId = null;
      _netTotalOverride = null;
    });
  }

  void _applyNetOverride() {
    final raw = _netOverrideController.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _netTotalOverride = null;
        _editingNetTotal = false;
      });
      return;
    }
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed < 0) {
      _showSnack('Enter a valid override amount', isError: true);
      return;
    }
    setState(() {
      _netTotalOverride = parsed;
      _editingNetTotal = false;
    });
  }

  String? _buildUpiString() {
    final vpa = AccessController().restaurantUpiVpa?.trim();
    if (vpa == null || vpa.isEmpty) return null;
    final amountStr = _baseTotals.total.toStringAsFixed(2);
    final payeeName = Uri.encodeComponent(_restaurantName);
    return 'upi://pay?pa=$vpa&pn=$payeeName&am=$amountStr&cu=INR';
  }

  PaymentMethod _mapMethodEnum(String methodKey) {
    switch (methodKey) {
      case 'upi':
        return PaymentMethod.upi;
      case 'card':
        return PaymentMethod.card;
      case 'split':
        return PaymentMethod.split;
      default:
        return PaymentMethod.cash;
    }
  }

  Future<void> _settleWithMethod(String methodKey) async {
    if (_isProcessing) return;

    final isNc = methodKey == 'nc';
    final isPayLater = methodKey == 'pay_later';
    final isSplit = methodKey == 'split';

    if (isPayLater) {
      if (_nameController.text.trim().isEmpty) {
        setState(() => _payLaterError = 'Customer name is required for Pay Later');
        return;
      }
      if (_normalizedMobile.length < 10) {
        setState(() =>
            _payLaterError = 'Valid 10-digit mobile number is required for Pay Later');
        return;
      }
      setState(() => _payLaterError = null);
    }

    if (isSplit && _splitRemaining.abs() >= 0.01) {
      _showSnack(
        'Split amounts must match ₹${_baseTotals.total.toStringAsFixed(2)}',
        isError: true,
      );
      return;
    }

    final showBuyerGstinField = _gstRegistrationType == 'regular' &&
        AccessController().showBuyerGstinOnPos;
    final cleanedBuyerGstin = _buyerGstinController.text.trim().toUpperCase();
    if (!isNc &&
        showBuyerGstinField &&
        cleanedBuyerGstin.isNotEmpty &&
        !isValidGstin(cleanedBuyerGstin)) {
      setState(
        () => _buyerGstinError = 'Enter a valid 15-character GSTIN',
      );
      _showSnack('Invalid Buyer GSTIN format', isError: true);
      return;
    }

    setState(() => _isProcessing = true);

    try {
      final totals = isNc ? _totals : _baseTotals;
      final finalTotal = isNc ? 0.0 : totals.total;
      final cleanMobile = _normalizedMobile;
      final customerName = _nameController.text.trim();
      final customerId = _loyaltyResult?.customer?.id;
      final shouldAutoWa =
          _autoSendWhatsApp && cleanMobile.length >= 10 && !isNc;

      List<Map<String, dynamic>>? splitPayments;
      Map<String, double>? splitDetails;
      if (isSplit) {
        final cash = double.tryParse(_splitCashController.text) ?? 0.0;
        final upi = double.tryParse(_splitUpiController.text) ?? 0.0;
        final card = double.tryParse(_splitCardController.text) ?? 0.0;
        splitDetails = {'cash': cash, 'upi': upi, 'card': card};
        splitPayments = [
          if (cash > 0) {'method': 'cash', 'amount': cash},
          if (upi > 0) {'method': 'upi', 'amount': upi},
          if (card > 0) {'method': 'card', 'amount': card},
        ];
      }

      final methodEnum = _mapMethodEnum(methodKey);
      final details = <String, dynamic>{
        'billNumber': _billNumber,
        'method': methodKey,
        'paymentMethod': methodKey,
        'orderMode': isNc ? 'nc' : _effectiveOrderMode,
        'total': finalTotal,
        'subtotal': totals.subtotal,
        'tax': totals.taxAmount,
        'cgst': totals.cgstAmount,
        'sgst': totals.sgstAmount,
        'gstRegistrationType': _gstRegistrationType,
        'pricesIncludeTax': _isTaxInclusive,
        'documentTitle': getDocumentTitle(
          GstRegistrationMode.fromDb(
            _gstRegistrationType,
            gstin: AccessController().restaurantGstin,
          ),
        ),
        if (_gstRegistrationType == 'regular') 'gstRate': _gstPercent,
        if (_gstRegistrationType == 'regular' && cleanedBuyerGstin.isNotEmpty)
          'buyerGstin': cleanedBuyerGstin,
        'discount': totals.totalDiscountAmount,
        'promoDiscount': totals.promoDiscountAmount,
        'manualDiscount': totals.manualDiscountAmount,
        'loyaltyDiscount': totals.loyaltyDiscountAmount,
        'promoCode': _promoCode,
        'promoId': _promoId,
        'tipAmount': totals.tipAmount,
        'roundOffAmount': totals.roundOffAmount,
        'customAdjustmentAmount': totals.customAdjustmentAmount,
        'netTotalOverride': _netTotalOverride,
        'customerOrTable': widget.customerOrTable,
        'customerName': customerName,
        'customerMobile': cleanMobile,
        'customerId': customerId,
        'loyaltyPointsRedeemed': isNc ? 0 : _loyaltyPointsRedeemed,
        'autoSendWhatsApp': shouldAutoWa,
        if (isNc) 'ncReason': _ncReason,
        'splitDetails': ?splitDetails,
        'splitPayments': ?splitPayments,
        'timestamp': DateTime.now().toIso8601String(),
        'settledByService': false,
      };

      bool savedOffline = false;
      bool whatsappSent = false;
      int loyaltyEarned = 0;
      String? orderId = widget.existingOrderId;

      final rid = _effectiveRestaurantId;
      if (widget.useCheckoutService && rid.isNotEmpty) {
        final result = await _checkoutService.settleOrder(
          restaurantId: rid,
          items: _items,
          paymentMethod: methodKey,
          orderMode: isNc ? 'nc' : _effectiveOrderMode,
          subtotal: totals.subtotal,
          finalTotal: finalTotal,
          discountAmount: totals.totalDiscountAmount,
          promoDiscountAmount: totals.promoDiscountAmount,
          manualDiscountAmount: totals.manualDiscountAmount,
          loyaltyDiscountAmount: totals.loyaltyDiscountAmount,
          taxAmount: totals.taxAmount,
          gstRate:
              (!isNc && _gstRegistrationType == 'regular') ? _gstPercent : 0.0,
          gstRegistrationType: _gstRegistrationType,
          pricesIncludeTax: _isTaxInclusive,
          buyerGstin: (!isNc &&
                  _gstRegistrationType == 'regular' &&
                  cleanedBuyerGstin.isNotEmpty)
              ? cleanedBuyerGstin
              : null,
          tipAmount: totals.tipAmount,
          roundOffAmount: totals.roundOffAmount,
          customAdjustmentAmount: totals.customAdjustmentAmount,
          tableId: widget.tableId,
          tableName: _effectiveTableName,
          customerName: customerName.isNotEmpty ? customerName : null,
          customerPhone: cleanMobile.isNotEmpty ? cleanMobile : null,
          customerId: customerId,
          serverName: AccessController().serverName,
          ncReason: isNc ? _ncReason : null,
          existingOrderId: widget.existingOrderId,
          existingKitchenOrderId: widget.existingKitchenOrderId,
          billNumber: _billNumber,
          splitPayments: splitPayments,
          promoId: isNc ? null : _promoId,
          promoCode: isNc ? null : _promoCode,
          loyaltyPointsRedeemed: isNc ? 0 : _loyaltyPointsRedeemed,
          autoSendWhatsApp: shouldAutoWa,
          onLoyaltyEarned: (earned) {
            if (!mounted || earned <= 0) return;
            setState(() {
              _loyaltyPointsEarned = earned;
              _finalDetails['loyaltyPointsEarned'] = earned;
            });
          },
          onWhatsAppResult: (sent) {
            if (!mounted) return;
            setState(() {
              _whatsappSent = _whatsappSent || sent;
              _finalDetails['whatsappSent'] = _whatsappSent;
            });
          },
        );

        if (!result.success) {
          throw Exception(result.error ?? 'Settlement failed');
        }

        savedOffline = result.queuedOffline;
        whatsappSent = result.whatsappSent;
        loyaltyEarned = result.loyaltyPointsEarned;
        orderId = result.orderId;

        details['settledByService'] = true;
        details['offlineQueued'] = savedOffline;
        details['orderId'] = result.orderId;
        details['kitchenOrderId'] = result.kitchenOrderId;
        details['txnId'] = result.txnId;
        details['orderNumber'] = result.orderNumber;
        details['whatsappSent'] = whatsappSent;
        details['loyaltyPointsEarned'] = loyaltyEarned;
        details['loyaltyPointsRedeemed'] = result.loyaltyPointsRedeemed;
      }

      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _settledMethodKey = methodKey;
        _settledPaymentMethodEnum = methodEnum;
        _savedOffline = savedOffline;
        _whatsappSent = whatsappSent;
        _loyaltyPointsEarned = loyaltyEarned;
        _settledOrderId = orderId;
        _finalDetails = details;
        _step = _PaymentStep.success;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnack('Payment failed: $e', isError: true);
    }
  }

  Future<void> _ensureOnPaymentSuccessInvoked() async {
    if (_onSuccessInvoked) return;
    _onSuccessInvoked = true;
    try {
      await widget.onPaymentSuccess(_settledPaymentMethodEnum, _finalDetails);
    } catch (e) {
      debugPrint('[PaymentDialog] onPaymentSuccess callback error: $e');
    }
  }

  Future<void> _finishAndClose() async {
    await _ensureOnPaymentSuccessInvoked();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<bool> _triggerReceiptPrint({String? paymentMethodOverride}) async {
    if (_isPrinting) return false;
    setState(() => _isPrinting = true);
    try {
      final service = ThermalPrinterService();
      final access = AccessController();
      final isNc = paymentMethodOverride == 'nc' ||
          (_step == _PaymentStep.success && _settledMethodKey == 'nc') ||
          _showNcPicker;
      final t = isNc ? _totals : _baseTotals;

      final itemsMap = _items.isNotEmpty
          ? _items
              .map(
                (i) => {
                  'name': i.name,
                  'qty': i.quantity,
                  'rate': i.effectiveUnitPrice,
                  'price': i.unitPrice,
                  'custom_price': i.customPrice,
                  'is_complimentary': i.isComplimentary,
                  'notes': i.notes,
                  'amount': i.totalPrice,
                },
              )
              .toList()
          : <Map<String, dynamic>>[
              {
                'name': _effectiveTableName.isNotEmpty
                    ? _effectiveTableName
                    : 'Order Total',
                'qty': 1,
                'rate': t.subtotal,
                'price': t.subtotal,
                'amount': t.subtotal,
              },
            ];

      final gstMode = GstRegistrationMode.fromDb(
        _gstRegistrationType,
        gstin: access.restaurantGstin,
      );
      final isRegularGst = gstMode == GstRegistrationMode.regular;
      final cleanedBuyerGstin = _buyerGstinController.text.trim().toUpperCase();
      final bytes = service.buildReceiptBytes(
        restaurantName: _restaurantName,
        restaurantAddress: access.restaurantAddress,
        restaurantPhone: access.restaurantPhone,
        restaurantGstin: gstMode != GstRegistrationMode.none &&
                isMeaningfulGstin(access.restaurantGstin)
            ? access.restaurantGstin
            : null,
        documentTitle: getDocumentTitle(gstMode),
        gstRegistrationType: gstMode.dbValue,
        buyerGstin: isRegularGst && cleanedBuyerGstin.isNotEmpty
            ? cleanedBuyerGstin
            : null,
        gstRate: isRegularGst && _gstPercent > 0 ? _gstPercent : null,
        orderNumber: _billNumber,
        tableName: _effectiveTableName,
        customerName: _nameController.text.trim(),
        customerMobile: _normalizedMobile,
        serverName: access.serverName ?? 'Staff',
        orderDate: DateTime.now(),
        items: itemsMap,
        subtotal: t.subtotal,
        discount: t.totalDiscountAmount,
        promoDiscount: t.promoDiscountAmount,
        manualDiscount: t.manualDiscountAmount,
        loyaltyDiscount: t.loyaltyDiscountAmount,
        tax: isRegularGst ? t.taxAmount : 0.0,
        cgst: isRegularGst ? t.cgstAmount : 0.0,
        sgst: isRegularGst ? t.sgstAmount : 0.0,
        tipAmount: t.tipAmount,
        roundOff: t.roundOffAmount,
        customAdjustment: t.customAdjustmentAmount,
        paymentMethod: paymentMethodOverride ??
            (_step == _PaymentStep.success
                ? _settledMethodKey.replaceAll('_', ' ')
                : 'PREVIEW'),
        total: isNc ? 0.0 : t.total,
        upiId: access.restaurantUpiVpa,
      );

      final ok = await service.printBuffer(bytes: bytes);
      if (mounted) {
        _showSnack(
          ok
              ? 'Receipt sent to printer'
              : 'Failed to print receipt. Check printer connection.',
          isError: !ok,
        );
      }
      return ok;
    } catch (e) {
      debugPrint('[PaymentDialog] Receipt print error: $e');
      if (mounted) {
        _showSnack('Print error: $e', isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  Future<void> _sendWhatsAppBill() async {
    final phone = _normalizedMobile;
    if (phone.length < 10) {
      _showSnack('Enter a valid 10-digit mobile number first', isError: true);
      return;
    }
    setState(() => _isSendingWhatsApp = true);
    final isNc = _settledMethodKey == 'nc';
    final ok = await WhatsAppBillService.sendOrderBill(
      phone: phone,
      total: isNc ? 0.0 : _baseTotals.total,
      customerName: _nameController.text.trim(),
      orderId: _settledOrderId ?? widget.existingOrderId ?? _billNumber,
    );
    if (!mounted) return;
    setState(() {
      _isSendingWhatsApp = false;
      if (ok) _whatsappSent = true;
    });
    _showSnack(
      ok
          ? 'WhatsApp bill sent to $phone'
          : 'Could not send WhatsApp bill (check connection/config)',
      isError: !ok,
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.destructive : _emerald,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isWide = screenWidth >= 700;
    final surfaceBg = isDark ? AppColors.cardDark : Colors.white;
    final bodyBg = isDark ? AppColors.bgDark : const Color(0xFFF8FAFC);
    final textCol = isDark ? AppColors.textDark : _navy;
    final mutedCol =
        isDark ? AppColors.textMutedDark : const Color(0xFF64748B);
    final borderCol =
        isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return PopScope(
      canPop: _step != _PaymentStep.success && !_isProcessing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step == _PaymentStep.success && !_isProcessing) {
          _finishAndClose();
        }
      },
      child: Dialog(
        backgroundColor: surfaceBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: EdgeInsets.symmetric(
          horizontal: isWide ? 24 : 10,
          vertical: isWide ? 20 : 12,
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: _step == _PaymentStep.success
                ? 440
                : (_step == _PaymentStep.checkout && isWide ? 940 : 520),
            maxHeight: screenHeight * 0.92,
          ),
          child: switch (_step) {
            _PaymentStep.success => _buildSuccessView(isDark, textCol, mutedCol),
            _PaymentStep.qr =>
              _buildSubStepFrame(
                title: 'UPI / QR Payment',
                isDark: isDark,
                textCol: textCol,
                mutedCol: mutedCol,
                borderCol: borderCol,
                bodyBg: bodyBg,
                child: _buildUpiStep(isDark, textCol, mutedCol, borderCol),
              ),
            _PaymentStep.split =>
              _buildSubStepFrame(
                title: 'Split Bill',
                isDark: isDark,
                textCol: textCol,
                mutedCol: mutedCol,
                borderCol: borderCol,
                bodyBg: bodyBg,
                child: _buildSplitStep(isDark, textCol, mutedCol, borderCol),
              ),
            _PaymentStep.payLater =>
              _buildSubStepFrame(
                title: 'Pay Later (Credit)',
                isDark: isDark,
                textCol: textCol,
                mutedCol: mutedCol,
                borderCol: borderCol,
                bodyBg: bodyBg,
                child: _buildPayLaterStep(isDark, textCol, mutedCol, borderCol),
              ),
            _PaymentStep.checkout => _buildCheckoutStep(
                isWide: isWide,
                isDark: isDark,
                bodyBg: bodyBg,
                textCol: textCol,
                mutedCol: mutedCol,
                borderCol: borderCol,
              ),
          },
        ),
      ),
    );
  }

  Widget _buildHeader({
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
    String? overrideTitle,
    VoidCallback? onBack,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        border: Border(bottom: BorderSide(color: borderCol)),
      ),
      child: Row(
        children: [
          if (onBack != null) ...[
            IconButton(
              icon: Icon(LucideIcons.arrowLeft, size: 20, color: textCol),
              visualDensity: VisualDensity.compact,
              onPressed: _isProcessing ? null : onBack,
            ),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _navy.withValues(alpha: isDark ? 0.45 : 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                LucideIcons.receipt,
                size: 18,
                color: isDark ? Colors.white : _navy,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  overrideTitle ?? _restaurantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: textCol,
                  ),
                ),
                Text(
                  _displayHeaderContext,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: mutedCol,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(LucideIcons.x, size: 20, color: mutedCol),
            tooltip: 'Close',
            onPressed: _isProcessing ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildSubStepFrame({
    required String title,
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
    required Color bodyBg,
    required Widget child,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildHeader(
          isDark: isDark,
          textCol: textCol,
          mutedCol: mutedCol,
          borderCol: borderCol,
          overrideTitle: title,
          onBack: () => setState(() => _step = _PaymentStep.checkout),
        ),
        Flexible(
          child: Container(
            color: bodyBg,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: child,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCheckoutStep({
    required bool isWide,
    required bool isDark,
    required Color bodyBg,
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
  }) {
    final leftPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildEditableItemsCard(isDark, textCol, mutedCol, borderCol),
        const SizedBox(height: 12),
        _buildTotalsBreakdownCard(isDark, textCol, mutedCol, borderCol),
        const SizedBox(height: 12),
        _buildDarkNetTotalCard(),
        const SizedBox(height: 10),
        _buildPreviewEditActions(isDark, textCol, borderCol),
      ],
    );

    final rightPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCustomerCard(isDark, textCol, mutedCol, borderCol),
        const SizedBox(height: 12),
        _buildPromoDiscountsCard(isDark, textCol, mutedCol, borderCol),
        const SizedBox(height: 12),
        _buildTipCard(isDark, textCol, mutedCol, borderCol),
        if (_showNcPicker) ...[
          const SizedBox(height: 12),
          _buildNcReasonCard(isDark, textCol, mutedCol, borderCol),
        ],
        const SizedBox(height: 14),
        _buildSettlementButtons(isDark, textCol, mutedCol, borderCol),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildHeader(
          isDark: isDark,
          textCol: textCol,
          mutedCol: mutedCol,
          borderCol: borderCol,
        ),
        Flexible(
          child: Container(
            color: bodyBg,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: leftPane),
                        const SizedBox(width: 14),
                        Expanded(flex: 6, child: rightPane),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        leftPane,
                        const SizedBox(height: 14),
                        rightPane,
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  // ─── Editable Item Rows Card ──────────────────────────────────────────

  Widget _buildEditableItemsCard(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final headerBg =
        isDark ? AppColors.bgDark : const Color(0xFFF1F5F9);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: headerBg,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Text(
                    'ITEM',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: mutedCol,
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    'QTY',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: mutedCol,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    'PRICE (EDIT)',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: mutedCol,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Order Total',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: textCol,
                    ),
                  ),
                  Text(
                    '₹${widget.subtotal.toStringAsFixed(2)}',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: textCol,
                    ),
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _items.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: borderCol),
                itemBuilder: (_, idx) {
                  final item = _items[idx];
                  final isEditing = _editingItemId == item.id;
                  final origBase = item.originalPrice ?? item.price;
                  final isEdited = item.customPrice != null &&
                      (item.customPrice! - origBase).abs() > 0.005;

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 6,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 2,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        item.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: textCol,
                                          decoration: item.isComplimentary
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                      if (isEdited)
                                        _microBadge(
                                          'edited',
                                          const Color(0xFF4F46E5),
                                        ),
                                      if (item.isComplimentary)
                                        _microBadge('COMP', _amber),
                                      if (item.isHalf)
                                        _microBadge(
                                          '1/2',
                                          const Color(0xFF0284C7),
                                        ),
                                    ],
                                  ),
                                  if (item.selectedModifiers.isNotEmpty ||
                                      item.notes.trim().isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        [
                                          ...item.selectedModifiers
                                              .map((m) => '+${m.name}'),
                                          if (item.notes.trim().isNotEmpty)
                                            item.notes.trim(),
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 10.5,
                                          color: mutedCol,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 38,
                              child: Text(
                                '${item.quantity}',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: textCol,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 4,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: item.isComplimentary
                                    ? null
                                    : () => _startEditItemPrice(item),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                    horizontal: 2,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item.isComplimentary
                                              ? '₹0.00'
                                              : '₹${item.totalPrice.toStringAsFixed(2)}',
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: isEdited
                                                ? const Color(0xFF4F46E5)
                                                : textCol,
                                          ),
                                        ),
                                      ),
                                      if (!item.isComplimentary) ...[
                                        const SizedBox(width: 4),
                                        Icon(
                                          LucideIcons.pencil,
                                          size: 12,
                                          color: mutedCol,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (isEditing) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: 34,
                                  child: TextField(
                                    controller: _itemPriceController,
                                    autofocus: true,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    onSubmitted: (_) => _saveEditItemPrice(item),
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: textCol,
                                    ),
                                    decoration: InputDecoration(
                                      prefixText: '₹ ',
                                      labelText: 'Unit Price',
                                      labelStyle: GoogleFonts.inter(
                                        fontSize: 10.5,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 0,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (isEdited)
                                IconButton(
                                  tooltip: 'Reset price',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    LucideIcons.rotateCcw,
                                    size: 16,
                                    color: mutedCol,
                                  ),
                                  onPressed: () => _resetItemPrice(item),
                                ),
                              IconButton(
                                tooltip: 'Save',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  LucideIcons.check,
                                  size: 17,
                                  color: _emerald,
                                ),
                                onPressed: () => _saveEditItemPrice(item),
                              ),
                              IconButton(
                                tooltip: 'Cancel',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  LucideIcons.x,
                                  size: 16,
                                  color: mutedCol,
                                ),
                                onPressed: () =>
                                    setState(() => _editingItemId = null),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _microBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  // ─── Subtotal & Round-Off Card ────────────────────────────────────────

  Widget _buildTotalsBreakdownCard(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final t = _showNcPicker ? _totals : _baseTotals;
    final cardBg = isDark ? AppColors.cardDark : Colors.white;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        children: [
          _summaryRow('Subtotal', '₹${t.subtotal.toStringAsFixed(2)}', textCol, mutedCol),
          if (!_showNcPicker && t.promoDiscountAmount > 0)
            _summaryRow(
              'Promo${_promoCode != null ? ' ($_promoCode)' : ''}',
              '-₹${t.promoDiscountAmount.toStringAsFixed(2)}',
              _emerald,
              mutedCol,
            ),
          if (!_showNcPicker && t.manualDiscountAmount > 0)
            _summaryRow(
              _manualDiscountPct > 0
                  ? 'Discount (${_fmtNum(_manualDiscountPct)}%)'
                  : 'Cash Discount',
              '-₹${t.manualDiscountAmount.toStringAsFixed(2)}',
              _emerald,
              mutedCol,
            ),
          if (!_showNcPicker && t.loyaltyDiscountAmount > 0)
            _summaryRow(
              'Loyalty ($_loyaltyPointsRedeemed pts)',
              '-₹${t.loyaltyDiscountAmount.toStringAsFixed(2)}',
              _amber,
              mutedCol,
            ),
          if (!_showNcPicker &&
              _gstRegistrationType == 'regular' &&
              t.taxAmount > 0) ...[
            _summaryRow(
              'GST (${_fmtNum(t.gstPercent)}%${_isTaxInclusive ? ' incl.' : ''})',
              '₹${t.taxAmount.toStringAsFixed(2)}',
              textCol,
              mutedCol,
            ),
            _summaryRow(
              '  CGST (${_fmtNum(t.gstPercent / 2)}%) + SGST (${_fmtNum(t.gstPercent / 2)}%)',
              '₹${t.cgstAmount.toStringAsFixed(2)} + ₹${t.sgstAmount.toStringAsFixed(2)}',
              mutedCol,
              mutedCol,
            ),
          ],
          if (!_showNcPicker && t.tipAmount > 0)
            _summaryRow(
              'Tip / Gratuity',
              '+₹${t.tipAmount.toStringAsFixed(2)}',
              _blue,
              mutedCol,
            ),
          if (!_showNcPicker && t.customAdjustmentAmount.abs() >= 0.005)
            _summaryRow(
              'Custom Adjustment',
              '${t.customAdjustmentAmount >= 0 ? '+' : ''}₹${t.customAdjustmentAmount.toStringAsFixed(2)}',
              _amber,
              mutedCol,
            ),
          Divider(height: 14, color: borderCol),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () =>
                setState(() => _showRoundOffDetails = !_showRoundOffDetails),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(
                    _showRoundOffDetails
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 15,
                    color: mutedCol,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Round-Off Details',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textCol,
                      ),
                    ),
                  ),
                  if (_isAutoRoundOff && _netTotalOverride == null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        '${t.roundOffAmount >= 0 ? '+' : ''}₹${t.roundOffAmount.toStringAsFixed(2)}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: mutedCol,
                        ),
                      ),
                    ),
                  SizedBox(
                    height: 26,
                    child: FittedBox(
                      child: Switch(
                        value: _isAutoRoundOff,
                        activeThumbColor: _emerald,
                        onChanged: (v) => setState(() => _isAutoRoundOff = v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showRoundOffDetails) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isDark ? AppColors.bgDark : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  _summaryRow(
                    'Before Round-Off',
                    '₹${((_isTaxInclusive ? t.netTaxableAmount : t.netTaxableAmount + t.taxAmount) + t.tipAmount).toStringAsFixed(2)}',
                    mutedCol,
                    mutedCol,
                  ),
                  _summaryRow(
                    'Auto Round-Off',
                    _isAutoRoundOff
                        ? '${t.roundOffAmount >= 0 ? '+' : ''}₹${t.roundOffAmount.toStringAsFixed(2)}'
                        : 'Disabled',
                    mutedCol,
                    mutedCol,
                  ),
                  if (_netTotalOverride != null)
                    _summaryRow(
                      'Override Active',
                      'Round-off paused',
                      _amber,
                      mutedCol,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value,
    Color valueCol,
    Color labelCol,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 12, color: labelCol),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueCol,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Dark Navy NET TOTAL Override Card ────────────────────────────────

  Widget _buildDarkNetTotalCard() {
    final isNc = _showNcPicker;
    final t = isNc ? _totals : _baseTotals;
    final isOverridden = _netTotalOverride != null && !isNc;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: isNc
          ? null
          : () {
              setState(() {
                _editingNetTotal = !_editingNetTotal;
                _netOverrideController.text = isOverridden
                    ? _fmtNum(_netTotalOverride!)
                    : t.total.toStringAsFixed(2);
              });
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _navy,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: _navy.withValues(alpha: 0.22),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              isNc
                                  ? 'NON-CHARGEABLE ORDER'
                                  : (isOverridden
                                      ? 'NET TOTAL (OVERRIDDEN)'
                                      : 'NET TOTAL (CLICK TO OVERRIDE)'),
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                                color: isOverridden || isNc
                                    ? const Color(0xFFFBBF24)
                                    : const Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                          if (isOverridden) ...[
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () => setState(() {
                                _netTotalOverride = null;
                                _editingNetTotal = false;
                                _netOverrideController.clear();
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Reset',
                                  style: GoogleFonts.inter(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '₹${t.total.toStringAsFixed(2)}',
                            style: GoogleFonts.poppins(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.1,
                            ),
                          ),
                          if (isNc && _baseTotals.total > 0) ...[
                            const SizedBox(width: 8),
                            Text(
                              '₹${_baseTotals.total.toStringAsFixed(2)}',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: const Color(0xFF94A3B8),
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (!isNc)
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.pencil,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
              ],
            ),
            if (_editingNetTotal && !isNc) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _netOverrideController,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onSubmitted: (_) => _applyNetOverride(),
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                        decoration: InputDecoration(
                          prefixText: '₹ ',
                          prefixStyle: GoogleFonts.poppins(
                            color: Colors.white70,
                            fontWeight: FontWeight.w600,
                          ),
                          hintText: 'Clear to restore',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 12,
                            color: Colors.white38,
                          ),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.1),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 0,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _applyNetOverride,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _emeraldBright,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      minimumSize: Size.zero,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ─── Print Preview & Edit Items Row ───────────────────────────────────

  Widget _buildPreviewEditActions(
    bool isDark,
    Color textCol,
    Color borderCol,
  ) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _isPrinting ? null : () => _triggerReceiptPrint(),
            icon: _isPrinting
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.printer, size: 15),
            label: const Text('Print Preview'),
            style: OutlinedButton.styleFrom(
              foregroundColor: textCol,
              side: BorderSide(color: borderCol),
              backgroundColor: isDark ? AppColors.cardDark : Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _isProcessing
                ? null
                : () {
                    Navigator.of(context).pop();
                    widget.onEditItems?.call();
                  },
            icon: const Icon(LucideIcons.edit3, size: 15),
            label: const Text('Edit Items'),
            style: OutlinedButton.styleFrom(
              foregroundColor: textCol,
              side: BorderSide(color: borderCol),
              backgroundColor: isDark ? AppColors.cardDark : Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ─── Customer, Loyalty & WhatsApp Card ────────────────────────────────

  Widget _buildCustomerCard(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final inputBg = isDark ? AppColors.bgDark : const Color(0xFFF8FAFC);
    final hasValidPhone = _normalizedMobile.length >= 10;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MOBILE',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol,
                      ),
                    ),
                    const SizedBox(height: 5),
                    TextField(
                      controller: _mobileController,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d+\s-]')),
                      ],
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textCol,
                      ),
                      decoration: InputDecoration(
                        hintText: '10-digit mobile',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 12,
                          color: mutedCol,
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: inputBg,
                        prefixIcon: const Icon(LucideIcons.phone, size: 15),
                        suffixIcon: _isLookingUpLoyalty
                            ? const Padding(
                                padding: EdgeInsets.all(11),
                                child: SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : (hasValidPhone
                                ? const Icon(
                                    LucideIcons.checkCircle2,
                                    size: 16,
                                    color: _emerald,
                                  )
                                : null),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: borderCol),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: borderCol),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CUSTOMER NAME',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol,
                      ),
                    ),
                    const SizedBox(height: 5),
                    TextField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textCol,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Walk-in Guest',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 12,
                          color: mutedCol,
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: inputBg,
                        prefixIcon: const Icon(LucideIcons.user, size: 15),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: borderCol),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: borderCol),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Loyalty banner when found
          if (_loyaltyResult != null &&
              _loyaltyResult!.found &&
              _loyaltyResult!.customer != null &&
              (_loyaltyResult!.customer!.loyaltyEnrolled ||
                  _loyaltyResult!.customer!.loyaltyPoints > 0)) ...[
            const SizedBox(height: 10),
            _buildLoyaltyBanner(_loyaltyResult!, isDark),
          ] else if (hasValidPhone &&
              _loyaltyResult != null &&
              _loyaltyResult!.isOffline) ...[
            const SizedBox(height: 6),
            Text(
              'Offline — loyalty lookup unavailable',
              style: GoogleFonts.inter(fontSize: 11, color: _amber),
            ),
          ],

          if (_gstRegistrationType == 'regular' &&
              AccessController().showBuyerGstinOnPos) ...[
            const SizedBox(height: 10),
            Text(
              'BUYER GSTIN (OPTIONAL)',
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: mutedCol,
              ),
            ),
            const SizedBox(height: 5),
            TextField(
              controller: _buyerGstinController,
              textCapitalization: TextCapitalization.characters,
              maxLength: 15,
              onChanged: (v) {
                final cleaned = v.trim().toUpperCase();
                final err = cleaned.isEmpty || isValidGstin(cleaned)
                    ? null
                    : 'Enter a valid 15-character GSTIN';
                if (err != _buyerGstinError) {
                  setState(() => _buyerGstinError = err);
                }
              },
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
                color: textCol,
              ),
              decoration: InputDecoration(
                hintText: '27AAPFU0939F1ZV',
                hintStyle: GoogleFonts.inter(fontSize: 12, color: mutedCol),
                counterText: '',
                errorText: _buyerGstinError,
                isDense: true,
                filled: true,
                fillColor: inputBg,
                prefixIcon: const Icon(LucideIcons.fileText, size: 15),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide(color: borderCol),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide(color: borderCol),
                ),
              ),
            ),
          ],

          const SizedBox(height: 6),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: hasValidPhone
                ? () => setState(() => _autoSendWhatsApp = !_autoSendWhatsApp)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: hasValidPhone ? _autoSendWhatsApp : false,
                      activeColor: _emerald,
                      onChanged: hasValidPhone
                          ? (v) =>
                              setState(() => _autoSendWhatsApp = v ?? false)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Auto-send WhatsApp bill upon payment',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: hasValidPhone ? textCol : mutedCol,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoyaltyBanner(CustomerLoyaltyLookupResult res, bool isDark) {
    final cust = res.customer!;
    final afterPromo = math.max(0.0, _effectiveSubtotal - _baseTotals.promoDiscountAmount);
    final eligibleAmt = math.max(0.0, afterPromo - _baseTotals.manualDiscountAmount);
    final maxPts = res.computeMaxRedeemablePoints(eligibleAmt);
    final maxRs = res.pointsToRupees(maxPts);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark
            ? _amber.withValues(alpha: 0.16)
            : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _amber.withValues(alpha: isDark ? 0.45 : 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.star, size: 15, color: _amber),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '⭐ ${cust.loyaltyPoints} Loyalty Pts · Visit #${cust.visitCount} · Spent: ₹${cust.totalSpent.toStringAsFixed(0)}',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          if (_loyaltyPointsRedeemed > 0) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _emerald.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Redeemed $_loyaltyPointsRedeemed pts (-₹${_loyaltyDiscountRupees.toStringAsFixed(2)})',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _emerald,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _removeLoyaltyRedemption,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.destructive,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ] else if (maxPts > 0) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _applyLoyaltyRedemption(maxPts),
                icon: const Icon(LucideIcons.gift, size: 14),
                label: Text(
                  'Redeem $maxPts pts (-₹${maxRs.toStringAsFixed(2)})',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── Promo & Discounts Card ───────────────────────────────────────────

  Widget _buildPromoDiscountsCard(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final inputBg = isDark ? AppColors.bgDark : const Color(0xFFF8FAFC);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.tag, size: 14, color: _amber),
              const SizedBox(width: 6),
              Text(
                'Promo & Discounts',
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: textCol,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Promo code row
          if (_promoCode != null && _promoDiscount > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: _emerald.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _emerald.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.badgeCheck,
                    size: 16,
                    color: _emerald,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$_promoCode${_promoLabel != null ? ' · $_promoLabel' : ''} (-₹${_promoDiscount.toStringAsFixed(2)})',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _emerald,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 15, color: _emerald),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: _clearPromo,
                  ),
                ],
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promoController,
                    textCapitalization: TextCapitalization.characters,
                    onSubmitted: (_) => _applyPromoCode(),
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: textCol,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Enter promo code',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 12,
                        color: mutedCol,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: inputBg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isValidatingPromo ? null : _applyPromoCode,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: _isValidatingPromo
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Apply'),
                ),
              ],
            ),

          if (_promoError != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  _promoIsNetworkError
                      ? LucideIcons.wifiOff
                      : LucideIcons.alertCircle,
                  size: 13,
                  color: _promoIsNetworkError ? _amber : AppColors.destructive,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    _promoError!,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color:
                          _promoIsNetworkError ? _amber : AppColors.destructive,
                    ),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          // Mutually exclusive DISCOUNT % | CASH OFF (₹)
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DISCOUNT %',
                      style: GoogleFonts.inter(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _discountPctController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: _onDiscountPctChanged,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textCol,
                      ),
                      decoration: InputDecoration(
                        hintText: '0',
                        suffixText: '%',
                        isDense: true,
                        filled: true,
                        fillColor: inputBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderCol),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderCol),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CASH OFF (₹)',
                      style: GoogleFonts.inter(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _discountFlatController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: _onDiscountFlatChanged,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textCol,
                      ),
                      decoration: InputDecoration(
                        hintText: '0',
                        prefixText: '₹ ',
                        isDense: true,
                        filled: true,
                        fillColor: inputBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderCol),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderCol),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _discountChip(
                'None',
                _manualDiscountPct <= 0 && _manualDiscountFlat <= 0,
                () => _selectDiscountChip(null),
                isDark,
                textCol,
                borderCol,
              ),
              for (final pct in const [5.0, 10.0, 15.0, 20.0])
                _discountChip(
                  '${pct.toInt()}%',
                  (_manualDiscountPct - pct).abs() < 0.01,
                  () => _selectDiscountChip(pct),
                  isDark,
                  textCol,
                  borderCol,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _discountChip(
    String label,
    bool selected,
    VoidCallback onTap,
    bool isDark,
    Color textCol,
    Color borderCol,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? _navy
              : (isDark ? AppColors.bgDark : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? _navy : borderCol),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : textCol,
          ),
        ),
      ),
    );
  }

  // ─── Tip / Gratuity Card ──────────────────────────────────────────────

  Widget _buildTipCard(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final inputBg = isDark ? AppColors.bgDark : const Color(0xFFF8FAFC);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.heartHandshake, size: 14, color: _blue),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Tip / Gratuity',
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: textCol,
                  ),
                ),
              ),
              if (_tipAmount > 0)
                Text(
                  '+₹${_tipAmount.toStringAsFixed(2)}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _blue,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in const [
                ('none', 'None'),
                ('20', '+₹20'),
                ('50', '+₹50'),
                ('100', '+₹100'),
                ('5%', '5%'),
                ('10%', '10%'),
                ('custom', 'Custom'),
              ])
                _discountChip(
                  entry.$2,
                  _selectedTipChip == entry.$1,
                  () => _selectTipChip(entry.$1),
                  isDark,
                  textCol,
                  borderCol,
                ),
            ],
          ),
          if (_selectedTipChip == 'custom') ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              child: TextField(
                controller: _customTipController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (val) {
                  final parsed = double.tryParse(val.trim()) ?? 0.0;
                  setState(() {
                    _tipAmount = math.max(0.0, parsed);
                    _netTotalOverride = null;
                  });
                },
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: textCol,
                ),
                decoration: InputDecoration(
                  prefixText: '₹ ',
                  hintText: 'Enter custom tip',
                  isDense: true,
                  filled: true,
                  fillColor: inputBg,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderCol),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderCol),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── NC Reason Picker Card ────────────────────────────────────────────

  Widget _buildNcReasonCard(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? _amber.withValues(alpha: 0.14)
            : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.ban, size: 15, color: _amber),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'NC Reason (Non-Chargeable)',
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x, size: 15, color: _amber),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => setState(() => _showNcPicker = false),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ncReasons.map((opt) {
              final selected = _ncReason == opt.value;
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _ncReason = opt.value),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? _amber
                        : (isDark ? AppColors.cardDark : Colors.white),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? _amber : _amber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    opt.label,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : textCol,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _isProcessing ? null : () => _settleWithMethod('nc'),
            icon: _isProcessing
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(LucideIcons.checkCircle2, size: 16),
            label: Text(
              'Confirm NC (₹0) · ${ncReasonLabel(_ncReason)}',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _amber,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: GoogleFonts.poppins(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── 1-Click Settlement Buttons ───────────────────────────────────────

  Widget _buildSettlementButtons(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '1-CLICK SETTLEMENT (CHOOSE METHOD)',
          style: GoogleFonts.inter(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
            color: mutedCol,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _bigMethodButton(
                label: 'Cash',
                icon: LucideIcons.banknote,
                color: _emerald,
                onTap: _isProcessing ? null : () => _settleWithMethod('cash'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _bigMethodButton(
                label: 'UPI / QR',
                icon: LucideIcons.qrCode,
                color: _navy,
                onTap: _isProcessing
                    ? null
                    : () => setState(() => _step = _PaymentStep.qr),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _bigMethodButton(
                label: 'Card',
                icon: LucideIcons.creditCard,
                color: _blue,
                onTap: _isProcessing ? null : () => _settleWithMethod('card'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _secondaryMethodButton(
                label: 'Split Bill',
                icon: LucideIcons.split,
                color: textCol,
                borderCol: borderCol,
                isDark: isDark,
                onTap: _isProcessing
                    ? null
                    : () => setState(() => _step = _PaymentStep.split),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _secondaryMethodButton(
                label: 'Pay Later',
                icon: LucideIcons.clock,
                color: textCol,
                borderCol: borderCol,
                isDark: isDark,
                onTap: _isProcessing
                    ? null
                    : () => setState(() {
                          _payLaterError = null;
                          _step = _PaymentStep.payLater;
                        }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _secondaryMethodButton(
                label: 'NC',
                icon: LucideIcons.ban,
                color: _amber,
                borderCol: _amber,
                isDark: isDark,
                tintBg: _showNcPicker ? _amber.withValues(alpha: 0.14) : null,
                onTap: _isProcessing
                    ? null
                    : () => setState(() => _showNcPicker = !_showNcPicker),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _bigMethodButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _isProcessing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(icon, color: Colors.white, size: 22),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _secondaryMethodButton({
    required String label,
    required IconData icon,
    required Color color,
    required Color borderCol,
    required bool isDark,
    Color? tintBg,
    required VoidCallback? onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14, color: color),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        backgroundColor: tintBg ?? (isDark ? AppColors.cardDark : Colors.white),
        side: BorderSide(color: borderCol, width: 1.2),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // ─── UPI / QR Step ────────────────────────────────────────────────────

  Widget _buildUpiStep(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final upiUrl = _buildUpiString();
    final totalStr = _baseTotals.total.toStringAsFixed(2);
    final vpa = AccessController().restaurantUpiVpa;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: BoxDecoration(
            color: _navy,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Amount to Pay',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFFCBD5E1),
                ),
              ),
              Text(
                '₹$totalStr',
                style: GoogleFonts.poppins(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (upiUrl != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderCol),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: QrImageView(
              data: upiUrl,
              version: QrVersions.auto,
              size: 205,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Scan with GPay, PhonePe, Paytm or any UPI app',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: textCol,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _navy.withValues(alpha: isDark ? 0.45 : 0.07),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'UPI ID: $vpa',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : _navy,
              ),
            ),
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                const Icon(
                  LucideIcons.alertCircle,
                  size: 42,
                  color: _amber,
                ),
                const SizedBox(height: 10),
                Text(
                  'No UPI VPA Configured',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: textCol,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Configure UPI ID in Settings to generate a QR code, or collect manually and tap Mark Paid.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(fontSize: 12, color: mutedCol),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _isProcessing ? null : () => _settleWithMethod('upi'),
            icon: _isProcessing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(LucideIcons.checkCircle2, size: 18),
            label: Text('Mark Paid · ₹$totalStr'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _emerald,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ─── Split Bill Step ──────────────────────────────────────────────────

  Widget _buildSplitStep(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final total = _baseTotals.total;
    final remaining = _splitRemaining;
    final matched = remaining.abs() < 0.01;
    final inputBg = isDark ? AppColors.cardDark : Colors.white;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Total Due: ₹${total.toStringAsFixed(2)}',
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: textCol,
              ),
            ),
            TextButton.icon(
              onPressed: () {
                final diff = total - _splitTotal;
                if (diff > 0) {
                  final nextCash =
                      (double.tryParse(_splitCashController.text) ?? 0.0) + diff;
                  _splitCashController.text = _fmtNum(nextCash);
                }
              },
              icon: const Icon(LucideIcons.wand2, size: 14),
              label: const Text('Auto-balance'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _splitInput(
          label: 'Cash Amount',
          icon: LucideIcons.banknote,
          controller: _splitCashController,
          fillColor: inputBg,
          borderCol: borderCol,
          textCol: textCol,
        ),
        const SizedBox(height: 10),
        _splitInput(
          label: 'UPI Amount',
          icon: LucideIcons.qrCode,
          controller: _splitUpiController,
          fillColor: inputBg,
          borderCol: borderCol,
          textCol: textCol,
        ),
        const SizedBox(height: 10),
        _splitInput(
          label: 'Card Amount',
          icon: LucideIcons.creditCard,
          controller: _splitCardController,
          fillColor: inputBg,
          borderCol: borderCol,
          textCol: textCol,
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _navy,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    matched
                        ? 'Split Matched 100%'
                        : (remaining > 0 ? 'Remaining' : 'Over-allocated'),
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: matched
                          ? const Color(0xFF34D399)
                          : const Color(0xFFFBBF24),
                    ),
                  ),
                  Text(
                    'Allocated: ₹${_splitTotal.toStringAsFixed(2)}',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
              Text(
                '₹${remaining.abs().toStringAsFixed(2)}',
                style: GoogleFonts.poppins(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: matched
                      ? const Color(0xFF34D399)
                      : const Color(0xFFFBBF24),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: (_isProcessing || !matched)
              ? null
              : () => _settleWithMethod('split'),
          icon: _isProcessing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(LucideIcons.checkCircle2, size: 18),
          label: const Text('Complete Split Payment'),
          style: ElevatedButton.styleFrom(
            backgroundColor: _emerald,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: GoogleFonts.poppins(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _splitInput({
    required String label,
    required IconData icon,
    required TextEditingController controller,
    required Color fillColor,
    required Color borderCol,
    required Color textCol,
  }) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: GoogleFonts.poppins(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: textCol,
      ),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18),
        prefixText: '₹ ',
        filled: true,
        fillColor: fillColor,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderCol),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderCol),
        ),
      ),
    );
  }

  // ─── Pay Later Step ───────────────────────────────────────────────────

  Widget _buildPayLaterStep(
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final inputBg = isDark ? AppColors.cardDark : Colors.white;
    final total = _baseTotals.total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _amber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _amber.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.clock, size: 18, color: _amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bill ₹${total.toStringAsFixed(2)} will be recorded as pending credit. Customer name & 10-digit mobile are required.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textCol,
          ),
          decoration: InputDecoration(
            labelText: 'Customer Name *',
            prefixIcon: const Icon(LucideIcons.user, size: 17),
            filled: true,
            fillColor: inputBg,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: borderCol),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: borderCol),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _mobileController,
          keyboardType: TextInputType.phone,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d+\s-]')),
          ],
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textCol,
          ),
          decoration: InputDecoration(
            labelText: 'Mobile Number (10+ digits) *',
            prefixIcon: const Icon(LucideIcons.phone, size: 17),
            filled: true,
            fillColor: inputBg,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: borderCol),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: borderCol),
            ),
          ),
        ),
        if (_payLaterError != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                LucideIcons.alertCircle,
                size: 14,
                color: AppColors.destructive,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _payLaterError!,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.destructive,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        ElevatedButton.icon(
          onPressed: _isProcessing ? null : () => _settleWithMethod('pay_later'),
          icon: _isProcessing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(LucideIcons.checkCircle2, size: 18),
          label: Text('Save as Pay Later · ₹${total.toStringAsFixed(2)}'),
          style: ElevatedButton.styleFrom(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: GoogleFonts.poppins(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  // ─── Success View ─────────────────────────────────────────────────────

  Widget _buildSuccessView(bool isDark, Color textCol, Color mutedCol) {
    final isNc = _settledMethodKey == 'nc';
    final isPayLater = _settledMethodKey == 'pay_later';
    final settledAmount = isNc ? 0.0 : _baseTotals.total;
    final methodLabel = _settledMethodKey.replaceAll('_', ' ').toUpperCase();

    final title = isNc
        ? 'Marked Non-Chargeable'
        : (isPayLater ? 'Saved as Pay Later' : 'Payment Successful!');

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 78,
            height: 78,
            decoration: const BoxDecoration(
              color: _emeraldBright,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x4010B981),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: const Icon(
              LucideIcons.check,
              color: Colors.white,
              size: 40,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: textCol,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isNc
                ? '₹0.00 · ${ncReasonLabel(_ncReason)}'
                : '₹${settledAmount.toStringAsFixed(2)} via $methodLabel',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: mutedCol,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              if (_savedOffline)
                _statusPill(
                  'Saved Offline • Will sync',
                  _amber,
                  LucideIcons.wifiOff,
                ),
              if (_loyaltyPointsEarned > 0)
                _statusPill(
                  '+$_loyaltyPointsEarned Loyalty Pts earned',
                  _emerald,
                  LucideIcons.star,
                ),
              if (_loyaltyPointsRedeemed > 0 && !isNc)
                _statusPill(
                  'Redeemed $_loyaltyPointsRedeemed pts',
                  _blue,
                  LucideIcons.gift,
                ),
              if (_whatsappSent)
                _statusPill(
                  'WhatsApp Sent',
                  _emerald,
                  LucideIcons.messageCircle,
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isPrinting
                      ? null
                      : () => _triggerReceiptPrint(
                            paymentMethodOverride: _settledMethodKey,
                          ),
                  icon: _isPrinting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.printer, size: 16),
                  label: const Text('Print'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textCol,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSendingWhatsApp ? null : _sendWhatsAppBill,
                  icon: _isSendingWhatsApp
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          LucideIcons.messageCircle,
                          size: 16,
                          color: _emerald,
                        ),
                  label: const Text('WhatsApp'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _emerald,
                    side: const BorderSide(color: _emerald),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _finishAndClose,
              icon: const Icon(LucideIcons.arrowLeft, size: 16),
              label: const Text('Back to POS'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _navy,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
