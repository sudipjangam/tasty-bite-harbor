import 'package:flutter/material.dart';

/// Top-level tabs matching screenshots 1–6.
enum ReportTab { analytics, reports, builder, center, ncOrders, cancelCash }

/// Date presets matching `DefaultReports.tsx` & `NCOrdersReport.tsx`.
enum ReportPreset {
  today('Today'),
  yesterday('Yesterday'),
  thisWeek('This Week'),
  last7('Last 7 Days'),
  last30('Last 30 Days'),
  thisMonth('This Month'),
  thisYear('This Year'),
  custom('Custom Range');

  final String label;
  const ReportPreset(this.label);
}

DateTimeRange computePresetRange(
  ReportPreset preset, {
  DateTimeRange? customRange,
  DateTime? nowOverride,
}) {
  final now = nowOverride ?? DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
  switch (preset) {
    case ReportPreset.today:
      return DateTimeRange(start: todayStart, end: todayEnd);
    case ReportPreset.yesterday:
      final y = todayStart.subtract(const Duration(days: 1));
      return DateTimeRange(
        start: y,
        end: DateTime(y.year, y.month, y.day, 23, 59, 59),
      );
    case ReportPreset.thisWeek:
      final mon = todayStart.subtract(Duration(days: now.weekday - 1));
      return DateTimeRange(start: mon, end: todayEnd);
    case ReportPreset.last7:
      return DateTimeRange(
        start: todayStart.subtract(const Duration(days: 6)),
        end: todayEnd,
      );
    case ReportPreset.last30:
      return DateTimeRange(
        start: todayStart.subtract(const Duration(days: 29)),
        end: todayEnd,
      );
    case ReportPreset.thisMonth:
      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
      return DateTimeRange(start: start, end: end);
    case ReportPreset.thisYear:
      return DateTimeRange(
        start: DateTime(now.year, 1, 1),
        end: todayEnd,
      );
    case ReportPreset.custom:
      return customRange ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month + 1, 0, 23, 59, 59),
          );
  }
}

/// Default report category card definition (screenshot 1).
class ReportCategoryDef {
  final String id;
  final String name;
  final String emoji;
  final Color color;
  final Color bgTint;

  const ReportCategoryDef({
    required this.id,
    required this.name,
    required this.emoji,
    required this.color,
    required this.bgTint,
  });
}

const List<ReportCategoryDef> kReportCategories = [
  ReportCategoryDef(
    id: 'orders_sales',
    name: 'Orders & Sales',
    emoji: '🛒',
    color: Color(0xFF3B82F6),
    bgTint: Color(0xFF60A5FA),
  ),
  ReportCategoryDef(
    id: 'menu_items',
    name: 'Menu Items',
    emoji: '🍽️',
    color: Color(0xFFF97316),
    bgTint: Color(0xFFFB923C),
  ),
  ReportCategoryDef(
    id: 'inventory',
    name: 'Inventory',
    emoji: '📦',
    color: Color(0xFF10B981),
    bgTint: Color(0xFF34D399),
  ),
  ReportCategoryDef(
    id: 'customers',
    name: 'Customers',
    emoji: '👥',
    color: Color(0xFF8B5CF6),
    bgTint: Color(0xFFA78BFA),
  ),
  ReportCategoryDef(
    id: 'staff',
    name: 'Staff',
    emoji: '🧑‍💼',
    color: Color(0xFF0EA5E9),
    bgTint: Color(0xFF38BDF8),
  ),
  ReportCategoryDef(
    id: 'suppliers',
    name: 'Suppliers',
    emoji: '🚚',
    color: Color(0xFFEAB308),
    bgTint: Color(0xFFFACC15),
  ),
  ReportCategoryDef(
    id: 'expenses',
    name: 'Expenses',
    emoji: '💸',
    color: Color(0xFFEF4444),
    bgTint: Color(0xFFF87171),
  ),
  ReportCategoryDef(
    id: 'recipes',
    name: 'Recipes',
    emoji: '👨‍🍳',
    color: Color(0xFF06B6D4),
    bgTint: Color(0xFF22D3EE),
  ),
  ReportCategoryDef(
    id: 'promotions',
    name: 'Promotions',
    emoji: '🏷️',
    color: Color(0xFFEC4899),
    bgTint: Color(0xFFF472B6),
  ),
  ReportCategoryDef(
    id: 'repeat_customers',
    name: 'Repeat Customers',
    emoji: '🧑‍🤝‍🧑',
    color: Color(0xFF22C55E),
    bgTint: Color(0xFF4ADE80),
  ),
];

/// Export Center table definition (screenshot 4).
class ExportTableDef {
  final String id;
  final String name;
  final String description;
  final String tableName;
  final bool dateFiltered;

  const ExportTableDef({
    required this.id,
    required this.name,
    required this.description,
    required this.tableName,
    this.dateFiltered = false,
  });
}

const List<ExportTableDef> kExportableTables = [
  ExportTableDef(
    id: 'orders',
    name: 'Orders',
    description: 'All order transactions',
    tableName: 'orders',
    dateFiltered: true,
  ),
  ExportTableDef(
    id: 'menu_items',
    name: 'Menu Items',
    description: 'Menu catalog',
    tableName: 'menu_items',
  ),
  ExportTableDef(
    id: 'inventory_items',
    name: 'Inventory',
    description: 'Stock levels',
    tableName: 'inventory_items',
  ),
  ExportTableDef(
    id: 'customers',
    name: 'Customers',
    description: 'Customer records',
    tableName: 'customers',
  ),
  ExportTableDef(
    id: 'staff',
    name: 'Staff',
    description: 'Employee records',
    tableName: 'staff',
  ),
  ExportTableDef(
    id: 'expenses',
    name: 'Expenses',
    description: 'Expense transactions',
    tableName: 'expenses',
    dateFiltered: true,
  ),
  ExportTableDef(
    id: 'suppliers',
    name: 'Suppliers',
    description: 'Supplier directory',
    tableName: 'suppliers',
  ),
  ExportTableDef(
    id: 'reservations',
    name: 'Reservations',
    description: 'Booking records',
    tableName: 'reservations',
    dateFiltered: true,
  ),
  ExportTableDef(
    id: 'rooms',
    name: 'Rooms',
    description: 'Room inventory',
    tableName: 'rooms',
  ),
  ExportTableDef(
    id: 'recipes',
    name: 'Recipes',
    description: 'Recipe catalog',
    tableName: 'recipes',
  ),
];

/// Custom Report Builder column config matching `CustomReportBuilder.tsx`.
class BuilderColumnDef {
  final String id;
  final String label;
  final String category;
  final bool mandatory;

  const BuilderColumnDef({
    required this.id,
    required this.label,
    required this.category,
    this.mandatory = false,
  });
}

const List<BuilderColumnDef> kMandatoryBuilderColumns = [
  BuilderColumnDef(
      id: 'order_date', label: 'Order Date', category: 'Orders', mandatory: true),
  BuilderColumnDef(
      id: 'order_time', label: 'Order Time', category: 'Orders', mandatory: true),
  BuilderColumnDef(
      id: 'customer_name',
      label: 'Customer Name',
      category: 'Customers',
      mandatory: true),
  BuilderColumnDef(
      id: 'customer_contact',
      label: 'Customer Contact',
      category: 'Customers',
      mandatory: true),
  BuilderColumnDef(
      id: 'items', label: 'Items', category: 'Orders', mandatory: true),
  BuilderColumnDef(
      id: 'discount', label: 'Discount', category: 'Orders', mandatory: true),
  BuilderColumnDef(
      id: 'final_amount',
      label: 'Final Amount',
      category: 'Orders',
      mandatory: true),
  BuilderColumnDef(
      id: 'payment_mode',
      label: 'Payment Mode',
      category: 'Orders',
      mandatory: true),
  BuilderColumnDef(
      id: 'loyalty_points',
      label: 'Loyalty Points',
      category: 'Loyalty Points',
      mandatory: true),
];

const List<BuilderColumnDef> kOptionalBuilderColumns = [
  BuilderColumnDef(id: 'order_type', label: 'Order Type', category: 'Orders'),
  BuilderColumnDef(
      id: 'order_status', label: 'Order Status', category: 'Orders'),
  BuilderColumnDef(
      id: 'order_number', label: 'Order Number', category: 'Orders'),
  BuilderColumnDef(id: 'source', label: 'Source', category: 'Orders'),
  BuilderColumnDef(
      id: 'kitchen_status',
      label: 'Kitchen Status',
      category: 'Kitchen Orders'),
  BuilderColumnDef(
      id: 'kitchen_station',
      label: 'Kitchen Station',
      category: 'Kitchen Orders'),
  BuilderColumnDef(
      id: 'kitchen_priority',
      label: 'Kitchen Priority',
      category: 'Kitchen Orders'),
  BuilderColumnDef(
      id: 'customer_email', label: 'Customer Email', category: 'Customers'),
  BuilderColumnDef(
      id: 'customer_visit_count', label: 'Total Visits', category: 'Customers'),
  BuilderColumnDef(
      id: 'customer_total_spent',
      label: 'All-Time Spent',
      category: 'Customers'),
  BuilderColumnDef(
      id: 'loyalty_member',
      label: 'Loyalty Member Status',
      category: 'Loyalty Points'),
  BuilderColumnDef(
      id: 'menu_category', label: 'Menu Category', category: 'Menu'),
  BuilderColumnDef(
      id: 'menu_price', label: 'Menu Item Rate', category: 'Menu'),
  BuilderColumnDef(
      id: 'menu_available', label: 'Item Available', category: 'Menu'),
  BuilderColumnDef(
      id: 'inv_stock', label: 'Ingredient Stock Levels', category: 'Inventory'),
  BuilderColumnDef(
      id: 'inv_reorder',
      label: 'Ingredient Reorder Level',
      category: 'Inventory'),
  BuilderColumnDef(id: 'staff_name', label: 'Served By', category: 'Staff'),
  BuilderColumnDef(id: 'staff_role', label: 'Staff Role', category: 'Staff'),
  BuilderColumnDef(
      id: 'supplier_name', label: 'Supplier Name', category: 'Suppliers'),
  BuilderColumnDef(
      id: 'supplier_contact',
      label: 'Supplier Contact Info',
      category: 'Suppliers'),
  BuilderColumnDef(
      id: 'daily_expenses',
      label: 'Related Daily Expenses',
      category: 'Expenses'),
  BuilderColumnDef(
      id: 'room_number', label: 'Room Number', category: 'Rooms/Hotel'),
  BuilderColumnDef(
      id: 'room_type', label: 'Room Type', category: 'Rooms/Hotel'),
  BuilderColumnDef(
      id: 'room_status', label: 'Room Status', category: 'Rooms/Hotel'),
  BuilderColumnDef(
      id: 'recipe_cost_pct',
      label: 'Recipe Food Cost %',
      category: 'Recipes'),
  BuilderColumnDef(
      id: 'recipe_margin_pct', label: 'Recipe Margin %', category: 'Recipes'),
  BuilderColumnDef(
      id: 'campaign_name', label: 'Campaign Name', category: 'Promotions'),
  BuilderColumnDef(
      id: 'campaign_discount',
      label: 'Campaign Discount %',
      category: 'Promotions'),
  BuilderColumnDef(
      id: 'is_repeat',
      label: 'Is Repeat Customer',
      category: 'Repeat Customers'),
];

class ReportKpi {
  final String label;
  final String value;
  final Color? valueColor;
  final String? subtext;

  const ReportKpi({
    required this.label,
    required this.value,
    this.valueColor,
    this.subtext,
  });
}

class ChartSlice {
  final String label;
  final double value;
  final Color color;

  const ChartSlice({
    required this.label,
    required this.value,
    required this.color,
  });
}

class GeneratedReportData {
  final String title;
  final String chartTitle;
  final List<ReportKpi> kpis;
  final List<String> columns;
  final List<List<String>> rows;
  final double cashTotal;
  final double upiTotal;
  final double cardTotal;
  final double unsettledTotal;
  final bool showPaymentBreakdown;
  final List<ChartSlice> pieSlices;
  final List<({String label, double value})> barPoints;

  const GeneratedReportData({
    required this.title,
    required this.chartTitle,
    required this.kpis,
    required this.columns,
    required this.rows,
    this.cashTotal = 0,
    this.upiTotal = 0,
    this.cardTotal = 0,
    this.unsettledTotal = 0,
    this.showPaymentBreakdown = false,
    this.pieSlices = const [],
    this.barPoints = const [],
  });
}

class BillCancelLogModel {
  final String id;
  final String restaurantName;
  final String billNumber;
  final String customerName;
  final double billAmount;
  final String paymentMethod;
  final String attemptStatus; // 'approved' | 'denied'
  final String staffName;
  final String staffRole;
  final String reason;
  final String itemsSummary;
  final DateTime createdAt;

  const BillCancelLogModel({
    required this.id,
    required this.restaurantName,
    required this.billNumber,
    required this.customerName,
    required this.billAmount,
    required this.paymentMethod,
    required this.attemptStatus,
    required this.staffName,
    required this.staffRole,
    required this.reason,
    required this.itemsSummary,
    required this.createdAt,
  });

  factory BillCancelLogModel.fromMap(Map<String, dynamic> m) {
    return BillCancelLogModel(
      id: m['id']?.toString() ?? '',
      restaurantName: m['restaurant_name']?.toString() ?? '-',
      billNumber: m['bill_number']?.toString() ?? '-',
      customerName: m['customer_name']?.toString() ?? '-',
      billAmount: (m['bill_amount'] as num?)?.toDouble() ??
          double.tryParse(m['bill_amount']?.toString() ?? '') ??
          0,
      paymentMethod: m['payment_method']?.toString() ?? '-',
      attemptStatus: m['attempt_status']?.toString() ?? 'approved',
      staffName: m['attempted_by_name']?.toString() ?? 'Unknown Staff',
      staffRole: m['staff_role']?.toString() ?? '',
      reason: m['reason']?.toString() ?? '-',
      itemsSummary: m['items_summary']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(m['created_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}
