import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../financial/data/financial_models.dart';

class ExpenseCategoryInfo {
  final String slug;
  final String label;
  final IconData icon;
  final Color color;
  final bool isCustom;

  const ExpenseCategoryInfo({
    required this.slug,
    required this.label,
    required this.icon,
    required this.color,
    this.isCustom = false,
  });
}

const List<ExpenseCategoryInfo> kSystemExpenseCategories = [
  ExpenseCategoryInfo(
    slug: 'groceries',
    label: 'Groceries',
    icon: LucideIcons.shoppingBag,
    color: Color(0xFF059669),
  ),
  ExpenseCategoryInfo(
    slug: 'ingredients',
    label: 'Ingredients',
    icon: LucideIcons.wheat,
    color: Color(0xFF0D9488),
  ),
  ExpenseCategoryInfo(
    slug: 'staff_salary',
    label: 'Staff Salaries',
    icon: LucideIcons.users,
    color: Color(0xFF1E3A8A),
  ),
  ExpenseCategoryInfo(
    slug: 'utilities',
    label: 'Utilities',
    icon: LucideIcons.zap,
    color: Color(0xFFD97706),
  ),
  ExpenseCategoryInfo(
    slug: 'rent',
    label: 'Rent',
    icon: LucideIcons.home,
    color: Color(0xFFDC2626),
  ),
  ExpenseCategoryInfo(
    slug: 'equipment',
    label: 'Equipment',
    icon: LucideIcons.wrench,
    color: Color(0xFF7C3AED),
  ),
  ExpenseCategoryInfo(
    slug: 'marketing',
    label: 'Marketing',
    icon: LucideIcons.megaphone,
    color: Color(0xFFEA580C),
  ),
  ExpenseCategoryInfo(
    slug: 'maintenance',
    label: 'Maintenance',
    icon: LucideIcons.hammer,
    color: Color(0xFF475569),
  ),
  ExpenseCategoryInfo(
    slug: 'transport',
    label: 'Transport & Fuel',
    icon: LucideIcons.truck,
    color: Color(0xFF0284C7),
  ),
  ExpenseCategoryInfo(
    slug: 'packaging',
    label: 'Packaging',
    icon: LucideIcons.package,
    color: Color(0xFF9333EA),
  ),
  ExpenseCategoryInfo(
    slug: 'insurance',
    label: 'Insurance',
    icon: LucideIcons.shieldCheck,
    color: Color(0xFF0F766E),
  ),
  ExpenseCategoryInfo(
    slug: 'license',
    label: 'Licenses',
    icon: LucideIcons.fileBadge,
    color: Color(0xFFB45309),
  ),
  ExpenseCategoryInfo(
    slug: 'other',
    label: 'Other',
    icon: LucideIcons.receipt,
    color: Color(0xFF64748B),
  ),
];

const List<(String value, String label, IconData icon, Color color)>
    kExpensePaymentMethods = [
  ('cash', 'Cash', LucideIcons.banknote, Color(0xFF059669)),
  ('upi', 'UPI', LucideIcons.smartphone, Color(0xFF1D4ED8)),
  ('bank_transfer', 'Bank Transfer', LucideIcons.landmark, Color(0xFF1E3A8A)),
  ('card', 'Card', LucideIcons.creditCard, Color(0xFFEA580C)),
  ('cheque', 'Cheque', LucideIcons.fileText, Color(0xFF475569)),
];

const List<(String value, String label)> kRecurringFrequencies = [
  ('daily', 'Daily'),
  ('weekly', 'Weekly'),
  ('monthly', 'Monthly'),
  ('quarterly', 'Quarterly'),
  ('yearly', 'Yearly'),
];

const List<(String value, String label, Color color)> kExpenseStatuses = [
  ('paid', 'Paid', Color(0xFF059669)),
  ('pending', 'Pending', Color(0xFFD97706)),
  ('overdue', 'Overdue', Color(0xFFDC2626)),
];

const List<Color> kExpenseChartPalette = [
  Color(0xFF1E3A8A),
  Color(0xFFEA580C),
  Color(0xFF059669),
  Color(0xFF1D4ED8),
  Color(0xFFD97706),
  Color(0xFFDC2626),
  Color(0xFF7C3AED),
  Color(0xFF0284C7),
];

/// Normalizes legacy Title Case mobile categories & aliases to Web snake_case slugs.
String normalizeExpenseCategory(Object? raw) {
  final s = (raw ?? '').toString().trim().toLowerCase().replaceAll(' ', '_');
  switch (s) {
    case '':
      return 'other';
    case 'salaries':
    case 'salary':
    case 'staff_salaries':
    case 'staff_salary':
      return 'staff_salary';
    case 'raw_ingredients':
    case 'ingredients':
      return 'ingredients';
    case 'groceries':
    case 'groceries_&_ingredients':
      return 'groceries';
    case 'utility':
    case 'utilities':
      return 'utilities';
    case 'rent':
    case 'rent_&_property':
      return 'rent';
    case 'maintenance':
    case 'maintenance_&_repairs':
      return 'maintenance';
    case 'equipment':
    case 'equipment_&_supplies':
      return 'equipment';
    case 'marketing':
    case 'marketing_&_advertising':
      return 'marketing';
    case 'transport':
    case 'transport_&_fuel':
    case 'fuel':
      return 'transport';
    case 'packaging':
      return 'packaging';
    case 'insurance':
      return 'insurance';
    case 'license':
    case 'licenses':
    case 'licenses_&_permits':
      return 'license';
    default:
      return s;
  }
}

/// Normalizes payment methods (`bank` -> `bank_transfer`, etc.).
String normalizePaymentMethod(Object? raw) {
  final s = (raw ?? '').toString().trim().toLowerCase().replaceAll(' ', '_');
  switch (s) {
    case 'bank':
    case 'bank_transfer':
    case 'neft':
    case 'rtgs':
    case 'imps':
      return 'bank_transfer';
    case 'upi':
    case 'gpay':
    case 'phonepe':
    case 'paytm':
      return 'upi';
    case 'card':
    case 'debit':
    case 'credit':
      return 'card';
    case 'cheque':
    case 'check':
      return 'cheque';
    default:
      return 'cash';
  }
}

String paymentMethodLabel(Object? raw) {
  final norm = normalizePaymentMethod(raw);
  for (final m in kExpensePaymentMethods) {
    if (m.$1 == norm) return m.$2;
  }
  return 'Cash';
}

Color paymentMethodColor(Object? raw) {
  final norm = normalizePaymentMethod(raw);
  for (final m in kExpensePaymentMethods) {
    if (m.$1 == norm) return m.$4;
  }
  return SwadeshiFinColors.emerald;
}

ExpenseCategoryInfo resolveExpenseCategory(
  Object? raw, {
  List<ExpenseCategoryInfo> customCategories = const [],
}) {
  final slug = normalizeExpenseCategory(raw);
  for (final c in kSystemExpenseCategories) {
    if (c.slug == slug) return c;
  }
  for (final c in customCategories) {
    if (c.slug == slug) return c;
  }
  final words = slug
      .split('_')
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
  return ExpenseCategoryInfo(
    slug: slug,
    label: words.isEmpty ? 'Other' : words,
    icon: LucideIcons.tag,
    color: const Color(0xFF1D4ED8),
    isCustom: true,
  );
}

DateTime? parseExpenseDate(Object? raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return null;
  final parsed = DateTime.tryParse(s);
  if (parsed == null) return null;
  return parsed.isUtc ? parsed.toLocal() : parsed;
}

double asExpenseDouble(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toDouble() : 0.0;
  final parsed = double.tryParse(raw?.toString() ?? '');
  return (parsed != null && parsed.isFinite) ? parsed : 0.0;
}

String fmtExpenseDate(Object? raw) {
  final dt = parseExpenseDate(raw);
  if (dt == null) return (raw ?? '').toString();
  return DateFormat('dd MMM yyyy').format(dt);
}

String escapeCsvCell(Object? value) {
  var s = (value ?? '').toString().replaceAll('\r\n', ' ').replaceAll('\n', ' ');
  if (s.isNotEmpty &&
      (s.startsWith('=') ||
          s.startsWith('+') ||
          s.startsWith('-') ||
          s.startsWith('@') ||
          s.startsWith('\t'))) {
    s = "'$s";
  }
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

class ExpenseCategoryBucket {
  final String slug;
  final String label;
  final double amount;
  final double percentage;
  final Color color;

  const ExpenseCategoryBucket({
    required this.slug,
    required this.label,
    required this.amount,
    required this.percentage,
    required this.color,
  });
}

class ExpenseTrendPoint {
  final DateTime date;
  final double amount;

  const ExpenseTrendPoint({required this.date, required this.amount});
}

class ExpenseSmartAlert {
  final String message;
  final String timeLabel;
  final String severity; // 'warn' | 'info' | 'ok'

  const ExpenseSmartAlert({
    required this.message,
    required this.timeLabel,
    required this.severity,
  });
}

class ExpenseSummary {
  final double last30Total;
  final double thisMonthTotal;
  final double prevMonthTotal;
  final double momChangePct;
  final bool hasPrevMonthData;
  final bool isNewMonthZero;
  final int activeCategoriesCount;
  final double dailyAverage;
  final double inventoryUsageCost;
  final double inventoryWastageCost;
  final int wastageCount;
  final String topCategoryLabel;
  final double topCategoryAmount;
  final double staffExpenses;
  final double budgetTotal;
  final bool budgetIsConfigured;
  final int budgetUsedPct;
  final double budgetRemaining;
  final List<ExpenseCategoryBucket> categoryBreakdown;
  final List<ExpenseTrendPoint> dailyTrend;
  final List<Map<String, dynamic>> dueRecurring;
  final List<ExpenseSmartAlert> alerts;

  const ExpenseSummary({
    required this.last30Total,
    required this.thisMonthTotal,
    required this.prevMonthTotal,
    required this.momChangePct,
    required this.hasPrevMonthData,
    required this.isNewMonthZero,
    required this.activeCategoriesCount,
    required this.dailyAverage,
    required this.inventoryUsageCost,
    required this.inventoryWastageCost,
    required this.wastageCount,
    required this.topCategoryLabel,
    required this.topCategoryAmount,
    required this.staffExpenses,
    required this.budgetTotal,
    required this.budgetIsConfigured,
    required this.budgetUsedPct,
    required this.budgetRemaining,
    required this.categoryBreakdown,
    required this.dailyTrend,
    required this.dueRecurring,
    required this.alerts,
  });
}

/// Computes recurring templates that haven't been logged in the current calendar month.
List<Map<String, dynamic>> computeDueRecurring(
  List<Map<String, dynamic>> expenses, {
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final recurringTemplates = <String, Map<String, dynamic>>{};
  final thisMonthLoggedKeys = <String>{};

  for (final e in expenses) {
    final cat = normalizeExpenseCategory(e['category']);
    final vendor = (e['vendor_name'] ?? '').toString().trim().toLowerCase();
    final key = '$cat|$vendor';
    final dt = parseExpenseDate(e['expense_date']);
    final isThisMonth = dt != null && dt.year == ref.year && dt.month == ref.month;

    if (e['is_recurring'] == true) {
      recurringTemplates.putIfAbsent(key, () => e);
    }
    if (isThisMonth) {
      // Any entry dated this month (including the newly logged recurring row) satisfies the reminder.
      thisMonthLoggedKeys.add(key);
    }
  }

  return recurringTemplates.entries
      .where((entry) => !thisMonthLoggedKeys.contains(entry.key))
      .map((entry) => entry.value)
      .toList();
}

ExpenseSummary computeExpenseSummary(
  List<Map<String, dynamic>> expenses, {
  List<Map<String, dynamic>> inventoryTxns = const [],
  List<ExpenseCategoryInfo> customCategories = const [],
  double? configuredMonthlyBudget,
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  final thirtyDaysAgo = today.subtract(const Duration(days: 29));
  final thisMonthStart = DateTime(ref.year, ref.month, 1);
  final nextMonthStart = DateTime(ref.year, ref.month + 1, 1);
  final prevMonthStart = DateTime(ref.year, ref.month - 1, 1);

  double last30 = 0;
  double thisMonth = 0;
  double prevMonth = 0;
  double staffLast30 = 0;
  final catTotals = <String, double>{};
  final dailyTotals = <DateTime, double>{};

  for (final e in expenses) {
    final amt = asExpenseDouble(e['amount']);
    if (amt <= 0) continue;
    final dt = parseExpenseDate(e['expense_date'] ?? e['created_at']);
    if (dt == null) continue;
    final day = DateTime(dt.year, dt.month, dt.day);
    final cat = normalizeExpenseCategory(e['category']);

    if (!day.isBefore(thirtyDaysAgo) && !day.isAfter(today)) {
      last30 += amt;
      dailyTotals[day] = (dailyTotals[day] ?? 0) + amt;
      if (cat == 'staff_salary') staffLast30 += amt;
    }
    if (!day.isBefore(thisMonthStart) && day.isBefore(nextMonthStart)) {
      thisMonth += amt;
      catTotals[cat] = (catTotals[cat] ?? 0) + amt;
    } else if (!day.isBefore(prevMonthStart) && day.isBefore(thisMonthStart)) {
      prevMonth += amt;
    }
  }

  double usageCost = 0;
  double wasteCost = 0;
  int wasteCount = 0;
  for (final t in inventoryTxns) {
    final dt = parseExpenseDate(t['created_at']);
    if (dt == null) continue;
    if (dt.isBefore(thisMonthStart) || !dt.isBefore(nextMonthStart)) continue;
    final type = (t['transaction_type'] ?? '').toString().toLowerCase();
    final cost = asExpenseDouble(t['total_cost']).abs();
    if (type == 'usage') {
      usageCost += cost;
    } else if (type == 'waste') {
      wasteCost += cost;
      wasteCount++;
    }
  }

  final sortedCats = catTotals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final breakdown = <ExpenseCategoryBucket>[];
  for (int i = 0; i < sortedCats.length; i++) {
    final entry = sortedCats[i];
    final info = resolveExpenseCategory(
      entry.key,
      customCategories: customCategories,
    );
    final pct = thisMonth > 0 ? (entry.value / thisMonth) * 100.0 : 0.0;
    breakdown.add(
      ExpenseCategoryBucket(
        slug: entry.key,
        label: info.label,
        amount: entry.value,
        percentage: pct,
        color: i == 0
            ? SwadeshiFinColors.navy
            : (i == 1 ? SwadeshiFinColors.orangeDeep : kExpenseChartPalette[i % kExpenseChartPalette.length]),
      ),
    );
  }

  final trend = dailyTotals.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final trendPoints = trend
      .map((e) => ExpenseTrendPoint(date: e.key, amount: e.value))
      .toList();

  final elapsedDays = ref.day < 1 ? 1 : ref.day;
  final dailyAvg = thisMonth / elapsedDays;
  final isNewMonthZero = ref.day <= 3 && thisMonth == 0;
  final hasPrev = prevMonth > 0;
  final momPct = hasPrev ? ((thisMonth - prevMonth) / prevMonth) * 100.0 : 0.0;

  final budgetConfigured =
      configuredMonthlyBudget != null && configuredMonthlyBudget > 0;
  final budgetTotal = budgetConfigured ? configuredMonthlyBudget : 0.0;
  final budgetUsedPct = budgetConfigured
      ? ((thisMonth / budgetTotal) * 100.0).round().clamp(0, 999)
      : 0;
  final budgetRemaining =
      budgetConfigured ? (budgetTotal - thisMonth).clamp(0.0, double.infinity) : 0.0;

  final dueRecurring = computeDueRecurring(expenses, now: ref);

  final alerts = <ExpenseSmartAlert>[];
  if (budgetConfigured && budgetUsedPct >= 80) {
    alerts.add(
      ExpenseSmartAlert(
        message:
            'Budget at $budgetUsedPct%. ${fmtInr(budgetRemaining)} remaining this month.',
        timeLabel: 'Now',
        severity: 'warn',
      ),
    );
  }
  if (dueRecurring.isNotEmpty) {
    alerts.add(
      ExpenseSmartAlert(
        message:
            '${dueRecurring.length} recurring ${dueRecurring.length == 1 ? 'bill is' : 'bills are'} due this month. Tap Log Now in Expenses.',
        timeLabel: 'Due',
        severity: 'warn',
      ),
    );
  }
  if (wasteCount > 0) {
    alerts.add(
      ExpenseSmartAlert(
        message:
            '$wasteCount wastage ${wasteCount == 1 ? 'entry' : 'entries'} costing ${fmtInr(wasteCost)} logged this month.',
        timeLabel: DateFormat('dd MMM').format(ref),
        severity: 'warn',
      ),
    );
  }
  alerts.add(
    ExpenseSmartAlert(
      message: thisMonth > 0
          ? 'Daily avg is ${fmtInr(dailyAvg)} (day $elapsedDays). Projected month spend: ${fmtInr(dailyAvg * DateUtils.getDaysInMonth(ref.year, ref.month))}.'
          : 'No expenses logged for ${DateFormat('MMMM').format(ref)} yet. Tap + Add to start tracking.',
      timeLabel: 'Today',
      severity: 'info',
    ),
  );
  if (usageCost > 0 && (!budgetConfigured || usageCost < budgetTotal * 0.35)) {
    alerts.add(
      ExpenseSmartAlert(
        message: 'FIFO inventory usage tracked at ${fmtInr(usageCost)} this month.',
        timeLabel: DateFormat('dd MMM').format(ref),
        severity: 'ok',
      ),
    );
  }

  return ExpenseSummary(
    last30Total: last30,
    thisMonthTotal: thisMonth,
    prevMonthTotal: prevMonth,
    momChangePct: momPct,
    hasPrevMonthData: hasPrev,
    isNewMonthZero: isNewMonthZero,
    activeCategoriesCount: breakdown.length,
    dailyAverage: dailyAvg,
    inventoryUsageCost: usageCost,
    inventoryWastageCost: wasteCost,
    wastageCount: wasteCount,
    topCategoryLabel: breakdown.isEmpty ? 'None' : breakdown.first.label,
    topCategoryAmount: breakdown.isEmpty ? 0.0 : breakdown.first.amount,
    staffExpenses: staffLast30,
    budgetTotal: budgetTotal,
    budgetIsConfigured: budgetConfigured,
    budgetUsedPct: budgetUsedPct,
    budgetRemaining: budgetRemaining,
    categoryBreakdown: breakdown,
    dailyTrend: trendPoints,
    dueRecurring: dueRecurring,
    alerts: alerts,
  );
}

class MonthlyExpenseBucket {
  final String label;
  final double amount;
  final int year;
  final int month;

  const MonthlyExpenseBucket({
    required this.label,
    required this.amount,
    required this.year,
    required this.month,
  });
}

class CategoryComparisonRow {
  final String slug;
  final String label;
  final double currentMonth;
  final double prevMonth;

  const CategoryComparisonRow({
    required this.slug,
    required this.label,
    required this.currentMonth,
    required this.prevMonth,
  });
}

class PaymentMethodSplitRow {
  final String method;
  final String label;
  final double amount;
  final double percentage;
  final Color color;

  const PaymentMethodSplitRow({
    required this.method,
    required this.label,
    required this.amount,
    required this.percentage,
    required this.color,
  });
}

class ExpenseAnalyticsData {
  final List<MonthlyExpenseBucket> sixMonthTrend;
  final List<CategoryComparisonRow> categoryComparison;
  final List<PaymentMethodSplitRow> paymentMethodSplit;
  final DateTime? highestDayDate;
  final double highestDayAmount;
  final double staffThisPeriod;
  final double momChangePct;
  final bool hasPrevMonth;

  const ExpenseAnalyticsData({
    required this.sixMonthTrend,
    required this.categoryComparison,
    required this.paymentMethodSplit,
    required this.highestDayDate,
    required this.highestDayAmount,
    required this.staffThisPeriod,
    required this.momChangePct,
    required this.hasPrevMonth,
  });
}

ExpenseAnalyticsData computeExpenseAnalytics(
  List<Map<String, dynamic>> expenses, {
  List<ExpenseCategoryInfo> customCategories = const [],
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final thisMonthStart = DateTime(ref.year, ref.month, 1);
  final nextMonthStart = DateTime(ref.year, ref.month + 1, 1);
  final prevMonthStart = DateTime(ref.year, ref.month - 1, 1);

  final buckets = <MonthlyExpenseBucket>[];
  final monthTotals = <String, double>{};
  for (int i = 5; i >= 0; i--) {
    final m = DateTime(ref.year, ref.month - i, 1);
    monthTotals['${m.year}-${m.month}'] = 0.0;
  }

  final thisCat = <String, double>{};
  final prevCat = <String, double>{};
  final daily = <DateTime, double>{};
  final methodTotals = <String, double>{};
  double staffMonth = 0.0;
  double totalMethodBase = 0.0;

  for (final e in expenses) {
    final amt = asExpenseDouble(e['amount']);
    if (amt <= 0) continue;
    final dt = parseExpenseDate(e['expense_date'] ?? e['created_at']);
    if (dt == null) continue;
    final key = '${dt.year}-${dt.month}';
    if (monthTotals.containsKey(key)) {
      monthTotals[key] = (monthTotals[key] ?? 0) + amt;
    }

    final cat = normalizeExpenseCategory(e['category']);
    if (!dt.isBefore(thisMonthStart) && dt.isBefore(nextMonthStart)) {
      thisCat[cat] = (thisCat[cat] ?? 0) + amt;
      final day = DateTime(dt.year, dt.month, dt.day);
      daily[day] = (daily[day] ?? 0) + amt;
      if (cat == 'staff_salary') staffMonth += amt;
      final method = normalizePaymentMethod(e['payment_method']);
      methodTotals[method] = (methodTotals[method] ?? 0) + amt;
      totalMethodBase += amt;
    } else if (!dt.isBefore(prevMonthStart) && dt.isBefore(thisMonthStart)) {
      prevCat[cat] = (prevCat[cat] ?? 0) + amt;
    }
  }

  for (int i = 5; i >= 0; i--) {
    final m = DateTime(ref.year, ref.month - i, 1);
    buckets.add(
      MonthlyExpenseBucket(
        label: DateFormat('MMM').format(m),
        amount: monthTotals['${m.year}-${m.month}'] ?? 0.0,
        year: m.year,
        month: m.month,
      ),
    );
  }

  final allCats = {...thisCat.keys, ...prevCat.keys}.toList();
  final comparison = allCats
      .map(
        (slug) => CategoryComparisonRow(
          slug: slug,
          label: resolveExpenseCategory(
            slug,
            customCategories: customCategories,
          ).label,
          currentMonth: thisCat[slug] ?? 0.0,
          prevMonth: prevCat[slug] ?? 0.0,
        ),
      )
      .toList()
    ..sort((a, b) =>
        (b.currentMonth + b.prevMonth).compareTo(a.currentMonth + a.prevMonth));

  DateTime? maxDay;
  double maxAmt = 0;
  for (final entry in daily.entries) {
    if (entry.value > maxAmt) {
      maxAmt = entry.value;
      maxDay = entry.key;
    }
  }

  final methodRows = methodTotals.entries
      .map(
        (e) => PaymentMethodSplitRow(
          method: e.key,
          label: paymentMethodLabel(e.key),
          amount: e.value,
          percentage:
              totalMethodBase > 0 ? (e.value / totalMethodBase) * 100.0 : 0.0,
          color: paymentMethodColor(e.key),
        ),
      )
      .toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));

  final curAmt = buckets.last.amount;
  final prevAmt = buckets.length >= 2 ? buckets[buckets.length - 2].amount : 0.0;
  final hasPrev = prevAmt > 0;
  final mom = hasPrev ? ((curAmt - prevAmt) / prevAmt) * 100.0 : 0.0;

  return ExpenseAnalyticsData(
    sixMonthTrend: buckets,
    categoryComparison: comparison,
    paymentMethodSplit: methodRows,
    highestDayDate: maxDay,
    highestDayAmount: maxAmt,
    staffThisPeriod: staffMonth,
    momChangePct: mom,
    hasPrevMonth: hasPrev,
  );
}

class WastageItemRow {
  final String itemId;
  final String name;
  final String unit;
  final String category;
  final double qty;
  final double cost;
  final int count;

  const WastageItemRow({
    required this.itemId,
    required this.name,
    required this.unit,
    required this.category,
    required this.qty,
    required this.cost,
    required this.count,
  });
}

class WastageCategoryRow {
  final String category;
  final double cost;
  final Color color;

  const WastageCategoryRow({
    required this.category,
    required this.cost,
    required this.color,
  });
}

class WastageDailyPoint {
  final DateTime date;
  final double cost;

  const WastageDailyPoint({required this.date, required this.cost});
}

class WastageSummary {
  final String monthLabel;
  final double totalCost;
  final int totalEntries;
  final List<WastageItemRow> items;
  final List<WastageCategoryRow> categories;
  final List<WastageDailyPoint> dailyTrend;

  const WastageSummary({
    required this.monthLabel,
    required this.totalCost,
    required this.totalEntries,
    required this.items,
    required this.categories,
    required this.dailyTrend,
  });

  String get topWastedName => items.isEmpty ? '—' : items.first.name;
  double get topWastedCost => items.isEmpty ? 0.0 : items.first.cost;
}

WastageSummary computeWastageSummary(
  List<Map<String, dynamic>> inventoryTxns, {
  required int monthOffset,
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final target = DateTime(ref.year, ref.month - monthOffset, 1);
  final next = DateTime(target.year, target.month + 1, 1);
  final itemMap = <String, WastageItemRow>{};
  final catMap = <String, double>{};
  final dailyMap = <DateTime, double>{};
  int entries = 0;

  for (final t in inventoryTxns) {
    final type = (t['transaction_type'] ?? '').toString().toLowerCase();
    if (type != 'waste') continue;
    final dt = parseExpenseDate(t['created_at']);
    if (dt == null || dt.isBefore(target) || !dt.isBefore(next)) continue;

    entries++;
    final itemInfo = t['inventory_items'] is Map
        ? Map<String, dynamic>.from(t['inventory_items'] as Map)
        : const <String, dynamic>{};
    final itemId = (t['inventory_item_id'] ?? itemInfo['name'] ?? 'unknown')
        .toString();
    final name = (itemInfo['name'] ?? t['item_name'] ?? 'Unknown').toString();
    final unit = (itemInfo['unit'] ?? t['unit'] ?? 'unit').toString();
    final category =
        (itemInfo['category'] ?? t['category'] ?? 'Other').toString();
    final qty = asExpenseDouble(t['quantity_change']).abs();
    final cost = asExpenseDouble(t['total_cost']).abs();

    final prev = itemMap[itemId];
    itemMap[itemId] = WastageItemRow(
      itemId: itemId,
      name: name,
      unit: unit,
      category: category,
      qty: (prev?.qty ?? 0) + qty,
      cost: (prev?.cost ?? 0) + cost,
      count: (prev?.count ?? 0) + 1,
    );
    catMap[category] = (catMap[category] ?? 0) + cost;
    final day = DateTime(dt.year, dt.month, dt.day);
    dailyMap[day] = (dailyMap[day] ?? 0) + cost;
  }

  final items = itemMap.values.toList()
    ..sort((a, b) => b.cost.compareTo(a.cost));
  final sortedCats = catMap.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final cats = <WastageCategoryRow>[];
  for (int i = 0; i < sortedCats.length; i++) {
    cats.add(
      WastageCategoryRow(
        category: sortedCats[i].key,
        cost: sortedCats[i].value,
        color: kExpenseChartPalette[i % kExpenseChartPalette.length],
      ),
    );
  }
  final daily = dailyMap.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final totalCost = items.fold<double>(0.0, (s, r) => s + r.cost);

  return WastageSummary(
    monthLabel: DateFormat('MMMM yyyy').format(target),
    totalCost: totalCost,
    totalEntries: entries,
    items: items,
    categories: cats,
    dailyTrend:
        daily.map((e) => WastageDailyPoint(date: e.key, cost: e.value)).toList(),
  );
}

class InventoryImportSummary {
  final String monthLabel;
  final DateTime monthEnd;
  final List<WastageItemRow> usageItems;
  final List<WastageItemRow> wasteItems;
  final double totalUsage;
  final double totalWaste;

  const InventoryImportSummary({
    required this.monthLabel,
    required this.monthEnd,
    required this.usageItems,
    required this.wasteItems,
    required this.totalUsage,
    required this.totalWaste,
  });

  double get grandTotal => totalUsage + totalWaste;
}

InventoryImportSummary computeInventoryImportSummary(
  List<Map<String, dynamic>> inventoryTxns, {
  required int monthOffset,
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final target = DateTime(ref.year, ref.month - monthOffset, 1);
  final next = DateTime(target.year, target.month + 1, 1);
  final monthEnd = DateTime(target.year, target.month + 1, 0);

  Map<String, WastageItemRow> usageMap = {};
  Map<String, WastageItemRow> wasteMap = {};

  for (final t in inventoryTxns) {
    final type = (t['transaction_type'] ?? '').toString().toLowerCase();
    if (type != 'usage' && type != 'waste') continue;
    final dt = parseExpenseDate(t['created_at']);
    if (dt == null || dt.isBefore(target) || !dt.isBefore(next)) continue;
    final info = t['inventory_items'] is Map
        ? Map<String, dynamic>.from(t['inventory_items'] as Map)
        : const <String, dynamic>{};
    final itemId = (t['inventory_item_id'] ?? info['name'] ?? 'unknown').toString();
    final map = type == 'usage' ? usageMap : wasteMap;
    final prev = map[itemId];
    map[itemId] = WastageItemRow(
      itemId: itemId,
      name: (info['name'] ?? t['item_name'] ?? 'Unknown').toString(),
      unit: (info['unit'] ?? t['unit'] ?? 'unit').toString(),
      category: (info['category'] ?? 'Groceries').toString(),
      qty: (prev?.qty ?? 0) + asExpenseDouble(t['quantity_change']).abs(),
      cost: (prev?.cost ?? 0) + asExpenseDouble(t['total_cost']).abs(),
      count: (prev?.count ?? 0) + 1,
    );
  }

  final usageItems = usageMap.values.toList()
    ..sort((a, b) => b.cost.compareTo(a.cost));
  final wasteItems = wasteMap.values.toList()
    ..sort((a, b) => b.cost.compareTo(a.cost));

  return InventoryImportSummary(
    monthLabel: DateFormat('MMMM yyyy').format(target),
    monthEnd: monthEnd,
    usageItems: usageItems,
    wasteItems: wasteItems,
    totalUsage: usageItems.fold(0.0, (s, i) => s + i.cost),
    totalWaste: wasteItems.fold(0.0, (s, i) => s + i.cost),
  );
}

class StaffSalaryCalc {
  final double baseSalary;
  final String salaryType;
  final int leaveDays;
  final int workingDays;
  final double deduction;
  final double effectiveSalary;

  const StaffSalaryCalc({
    required this.baseSalary,
    required this.salaryType,
    required this.leaveDays,
    required this.workingDays,
    required this.deduction,
    required this.effectiveSalary,
  });
}

/// Exact parity with Web `StaffSalaryExpenseDialog`: clips approved leaves to target month.
StaffSalaryCalc computeEffectiveSalary({
  required Map<String, dynamic> staff,
  required List<Map<String, dynamic>> approvedLeaves,
  required DateTime targetMonth,
}) {
  final monthStart = DateTime(targetMonth.year, targetMonth.month, 1);
  final totalDays = DateUtils.getDaysInMonth(targetMonth.year, targetMonth.month);
  final monthEnd = DateTime(targetMonth.year, targetMonth.month, totalDays);
  final staffId = (staff['id'] ?? '').toString();
  final baseSalary = asExpenseDouble(staff['salary']);
  final salaryType =
      (staff['salary_type'] ?? 'monthly').toString().trim().toLowerCase();

  int leaveDays = 0;
  for (final l in approvedLeaves) {
    if ((l['staff_id'] ?? '').toString() != staffId) continue;
    final st = (l['status'] ?? '').toString().toLowerCase();
    if (st != 'approved') continue;
    final lStartRaw = parseExpenseDate(l['start_date']);
    final lEndRaw = parseExpenseDate(l['end_date']);
    if (lStartRaw == null || lEndRaw == null) continue;
    final lStart = DateTime(lStartRaw.year, lStartRaw.month, lStartRaw.day);
    final lEnd = DateTime(lEndRaw.year, lEndRaw.month, lEndRaw.day);
    final effStart = lStart.isAfter(monthStart) ? lStart : monthStart;
    final effEnd = lEnd.isBefore(monthEnd) ? lEnd : monthEnd;
    if (!effStart.isAfter(effEnd)) {
      leaveDays += effEnd.difference(effStart).inDays + 1;
    }
  }
  final clampedLeave = leaveDays.clamp(0, totalDays);
  final workingDays = totalDays - clampedLeave;

  if (salaryType == 'daily') {
    final eff = baseSalary * workingDays;
    return StaffSalaryCalc(
      baseSalary: baseSalary,
      salaryType: 'daily',
      leaveDays: clampedLeave,
      workingDays: workingDays,
      deduction: baseSalary * clampedLeave,
      effectiveSalary: eff < 0 ? 0 : eff,
    );
  }
  final perDay = totalDays > 0 ? baseSalary / totalDays : 0.0;
  final deduction = perDay * clampedLeave;
  final eff = baseSalary - deduction;
  return StaffSalaryCalc(
    baseSalary: baseSalary,
    salaryType: 'monthly',
    leaveDays: clampedLeave,
    workingDays: workingDays,
    deduction: deduction,
    effectiveSalary: eff < 0 ? 0 : eff,
  );
}
