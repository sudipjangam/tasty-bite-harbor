import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/access/access_controller.dart';

/// Swadeshi Solutions logo-matched Financial palette.
class SwadeshiFinColors {
  static const orange = Color(0xFFF97316);
  static const orangeDeep = Color(0xFFEA580C);
  static const navyDark = Color(0xFF0F2547);
  static const navy = Color(0xFF1E3A8A);
  static const blue = Color(0xFF1D4ED8);
  static const emerald = Color(0xFF059669);
  static const rose = Color(0xFFDC2626);
  static const amber = Color(0xFFD97706);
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

  static const navyGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, blue],
  );
}

enum FinancialView {
  hub,
  profitLoss,
  cashFlow,
  invoices,
  budgets,
  gst,
  reports,
}

final _inrFormatter = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

final _inrExactFormatter = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

String fmtInr(num value, {bool exact = false}) =>
    exact ? _inrExactFormatter.format(value) : _inrFormatter.format(value.round());

String fmtShortInr(num value) {
  final sign = value < 0 ? '−' : '';
  final v = value.abs().toDouble();
  if (v >= 10000000) return '$sign₹${(v / 10000000).toStringAsFixed(2)}Cr';
  if (v >= 100000) return '$sign₹${(v / 100000).toStringAsFixed(2)}L';
  if (v >= 1000) return '$sign₹${(v / 1000).toStringAsFixed(1)}k';
  return '$sign₹${v.round()}';
}

double asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0.0;
}

const Set<String> kExcludedFinancialOrderStatuses = {
  'cancelled',
  'canceled',
  'deleted',
  'held',
  'void',
  'pending_approval',
  'rejected',
  'complimentary',
};

bool isExcludedFinancialOrderStatus(dynamic rawStatus) =>
    kExcludedFinancialOrderStatuses.contains(
      (rawStatus ?? '').toString().trim().toLowerCase(),
    );

bool isNcOrder(Map<String, dynamic> order) {
  final type = (order['order_type'] ?? '').toString().toLowerCase();
  final pStatus = (order['payment_status'] ?? '').toString().toLowerCase();
  final status = (order['status'] ?? '').toString().toLowerCase();
  return type == 'non-chargeable' ||
      type == 'nc' ||
      pStatus == 'nc' ||
      status == 'nc';
}

bool isDateBeforeToday(String? dateStr, [DateTime? now]) {
  if (dateStr == null || dateStr.trim().isEmpty) return false;
  final parsed = DateTime.tryParse(dateStr.trim());
  if (parsed == null) return false;
  final ref = now ?? DateTime.now();
  final dueDay = DateTime(parsed.year, parsed.month, parsed.day);
  final today = DateTime(ref.year, ref.month, ref.day);
  return dueDay.isBefore(today);
}

DateTime? _parseCalendarDate(String? dateStr) {
  if (dateStr == null || dateStr.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(dateStr.trim());
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

double getNcOrderValue(Map<String, dynamic> order) {
  final orig = asDouble(order['original_subtotal']);
  if (orig > 0) return orig;
  final disc = asDouble(order['discount_amount']);
  if (disc > 0) return disc;
  final total = asDouble(order['total']);
  if (total > 0) return total;
  final items = order['items'];
  if (items is List) {
    double sum = 0;
    for (final it in items) {
      if (it is Map) {
        sum += asDouble(it['price']) * (asDouble(it['quantity']) > 0 ? asDouble(it['quantity']) : 1);
      }
    }
    return sum;
  }
  return 0.0;
}

class ProfitLossSummary {
  final double foodSales;
  final double totalRevenue;
  final double foodCosts;
  final double beverageCosts;
  final double roomSupplies;
  final double totalCogs;
  final double grossProfit;
  final double staffSalaries;
  final double utilities;
  final double rent;
  final double marketing;
  final double maintenance;
  final double otherOpex;
  final double ncOrderAmount;
  final int ncOrderCount;
  final double totalOpex;
  final double totalCosts;
  final double netProfit;
  final double profitMarginPct;
  final int orderCount;

  const ProfitLossSummary({
    required this.foodSales,
    required this.totalRevenue,
    required this.foodCosts,
    required this.beverageCosts,
    required this.roomSupplies,
    required this.totalCogs,
    required this.grossProfit,
    required this.staffSalaries,
    required this.utilities,
    required this.rent,
    required this.marketing,
    required this.maintenance,
    required this.otherOpex,
    required this.ncOrderAmount,
    required this.ncOrderCount,
    required this.totalOpex,
    required this.totalCosts,
    required this.netProfit,
    required this.profitMarginPct,
    required this.orderCount,
  });
}

ProfitLossSummary computeProfitLoss(
  List<Map<String, dynamic>> orders,
  List<Map<String, dynamic>> expenses,
) {
  double foodSales = 0;
  double ncAmount = 0;
  int ncCount = 0;
  int orderCount = 0;

  for (final o in orders) {
    if (isExcludedFinancialOrderStatus(o['status'])) {
      continue;
    }
    if (isNcOrder(o)) {
      ncCount++;
      ncAmount += getNcOrderValue(o);
      continue;
    }
    orderCount++;
    foodSales += asDouble(o['total']);
  }

  final byCat = <String, double>{};
  for (final e in expenses) {
    final cat = (e['category'] ?? 'other').toString().toLowerCase().trim();
    final key = cat.isEmpty ? 'other' : cat;
    byCat[key] = (byCat[key] ?? 0) + asDouble(e['amount']);
  }

  final foodCosts = byCat['ingredients'] ?? 0;
  final beverageCosts = byCat['beverages'] ?? 0;
  final roomSupplies = byCat['room_supplies'] ?? 0;
  final totalCogs = foodCosts + beverageCosts + roomSupplies;

  final staffSalaries = (byCat['staff'] ?? 0) + (byCat['salaries'] ?? 0);
  final utilities = byCat['utilities'] ?? 0;
  final rent = byCat['rent'] ?? 0;
  final marketing = byCat['marketing'] ?? 0;
  final maintenance = byCat['maintenance'] ?? 0;

  const knownCats = {
    'ingredients',
    'beverages',
    'room_supplies',
    'staff',
    'salaries',
    'utilities',
    'rent',
    'marketing',
    'maintenance',
  };
  double otherOpex = 0;
  for (final entry in byCat.entries) {
    if (!knownCats.contains(entry.key)) {
      otherOpex += entry.value;
    }
  }

  final totalOpex =
      staffSalaries + utilities + rent + marketing + maintenance + otherOpex + ncAmount;
  final totalRevenue = foodSales;
  final grossProfit = totalRevenue - totalCogs;
  final totalCosts = totalCogs + totalOpex;
  final netProfit = totalRevenue - totalCosts;
  final profitMarginPct = totalRevenue > 0 ? (netProfit / totalRevenue) * 100.0 : 0.0;

  return ProfitLossSummary(
    foodSales: foodSales,
    totalRevenue: totalRevenue,
    foodCosts: foodCosts,
    beverageCosts: beverageCosts,
    roomSupplies: roomSupplies,
    totalCogs: totalCogs,
    grossProfit: grossProfit,
    staffSalaries: staffSalaries,
    utilities: utilities,
    rent: rent,
    marketing: marketing,
    maintenance: maintenance,
    otherOpex: otherOpex,
    ncOrderAmount: ncAmount,
    ncOrderCount: ncCount,
    totalOpex: totalOpex,
    totalCosts: totalCosts,
    netProfit: netProfit,
    profitMarginPct: profitMarginPct,
    orderCount: orderCount,
  );
}

class CashFlowSummary {
  final double receivables;
  final double dueNext30d;
  final int unpaidCount;
  final double overdueAmount;
  final int overdueCount;
  final double collectedAmount;
  final double collectedLast30d;
  final int collectedCount;
  final double projectedNet30d;

  const CashFlowSummary({
    required this.receivables,
    required this.dueNext30d,
    required this.unpaidCount,
    required this.overdueAmount,
    required this.overdueCount,
    required this.collectedAmount,
    required this.collectedLast30d,
    required this.collectedCount,
    required this.projectedNet30d,
  });
}

CashFlowSummary computeCashFlowSummary(
  List<Map<String, dynamic>> invoices,
  List<Map<String, dynamic>> payments, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final startToday = DateTime(today.year, today.month, today.day);
  final in30Days = startToday.add(const Duration(days: 30));
  final ago30Days = startToday.subtract(const Duration(days: 30));
  double receivables = 0;
  double dueNext30d = 0;
  int unpaidCount = 0;
  double overdueAmount = 0;
  int overdueCount = 0;

  for (final inv in invoices) {
    final status = (inv['status'] ?? '').toString().toLowerCase();
    if (status == 'paid' || status == 'cancelled') continue;
    final balance = (asDouble(inv['total_amount']) - asDouble(inv['paid_amount']))
        .clamp(0.0, double.infinity);
    receivables += balance;
    unpaidCount++;
    final due = _parseCalendarDate(inv['due_date']?.toString());
    if (due != null) {
      if (due.isBefore(startToday)) {
        overdueAmount += balance;
        overdueCount++;
      } else if (!due.isAfter(in30Days)) {
        dueNext30d += balance;
      }
    }
  }

  double collectedAmount = 0;
  double collectedLast30d = 0;
  for (final p in payments) {
    final amt = asDouble(p['amount']);
    collectedAmount += amt;
    final pDate = _parseCalendarDate((p['payment_date'] ?? p['created_at'])?.toString());
    if (pDate != null && !pDate.isBefore(ago30Days) && !pDate.isAfter(startToday)) {
      collectedLast30d += amt;
    }
  }

  return CashFlowSummary(
    receivables: receivables,
    dueNext30d: dueNext30d,
    unpaidCount: unpaidCount,
    overdueAmount: overdueAmount,
    overdueCount: overdueCount,
    collectedAmount: collectedAmount,
    collectedLast30d: collectedLast30d,
    collectedCount: payments.length,
    projectedNet30d: collectedLast30d + dueNext30d - overdueAmount,
  );
}

// ---------------------------------------------------------------------------
// Indian GST Registration Settings & Shared Calculation Helpers
// ---------------------------------------------------------------------------

enum GstRegistrationMode {
  none('none', 'Non-GST Cafe'),
  composition('composition', 'Composition 5%'),
  regular('regular', 'Regular GST');

  final String dbValue;
  final String label;
  const GstRegistrationMode(this.dbValue, this.label);

  static GstRegistrationMode fromDb(dynamic raw, {String? gstin}) {
    final v = (raw ?? '').toString().trim().toLowerCase();
    if (v == 'none') return GstRegistrationMode.none;
    if (v == 'composition') return GstRegistrationMode.composition;
    if (v == 'regular') return GstRegistrationMode.regular;
    return isMeaningfulGstin(gstin)
        ? GstRegistrationMode.regular
        : GstRegistrationMode.none;
  }
}

// ignore: constant_identifier_names
const List<String> INDIAN_STATES = [
  '01-Jammu and Kashmir',
  '02-Himachal Pradesh',
  '03-Punjab',
  '04-Chandigarh',
  '05-Uttarakhand',
  '06-Haryana',
  '07-Delhi',
  '08-Rajasthan',
  '09-Uttar Pradesh',
  '10-Bihar',
  '11-Sikkim',
  '12-Arunachal Pradesh',
  '13-Nagaland',
  '14-Manipur',
  '15-Mizoram',
  '16-Tripura',
  '17-Meghalaya',
  '18-Assam',
  '19-West Bengal',
  '20-Jharkhand',
  '21-Odisha',
  '22-Chhattisgarh',
  '23-Madhya Pradesh',
  '24-Gujarat',
  '26-Dadra and Nagar Haveli and Daman and Diu',
  '27-Maharashtra',
  '29-Karnataka',
  '30-Goa',
  '31-Lakshadweep',
  '32-Kerala',
  '33-Tamil Nadu',
  '34-Puducherry',
  '35-Andaman and Nicobar Islands',
  '36-Telangana',
  '37-Andhra Pradesh',
  '38-Ladakh',
];

const String compositionDeclaration =
    'Composition taxable person, not eligible to collect tax on supplies';

final RegExp _gstinRegex =
    RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$');

bool isMeaningfulGstin(String? value) {
  final v = (value ?? '').trim().toLowerCase();
  return v.isNotEmpty &&
      v != 'not set' &&
      v != 'n/a' &&
      v != 'na' &&
      v != 'none' &&
      v != '-';
}

bool isValidGstin(String? value) {
  final cleaned = (value ?? '').trim().toUpperCase();
  return _gstinRegex.hasMatch(cleaned);
}

String? deriveStateCodeFromGstin(String? gstin) {
  final cleaned = (gstin ?? '').trim();
  if (cleaned.length < 2) return null;
  final prefix = cleaned.substring(0, 2);
  for (final state in INDIAN_STATES) {
    if (state.startsWith('$prefix-')) return state;
  }
  return null;
}

/// Real Indian GST rule: 5% restaurant food service is WITHOUT ITC.
bool isItcEligibleForRate(double rate) => rate >= 18.0;

String getDocumentTitle(GstRegistrationMode mode) =>
    mode == GstRegistrationMode.regular ? 'TAX INVOICE' : 'BILL OF SUPPLY';

/// Section 10 CGST Act: Restaurant composition levy rate is 5% (2.5% CGST + 2.5% SGST).
const double kRestaurantCompositionRate = 5.0;

/// Notification 14/2019-CT: 8 special category states have a ₹75L composition cap.
const Set<String> kCompositionSpecialStateCodes = {
  '05',
  '11',
  '12',
  '13',
  '14',
  '15',
  '16',
  '17',
};

/// Annual composition scheme turnover limit for restaurant services.
double compositionCapForState(String stateCode) {
  final prefix = stateCode.trim().length >= 2
      ? stateCode.trim().substring(0, 2)
      : '';
  return kCompositionSpecialStateCodes.contains(prefix)
      ? 7500000.0
      : 15000000.0;
}

/// Annual GST registration threshold for restaurant services.
/// Special category states (Manipur, Mizoram, Nagaland, Tripura) = ₹10L; others = ₹20L.
double gstThresholdForState(String stateCode) {
  final prefix = stateCode.trim().length >= 2
      ? stateCode.trim().substring(0, 2)
      : '';
  const specialStates = {'13', '14', '15', '16'};
  return specialStates.contains(prefix) ? 1000000.0 : 2000000.0;
}

double _round2(double v) => (v * 100).roundToDouble() / 100.0;

class GstSettings {
  final GstRegistrationMode mode;
  final String gstin;
  final double defaultGstRate;
  final bool pricesIncludeTax;
  final String stateCode;
  final bool showBuyerGstinOnPos;

  const GstSettings({
    this.mode = GstRegistrationMode.none,
    this.gstin = '',
    this.defaultGstRate = 5.0,
    this.pricesIncludeTax = true,
    this.stateCode = '27-Maharashtra',
    this.showBuyerGstinOnPos = false,
  });

  String get registrationType => mode.dbValue;
  bool get itcAllowed =>
      mode == GstRegistrationMode.regular &&
      isItcEligibleForRate(defaultGstRate);
  double get effectiveGstPercent =>
      mode == GstRegistrationMode.regular ? defaultGstRate : 0.0;

  factory GstSettings.fromAccessController([AccessController? controller]) {
    final c = controller ?? AccessController();
    final gstin = (c.restaurantGstin ?? '').trim();
    return GstSettings(
      mode: GstRegistrationMode.fromDb(c.gstRegistrationType, gstin: gstin),
      gstin: gstin,
      defaultGstRate: c.defaultGstRate,
      pricesIncludeTax: c.pricesIncludeTax,
      stateCode:
          c.stateCode.trim().isNotEmpty ? c.stateCode.trim() : '27-Maharashtra',
      showBuyerGstinOnPos: c.showBuyerGstinOnPos,
    );
  }

  factory GstSettings.fromRestaurantMap(Map<String, dynamic>? row) {
    final rawGstin = (row?['gstin'] ?? '').toString().trim();
    final mode = GstRegistrationMode.fromDb(
      row?['gst_registration_type'],
      gstin: rawGstin,
    );
    final rawRate = row?['default_gst_rate'];
    final rate = rawRate is num
        ? rawRate.toDouble()
        : (double.tryParse(rawRate?.toString() ?? '') ?? 5.0);
    final rawState = (row?['state_code'] ?? '').toString().trim();
    final derivedState = deriveStateCodeFromGstin(rawGstin);
    return GstSettings(
      mode: mode,
      gstin: rawGstin,
      defaultGstRate: rate >= 0 ? rate : 5.0,
      pricesIncludeTax: row?['prices_include_tax'] is bool
          ? row!['prices_include_tax'] as bool
          : true,
      stateCode: rawState.isNotEmpty
          ? rawState
          : (derivedState ?? '27-Maharashtra'),
      showBuyerGstinOnPos: row?['show_buyer_gstin_on_pos'] is bool
          ? row!['show_buyer_gstin_on_pos'] as bool
          : false,
    );
  }
}

class BillTaxResult {
  final double taxable;
  final double tax;
  final double cgst;
  final double sgst;
  final double total;

  const BillTaxResult({
    required this.taxable,
    required this.tax,
    required this.cgst,
    required this.sgst,
    required this.total,
  });
}

BillTaxResult calculateBillTax({
  required double amount,
  required double rate,
  required bool inclusive,
  String registrationType = 'regular',
}) {
  final safeAmount = amount < 0 ? 0.0 : amount;
  final normType = registrationType.trim().toLowerCase();
  if (safeAmount == 0 || normType != 'regular' || rate <= 0) {
    final rounded = _round2(safeAmount);
    return BillTaxResult(
      taxable: rounded,
      tax: 0.0,
      cgst: 0.0,
      sgst: 0.0,
      total: rounded,
    );
  }

  if (inclusive) {
    final taxable = _round2(safeAmount / (1.0 + rate / 100.0));
    final tax = _round2(safeAmount - taxable);
    final cgst = _round2(tax / 2.0);
    final sgst = _round2(tax - cgst);
    return BillTaxResult(
      taxable: taxable,
      tax: tax,
      cgst: cgst,
      sgst: sgst,
      total: _round2(safeAmount),
    );
  } else {
    final taxable = _round2(safeAmount);
    final tax = _round2(taxable * (rate / 100.0));
    final cgst = _round2(tax / 2.0);
    final sgst = _round2(tax - cgst);
    return BillTaxResult(
      taxable: taxable,
      tax: tax,
      cgst: cgst,
      sgst: sgst,
      total: _round2(taxable + tax),
    );
  }
}

class Cmp08Summary {
  final double quarterTurnover;
  final double fyTurnover;
  final double taxRate;
  final double cgst;
  final double sgst;
  final double totalTax;
  final double annualCap;
  final String quarterLabel;
  final DateTime dueDate;
  final int daysRemaining;

  const Cmp08Summary({
    required this.quarterTurnover,
    required this.fyTurnover,
    this.taxRate = kRestaurantCompositionRate,
    required this.cgst,
    required this.sgst,
    required this.totalTax,
    this.annualCap = 15000000.0,
    required this.quarterLabel,
    required this.dueDate,
    required this.daysRemaining,
  });
}

Cmp08Summary computeCmp08Summary({
  required double quarterTurnover,
  required double fyTurnover,
  String stateCode = '',
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  final totalTax =
      _round2(quarterTurnover * (kRestaurantCompositionRate / 100.0));
  final cgst = _round2(totalTax / 2.0);
  final sgst = _round2(totalTax - cgst);
  final annualCap = compositionCapForState(stateCode);

  final String qLabel;
  final DateTime dueDate;
  if (ref.month >= 4 && ref.month <= 6) {
    qLabel = 'Q1 (Apr–Jun ${ref.year})';
    dueDate = DateTime(ref.year, 7, 18);
  } else if (ref.month >= 7 && ref.month <= 9) {
    qLabel = 'Q2 (Jul–Sep ${ref.year})';
    dueDate = DateTime(ref.year, 10, 18);
  } else if (ref.month >= 10 && ref.month <= 12) {
    qLabel = 'Q3 (Oct–Dec ${ref.year})';
    dueDate = DateTime(ref.year + 1, 1, 18);
  } else {
    qLabel = 'Q4 (Jan–Mar ${ref.year})';
    dueDate = DateTime(ref.year, 4, 18);
  }

  return Cmp08Summary(
    quarterTurnover: _round2(quarterTurnover),
    fyTurnover: _round2(fyTurnover),
    taxRate: kRestaurantCompositionRate,
    cgst: cgst,
    sgst: sgst,
    totalTax: totalTax,
    annualCap: annualCap,
    quarterLabel: qLabel,
    dueDate: dueDate,
    daysRemaining: dueDate.difference(today).inDays,
  );
}

class GstSlabBucket {
  final String key;
  final String label;
  final double rate;
  double taxable;
  double tax;
  int transactions;

  GstSlabBucket({
    required this.key,
    required this.label,
    required this.rate,
    this.taxable = 0,
    this.tax = 0,
    this.transactions = 0,
  });
}

class HsnSummaryRow {
  final String hsnCode;
  final String description;
  final double rate;
  double quantity;
  double taxableValue;
  double totalTax;

  HsnSummaryRow({
    required this.hsnCode,
    required this.description,
    required this.rate,
    this.quantity = 0,
    this.taxableValue = 0,
    this.totalTax = 0,
  });
}

class GstOverview {
  final List<GstSlabBucket> slabs;
  final List<HsnSummaryRow> hsnRows;
  final double totalTaxable;
  final double totalTax;
  final double cgst;
  final double sgst;
  final double igst;
  final double effectiveRate;
  final int b2bCount;
  final int b2cCount;
  final double b2bTaxable;
  final double b2cTaxable;
  final GstRegistrationMode mode;
  final double fyTurnover;
  final Cmp08Summary? cmp08;
  final bool itcAllowed;
  final double eligibleItc;
  final double netPayable;
  final String placeOfSupply;
  final int posOrderCount;
  final int invoiceCount;
  final double? defaultGstRate;
  final bool? pricesIncludeTax;
  final bool? fyTurnoverComplete;
  final bool? quarterTurnoverComplete;

  double get exemptTaxable {
    for (final s in slabs) {
      if (s.key == 'exempt') return _round2(s.taxable);
    }
    return 0.0;
  }

  /// GSTR-3B Table 3.1(a): outward taxable supplies excluding nil-rated & exempt.
  double get taxable31a =>
      _round2((totalTaxable - exemptTaxable).clamp(0.0, double.infinity));

  const GstOverview({
    required this.slabs,
    required this.hsnRows,
    required this.totalTaxable,
    required this.totalTax,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.effectiveRate,
    required this.b2bCount,
    required this.b2cCount,
    required this.b2bTaxable,
    required this.b2cTaxable,
    this.mode = GstRegistrationMode.none,
    this.fyTurnover = 0,
    this.cmp08,
    this.itcAllowed = false,
    this.eligibleItc = 0,
    this.netPayable = 0,
    this.placeOfSupply = '27-Maharashtra',
    this.posOrderCount = 0,
    this.invoiceCount = 0,
    this.defaultGstRate,
    this.pricesIncludeTax,
    this.fyTurnoverComplete,
    this.quarterTurnoverComplete,
  });
}

/// Returns true only when [gst] represents a full Indian financial year dataset.
bool isFullFyWindow(GstOverview gst, String periodLabel) {
  if (gst.fyTurnoverComplete != null) return gst.fyTurnoverComplete!;
  final norm = periodLabel.trim().toLowerCase();
  return norm.startsWith('fy ') ||
      norm.contains('financial year') ||
      norm.contains('all time');
}

/// Returns true only when [gst] represents a complete Indian quarter dataset.
bool isFullQuarterWindow(GstOverview gst, String periodLabel) {
  if (gst.quarterTurnoverComplete != null) return gst.quarterTurnoverComplete!;
  final norm = periodLabel.trim().toLowerCase();
  return norm.startsWith('fy ') ||
      norm.contains('financial year') ||
      norm.contains('all time') ||
      norm.startsWith('q1') ||
      norm.startsWith('q2') ||
      norm.startsWith('q3') ||
      norm.startsWith('q4') ||
      norm.contains('quarter');
}

const Set<String> kOpenKitchenOrderStatuses = {
  'pending',
  'preparing',
  'ready',
  'new',
  'in_progress',
  'kot_sent',
  'open',
  'confirmed',
  'accepted',
  'cooking',
  'sent',
};

bool isOpenKitchenOrderStatus(dynamic rawStatus) =>
    kOpenKitchenOrderStatuses.contains(
      (rawStatus ?? '').toString().trim().toLowerCase(),
    );

String _slabKeyForRate(double rate) {
  const candidates = <(String, double)>[
    ('exempt', 0),
    ('gst5', 5),
    ('gst12', 12),
    ('gst18', 18),
    ('gst28', 28),
  ];
  var bestKey = 'gst5';
  var bestDist = double.infinity;
  for (final c in candidates) {
    final dist = (rate - c.$2).abs();
    if (dist < bestDist) {
      bestDist = dist;
      bestKey = c.$1;
    }
  }
  return bestKey;
}

bool _isInCurrentIndianFy(DateTime? dt, DateTime ref) {
  if (dt == null) return true;
  final local = dt.toLocal();
  final fyStartYear = ref.month >= 4 ? ref.year : ref.year - 1;
  final fyStart = DateTime(fyStartYear, 4, 1);
  final nextFyStart = DateTime(fyStartYear + 1, 4, 1);
  return !local.isBefore(fyStart) && local.isBefore(nextFyStart);
}

bool _isInCurrentIndianQuarter(DateTime? dt, DateTime ref) {
  if (dt == null) return true;
  final local = dt.toLocal();
  final qStartMonth = ref.month >= 4
      ? (((ref.month - 4) ~/ 3) * 3) + 4
      : 1;
  final qStart = DateTime(ref.year, qStartMonth, 1);
  final nextQStart = DateTime(ref.year, qStartMonth + 3, 1);
  return !local.isBefore(qStart) && local.isBefore(nextQStart);
}

GstOverview computeGstOverview(
  List<Map<String, dynamic>> orders,
  List<Map<String, dynamic>> invoices, {
  GstSettings? gstSettings,
  double? fyTurnoverOverride,
  bool? fyTurnoverComplete,
  bool? quarterTurnoverComplete,
  double purchaseItc = 0.0,
  DateTime? now,
}) {
  final settings = gstSettings ?? GstSettings.fromAccessController();
  final ref = now ?? DateTime.now();
  final isRegular = settings.mode == GstRegistrationMode.regular;

  final slabMap = <String, GstSlabBucket>{
    'exempt': GstSlabBucket(key: 'exempt', label: '0% Exempt', rate: 0),
    'gst5': GstSlabBucket(key: 'gst5', label: 'GST @ 5%', rate: 5),
    'gst12': GstSlabBucket(key: 'gst12', label: 'GST @ 12%', rate: 12),
    'gst18': GstSlabBucket(key: 'gst18', label: 'GST @ 18%', rate: 18),
    'gst28': GstSlabBucket(key: 'gst28', label: 'GST @ 28%', rate: 28),
  };
  final hsnMap = <String, HsnSummaryRow>{};
  final linkedOrderIds = <String>{};

  double cgst = 0;
  double sgst = 0;
  double igst = 0;
  int b2bCount = 0;
  int b2cCount = 0;
  double b2bTaxable = 0;
  double b2cTaxable = 0;
  double fyTurnover = 0;
  double quarterTurnover = 0;
  int invoiceCount = 0;
  int posOrderCount = 0;

  for (final inv in invoices) {
    final status = (inv['status'] ?? '').toString().trim().toLowerCase();
    if (status == 'cancelled' || status == 'canceled' || status == 'void') {
      continue;
    }
    invoiceCount++;

    final linkedOrderId = (inv['order_id'] ?? '').toString().trim();
    if (linkedOrderId.isNotEmpty) {
      linkedOrderIds.add(linkedOrderId);
    }

    final invDate = DateTime.tryParse(
      (inv['invoice_date'] ?? inv['created_at'] ?? '').toString(),
    );
    final gstin = (inv['customer_gstin'] ?? '').toString().trim();
    final isB2b = gstin.isNotEmpty;
    final invCgst = asDouble(inv['cgst_amount']);
    final invSgst = asDouble(inv['sgst_amount']);
    final invIgst = asDouble(inv['igst_amount']);
    final invTaxRaw = inv['tax_amount'];
    final recordedInvTax = asDouble(invTaxRaw);
    final invUsesRegularTax =
        isRegular || recordedInvTax > 0 || invCgst > 0 || invSgst > 0 || invIgst > 0;
    final invTax = invUsesRegularTax ? recordedInvTax : 0.0;
    final invTotal = asDouble(inv['total_amount']);
    final rawSubtotal = asDouble(inv['subtotal']);
    final invSubtotal = rawSubtotal > 0
        ? rawSubtotal
        : (invTotal - invTax).clamp(0.0, double.infinity);
    // GST aggregate turnover excludes GST (CGST/SGST/IGST/cess).
    final turnoverAmt = invUsesRegularTax
        ? invSubtotal
        : (invTotal > 0 ? invTotal : invSubtotal);

    if (_isInCurrentIndianFy(invDate, ref)) fyTurnover += turnoverAmt;
    if (_isInCurrentIndianQuarter(invDate, ref)) quarterTurnover += turnoverAmt;

    if (invUsesRegularTax) {
      if (invCgst > 0 || invSgst > 0 || invIgst > 0) {
        cgst += invCgst;
        sgst += invSgst;
        igst += invIgst;
      } else {
        cgst += invTax / 2;
        sgst += invTax / 2;
      }
    }

    if (isB2b) {
      b2bCount++;
      b2bTaxable += invSubtotal;
    } else {
      b2cCount++;
      b2cTaxable += invSubtotal;
    }

    final lineItems = inv['invoice_line_items'];
    if (invUsesRegularTax && lineItems is List && lineItems.isNotEmpty) {
      for (final raw in lineItems) {
        if (raw is! Map) continue;
        final qty = asDouble(raw['quantity']) > 0 ? asDouble(raw['quantity']) : 1.0;
        final unitPrice = asDouble(raw['unit_price']);
        final rate = asDouble(raw['tax_rate']);
        final taxable = qty * unitPrice;
        final tax = taxable * (rate / 100.0);
        final key = _slabKeyForRate(rate);
        final bucket = slabMap[key]!;
        bucket.taxable += taxable;
        bucket.tax += tax;
        bucket.transactions++;

        final hsn = (raw['hsn_code'] ?? '996331').toString().trim().isEmpty
            ? '996331'
            : (raw['hsn_code'] ?? '996331').toString().trim();
        final row = hsnMap.putIfAbsent(
          '$hsn|$rate',
          () => HsnSummaryRow(
            hsnCode: hsn,
            description: (raw['description'] ?? 'Restaurant Service').toString(),
            rate: rate,
          ),
        );
        row.quantity += qty;
        row.taxableValue += taxable;
        row.totalTax += tax;
      }
    } else {
      final rate = (invUsesRegularTax && invSubtotal > 0 && invTax > 0)
          ? (invTax / invSubtotal) * 100.0
          : 0.0;
      final bucket = slabMap[invUsesRegularTax ? _slabKeyForRate(rate) : 'exempt']!;
      bucket.taxable += invUsesRegularTax ? invSubtotal : turnoverAmt;
      bucket.tax += invUsesRegularTax ? invTax : 0.0;
      bucket.transactions++;
    }
  }

  for (final o in orders) {
    if (isExcludedFinancialOrderStatus(o['status'])) continue;
    if (isOpenKitchenOrderStatus(o['status'])) continue;
    if (isNcOrder(o)) continue;

    final orderId = (o['id'] ?? '').toString().trim();
    if (orderId.isNotEmpty && linkedOrderIds.contains(orderId)) continue;

    final total = asDouble(o['total']);
    if (total <= 0) continue;
    posOrderCount++;

    final orderDate = DateTime.tryParse((o['created_at'] ?? '').toString());
    final rawOrderMode =
        (o['gst_registration_type'] ?? '').toString().trim().toLowerCase();
    final hasExplicitOrderMode = rawOrderMode == 'none' ||
        rawOrderMode == 'composition' ||
        rawOrderMode == 'regular';
    final rawTax = o['tax_amount'];
    final parsedTax = rawTax != null ? asDouble(rawTax) : null;
    final orderIsRegular = hasExplicitOrderMode
        ? (rawOrderMode == 'regular' || (parsedTax != null && parsedTax > 0))
        : ((parsedTax != null && parsedTax > 0) || isRegular);
    final rawOrderRate = o['gst_rate'];
    final parsedOrderRate = rawOrderRate is num
        ? rawOrderRate.toDouble()
        : double.tryParse(rawOrderRate?.toString() ?? '');

    double taxable;
    double tax;
    double orderCgst;
    double orderSgst;
    double rate;

    if (!orderIsRegular) {
      // Never invent 5% tax for Non-GST or Composition orders.
      taxable = total;
      tax = 0.0;
      orderCgst = 0.0;
      orderSgst = 0.0;
      rate = 0.0;
    } else if (parsedTax != null) {
      final explicitTax = parsedTax;
      taxable = (total - explicitTax).clamp(0.0, double.infinity);
      tax = explicitTax;
      orderCgst = _round2(tax / 2.0);
      orderSgst = _round2(tax - orderCgst);
      rate = (explicitTax > 0 && taxable > 0)
          ? (explicitTax / taxable) * 100.0
          : 0.0;
    } else {
      // orders.total stores the final bill total; always extract tax inclusively.
      final effectiveOrderRate =
          (parsedOrderRate != null && parsedOrderRate >= 0)
              ? parsedOrderRate
              : settings.defaultGstRate;
      final calc = calculateBillTax(
        amount: total,
        rate: effectiveOrderRate,
        inclusive: true,
        registrationType: 'regular',
      );
      taxable = calc.taxable;
      tax = calc.tax;
      orderCgst = calc.cgst;
      orderSgst = calc.sgst;
      rate = effectiveOrderRate;
    }

    // GST aggregate turnover excludes GST (uses taxable supply value).
    if (_isInCurrentIndianFy(orderDate, ref)) fyTurnover += taxable;
    if (_isInCurrentIndianQuarter(orderDate, ref)) quarterTurnover += taxable;

    final bucket = slabMap[orderIsRegular ? _slabKeyForRate(rate) : 'exempt']!;
    bucket.taxable += taxable;
    bucket.tax += tax;
    bucket.transactions++;
    cgst += orderCgst;
    sgst += orderSgst;
    final buyerGstin = (o['buyer_gstin'] ?? '').toString().trim();
    if (isValidGstin(buyerGstin)) {
      b2bCount++;
      b2bTaxable += taxable;
    } else {
      b2cCount++;
      b2cTaxable += taxable;
    }

    if (orderIsRegular) {
      final slabRate = bucket.rate;
      final row = hsnMap.putIfAbsent(
        '996331|${slabRate.toInt()}',
        () => HsnSummaryRow(
          hsnCode: '996331',
          description: 'Restaurant & Food Service',
          rate: slabRate,
        ),
      );
      row.quantity += 1;
      row.taxableValue += taxable;
      row.totalTax += tax;
    }
  }

  final slabs = [
    slabMap['exempt']!,
    slabMap['gst5']!,
    slabMap['gst12']!,
    slabMap['gst18']!,
    slabMap['gst28']!,
  ];
  final totalTaxable = slabs.fold<double>(0, (s, b) => s + b.taxable);
  final totalTax = slabs.fold<double>(0, (s, b) => s + b.tax);
  final effectiveRate =
      totalTaxable > 0 ? (totalTax / totalTaxable) * 100.0 : 0.0;
  final hsnRows = hsnMap.values.toList()
    ..sort((a, b) => b.taxableValue.compareTo(a.taxableValue));

  final resolvedFyTurnover = fyTurnoverOverride ?? fyTurnover;
  final resolvedFyComplete =
      fyTurnoverComplete ?? (fyTurnoverOverride != null ? true : null);
  final resolvedQuarterComplete =
      quarterTurnoverComplete ?? fyTurnoverComplete;
  final itcAllowed = settings.itcAllowed;
  final eligibleItc = itcAllowed ? purchaseItc : 0.0;
  final netPayable = (totalTax - eligibleItc).clamp(0.0, double.infinity);
  final cmp08 = computeCmp08Summary(
    quarterTurnover: quarterTurnover,
    fyTurnover: resolvedFyTurnover,
    stateCode: settings.stateCode,
    now: ref,
  );

  return GstOverview(
    slabs: slabs,
    hsnRows: hsnRows,
    totalTaxable: totalTaxable,
    totalTax: totalTax,
    cgst: cgst,
    sgst: sgst,
    igst: igst,
    effectiveRate: effectiveRate,
    b2bCount: b2bCount,
    b2cCount: b2cCount,
    b2bTaxable: b2bTaxable,
    b2cTaxable: b2cTaxable,
    mode: settings.mode,
    fyTurnover: resolvedFyTurnover,
    cmp08: cmp08,
    itcAllowed: itcAllowed,
    eligibleItc: eligibleItc,
    netPayable: netPayable,
    placeOfSupply: settings.stateCode,
    posOrderCount: posOrderCount,
    invoiceCount: invoiceCount,
    defaultGstRate: settings.defaultGstRate,
    pricesIncludeTax: settings.pricesIncludeTax,
    fyTurnoverComplete: resolvedFyComplete,
    quarterTurnoverComplete: resolvedQuarterComplete,
  );
}

class GstFilingDueDate {
  final String name;
  final DateTime date;
  final String period;
  final int daysRemaining;
  final bool isOverdue;

  const GstFilingDueDate({
    required this.name,
    required this.date,
    required this.period,
    required this.daysRemaining,
    required this.isOverdue,
  });
}

List<GstFilingDueDate> computeGstFilingDates([DateTime? now]) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);

  // GSTR-1: if <=11th, current month's 11th for preceding month; else next month's 11th for current month.
  final gstr1Due = ref.day <= 11
      ? DateTime(ref.year, ref.month, 11)
      : DateTime(ref.year, ref.month + 1, 11);
  final gstr1Period = ref.day <= 11
      ? DateTime(ref.year, ref.month - 1, 1)
      : DateTime(ref.year, ref.month, 1);

  // GSTR-3B: if <=20th, current month's 20th for preceding month; else next month's 20th for current month.
  final gstr3bDue = ref.day <= 20
      ? DateTime(ref.year, ref.month, 20)
      : DateTime(ref.year, ref.month + 1, 20);
  final gstr3bPeriod = ref.day <= 20
      ? DateTime(ref.year, ref.month - 1, 1)
      : DateTime(ref.year, ref.month, 1);

  // Indian Financial Year runs April 1 - March 31.
  // Jan-Mar 2027 -> FY 2026-27 (GSTR-9 due Dec 31, 2027).
  // Apr-Dec 2027 -> FY 2027-28 (GSTR-9 due Dec 31, 2028).
  final fyStartYear = ref.month >= 4 ? ref.year : ref.year - 1;
  final gstr9Due = DateTime(fyStartYear + 1, 12, 31);
  final fy = 'FY $fyStartYear-${(fyStartYear + 1).toString().substring(2)}';

  int daysLeft(DateTime target) => target.difference(today).inDays;

  return [
    GstFilingDueDate(
      name: 'GSTR-1',
      date: gstr1Due,
      period: DateFormat('MMMM yyyy').format(gstr1Period),
      daysRemaining: daysLeft(gstr1Due),
      isOverdue: daysLeft(gstr1Due) < 0,
    ),
    GstFilingDueDate(
      name: 'GSTR-3B',
      date: gstr3bDue,
      period: DateFormat('MMMM yyyy').format(gstr3bPeriod),
      daysRemaining: daysLeft(gstr3bDue),
      isOverdue: daysLeft(gstr3bDue) < 0,
    ),
    GstFilingDueDate(
      name: 'GSTR-9',
      date: gstr9Due,
      period: fy,
      daysRemaining: daysLeft(gstr9Due),
      isOverdue: daysLeft(gstr9Due) < 0,
    ),
  ];
}

class BudgetTotals {
  final double totalBudgeted;
  final double totalActual;
  final double remaining;
  final double usedPct;

  const BudgetTotals({
    required this.totalBudgeted,
    required this.totalActual,
    required this.remaining,
    required this.usedPct,
  });
}

BudgetTotals computeBudgetTotals(List<Map<String, dynamic>> budgets) {
  double budgeted = 0;
  double actual = 0;
  for (final b in budgets) {
    final items = b['budget_line_items'];
    if (items is List) {
      for (final li in items) {
        if (li is Map) {
          budgeted += asDouble(li['budgeted_amount']);
          actual += asDouble(li['actual_amount']);
        }
      }
    }
  }
  final remaining = budgeted - actual;
  final usedPct = budgeted > 0 ? (actual / budgeted) * 100.0 : 0.0;
  return BudgetTotals(
    totalBudgeted: budgeted,
    totalActual: actual,
    remaining: remaining,
    usedPct: usedPct,
  );
}

class PeriodTrendPoint {
  final String label;
  final double revenue;
  final double costs;

  const PeriodTrendPoint({
    required this.label,
    required this.revenue,
    required this.costs,
  });
}

List<PeriodTrendPoint> computeRecentTrendBuckets(
  List<Map<String, dynamic>> orders,
  List<Map<String, dynamic>> expenses, {
  int daysWindow = 30,
}) {
  final now = DateTime.now();
  final buckets = daysWindow <= 1
      ? 4
      : daysWindow <= 7
          ? 7
          : 6;
  final spanDays = daysWindow <= 1 ? 1 : (daysWindow / buckets).ceil();

  final rev = List<double>.filled(buckets, 0);
  final cost = List<double>.filled(buckets, 0);
  final labels = List<String>.generate(buckets, (i) {
    if (daysWindow <= 1) {
      const hourLabels = ['12-6a', '6-12p', '12-6p', '6-12a'];
      return hourLabels[i];
    }
    final endDay = now.subtract(Duration(days: (buckets - 1 - i) * spanDays));
    return DateFormat('d MMM').format(endDay);
  });

  int bucketFor(DateTime dt) {
    final local = dt.toLocal();
    if (daysWindow <= 1) {
      if (local.year != now.year ||
          local.month != now.month ||
          local.day != now.day) {
        return -1;
      }
      return (local.hour ~/ 6).clamp(0, buckets - 1);
    }
    final localDay = DateTime.utc(local.year, local.month, local.day);
    final today = DateTime.utc(now.year, now.month, now.day);
    final diffDays = today.difference(localDay).inDays;
    if (diffDays < 0 || diffDays >= buckets * spanDays) return -1;
    return (buckets - 1 - (diffDays ~/ spanDays)).clamp(0, buckets - 1);
  }

  for (final o in orders) {
    if (isExcludedFinancialOrderStatus(o['status'])) continue;
    final dt = DateTime.tryParse(o['created_at']?.toString() ?? '');
    if (dt == null) continue;
    final idx = bucketFor(dt);
    if (idx < 0) continue;
    if (isNcOrder(o)) {
      cost[idx] += getNcOrderValue(o);
    } else {
      rev[idx] += asDouble(o['total']);
    }
  }

  for (final e in expenses) {
    final dt = DateTime.tryParse(
        (e['expense_date'] ?? e['created_at'] ?? '').toString());
    if (dt == null) continue;
    final idx = bucketFor(dt);
    if (idx < 0) continue;
    cost[idx] += asDouble(e['amount']);
  }

  return List<PeriodTrendPoint>.generate(
    buckets,
    (i) => PeriodTrendPoint(label: labels[i], revenue: rev[i], costs: cost[i]),
  );
}
