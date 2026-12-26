import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Lightweight line item view-model for [QsrActiveOrdersSheet].
class QsrActiveOrderLineItem {
  final String id;
  final String name;
  final double quantity;
  final double price;
  final bool isCompleted;
  final bool isComplimentary;
  final String notes;
  final List<String> modifiers;

  const QsrActiveOrderLineItem({
    required this.id,
    required this.name,
    this.quantity = 1,
    this.price = 0,
    this.isCompleted = false,
    this.isComplimentary = false,
    this.notes = '',
    this.modifiers = const [],
  });
}

/// Lightweight order card view-model for [QsrActiveOrdersSheet].
class QsrActiveOrderItem {
  final String id;
  final String? orderId;
  final String? orderNumber;
  final String? tableName;
  final String orderType;
  final String? customerName;
  final String? customerPhone;
  final String status;
  final String priority;
  final double totalAmount;
  final DateTime createdAt;
  final List<QsrActiveOrderLineItem> items;
  final String? source;
  final String? ncReason;

  const QsrActiveOrderItem({
    required this.id,
    this.orderId,
    this.orderNumber,
    this.tableName,
    this.orderType = 'dine_in',
    this.customerName,
    this.customerPhone,
    this.status = 'new',
    this.priority = 'normal',
    required this.totalAmount,
    required this.createdAt,
    this.items = const [],
    this.source,
    this.ncReason,
  });

  int get completedCount => items.where((i) => i.isCompleted).length;
  int get totalItemCount => items.length;
  double get progress =>
      totalItemCount == 0 ? 0.0 : completedCount / totalItemCount;
}

/// Active Kitchen Orders bottom sheet with dark navy header, sound toggle,
/// search, date pills, status filter chips, progress bars, item checkboxes,
/// priority switcher, Recall, Pay, and Delete actions.
class QsrActiveOrdersSheet extends StatefulWidget {
  final List<QsrActiveOrderItem> orders;
  final bool isLoading;
  final bool soundEnabled;
  final String selectedStatusFilter;
  final String selectedDateFilter;
  final String initialSearchQuery;
  final NumberFormat? currencyFormatter;
  final VoidCallback? onToggleSound;
  final VoidCallback? onRefresh;
  final ValueChanged<QsrActiveOrderItem>? onRecall;
  final ValueChanged<QsrActiveOrderItem>? onPay;
  final ValueChanged<QsrActiveOrderItem>? onDelete;
  final void Function(
    QsrActiveOrderItem order,
    QsrActiveOrderLineItem item,
    bool isCompleted,
  )? onToggleItem;
  final void Function(
    String statusFilter,
    String dateFilter,
    String searchQuery,
  )? onFilterChanged;
  final void Function(QsrActiveOrderItem order, String priority)?
      onPriorityChanged;

  const QsrActiveOrdersSheet({
    super.key,
    required this.orders,
    this.isLoading = false,
    this.soundEnabled = true,
    this.selectedStatusFilter = 'all',
    this.selectedDateFilter = 'today',
    this.initialSearchQuery = '',
    this.currencyFormatter,
    this.onToggleSound,
    this.onRefresh,
    this.onRecall,
    this.onPay,
    this.onDelete,
    this.onToggleItem,
    this.onFilterChanged,
    this.onPriorityChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required List<QsrActiveOrderItem> orders,
    bool isLoading = false,
    bool soundEnabled = true,
    String selectedStatusFilter = 'all',
    String selectedDateFilter = 'today',
    String initialSearchQuery = '',
    NumberFormat? currencyFormatter,
    VoidCallback? onToggleSound,
    VoidCallback? onRefresh,
    ValueChanged<QsrActiveOrderItem>? onRecall,
    ValueChanged<QsrActiveOrderItem>? onPay,
    ValueChanged<QsrActiveOrderItem>? onDelete,
    void Function(
      QsrActiveOrderItem order,
      QsrActiveOrderLineItem item,
      bool isCompleted,
    )? onToggleItem,
    void Function(
      String statusFilter,
      String dateFilter,
      String searchQuery,
    )? onFilterChanged,
    void Function(QsrActiveOrderItem order, String priority)?
        onPriorityChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => QsrActiveOrdersSheet(
        orders: orders,
        isLoading: isLoading,
        soundEnabled: soundEnabled,
        selectedStatusFilter: selectedStatusFilter,
        selectedDateFilter: selectedDateFilter,
        initialSearchQuery: initialSearchQuery,
        currencyFormatter: currencyFormatter,
        onToggleSound: onToggleSound,
        onRefresh: onRefresh,
        onRecall: onRecall,
        onPay: onPay,
        onDelete: onDelete,
        onToggleItem: onToggleItem,
        onFilterChanged: onFilterChanged,
        onPriorityChanged: onPriorityChanged,
      ),
    );
  }

  @override
  State<QsrActiveOrdersSheet> createState() => _QsrActiveOrdersSheetState();
}

class _QsrActiveOrdersSheetState extends State<QsrActiveOrdersSheet> {
  static const _dateFilters = <(String, String)>[
    ('today', 'Today'),
    ('yesterday', 'Yesterday'),
    ('last_7_days', 'Last 7 Days'),
    ('this_month', 'This Month'),
  ];

  static const _statusFilters = <(String, String)>[
    ('all', 'All'),
    ('new', 'New'),
    ('preparing', 'Prep'),
    ('ready', 'Ready'),
    ('held', 'Held'),
  ];

  late final TextEditingController _searchController;
  late String _statusFilter;
  late String _dateFilter;
  late bool _soundEnabled;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.initialSearchQuery);
    _statusFilter = widget.selectedStatusFilter;
    _dateFilter = widget.selectedDateFilter;
    _soundEnabled = widget.soundEnabled;
  }

  @override
  void didUpdateWidget(covariant QsrActiveOrdersSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.soundEnabled != widget.soundEnabled) {
      _soundEnabled = widget.soundEnabled;
    }
    if (oldWidget.selectedStatusFilter != widget.selectedStatusFilter) {
      _statusFilter = widget.selectedStatusFilter;
    }
    if (oldWidget.selectedDateFilter != widget.selectedDateFilter) {
      _dateFilter = widget.selectedDateFilter;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _normalizedStatus(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'cooking' || lower == 'in_progress') return 'preparing';
    if (lower == 'pending') return 'new';
    return lower;
  }

  List<QsrActiveOrderItem> get _filteredOrders {
    final q = _searchController.text.trim().toLowerCase();
    return widget.orders.where((order) {
      if (_statusFilter != 'all' &&
          _normalizedStatus(order.status) != _statusFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = [
        order.tableName ?? '',
        order.orderNumber ?? '',
        order.customerName ?? '',
        order.customerPhone ?? '',
        order.orderType,
        ...order.items.map((i) => i.name),
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Map<String, int> get _statusCounts {
    final counts = <String, int>{'all': widget.orders.length};
    for (final order in widget.orders) {
      final key = _normalizedStatus(order.status);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts;
  }

  void _emitFilterChange() {
    widget.onFilterChanged?.call(
      _statusFilter,
      _dateFilter,
      _searchController.text.trim(),
    );
  }

  String _relativeTime(DateTime createdAt) {
    final diff = DateTime.now().difference(createdAt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) {
      final m = diff.inMinutes % 60;
      return m == 0 ? '${diff.inHours}h ago' : '${diff.inHours}h ${m}m ago';
    }
    return '${diff.inDays}d ago';
  }

  String _formatQty(double q) =>
      q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final sheetBg = isDark ? AppColors.bgDark : const Color(0xFFF8FAFC);
    final borderCol = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final formatter = widget.currencyFormatter ??
        NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        );
    final filtered = _filteredOrders;
    final counts = _statusCounts;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return Container(
      height: maxHeight,
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0F172A),
                  Color(0xFF1E293B),
                  Color(0xFF312E81),
                ],
              ),
            ),
            child: Column(
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.chefHat,
                        size: 17,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Active Kitchen Orders',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.15,
                            ),
                          ),
                          Text(
                            '${filtered.length} of ${widget.orders.length} tickets',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _soundEnabled ? 'Mute alerts' : 'Enable alerts',
                      onPressed: () {
                        setState(() => _soundEnabled = !_soundEnabled);
                        widget.onToggleSound?.call();
                      },
                      icon: Icon(
                        _soundEnabled
                            ? LucideIcons.volume2
                            : LucideIcons.volumeX,
                        size: 18,
                        color: _soundEnabled
                            ? const Color(0xFF34D399)
                            : Colors.white70,
                      ),
                    ),
                    if (widget.onRefresh != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Refresh',
                        onPressed: widget.onRefresh,
                        icon: const Icon(
                          LucideIcons.refreshCw,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        LucideIcons.x,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            color: isDark ? AppColors.cardDark : Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (_) {
                    setState(() {});
                    _emitFilterChange();
                  },
                  style: GoogleFonts.inter(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search table, order #, customer or item...',
                    hintStyle: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: context.mutedTextColor,
                    ),
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 15),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                              _emitFilterChange();
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    filled: true,
                    fillColor: isDark
                        ? AppColors.surfaceMutedDark
                        : const Color(0xFFF1F5F9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: borderCol),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: borderCol),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 30,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _dateFilters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) {
                      final (key, label) = _dateFilters[idx];
                      final active = _dateFilter == key;
                      return _FilterPill(
                        label: label,
                        active: active,
                        activeBg: const Color(0xFF0F172A),
                        onTap: () {
                          setState(() => _dateFilter = key);
                          _emitFilterChange();
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 30,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _statusFilters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) {
                      final (key, label) = _statusFilters[idx];
                      final active = _statusFilter == key;
                      final count = counts[key] ?? 0;
                      return _FilterPill(
                        label: label,
                        count: count,
                        active: active,
                        activeBg: const Color(0xFF4F46E5),
                        onTap: () {
                          setState(() => _statusFilter = key);
                          _emitFilterChange();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: borderCol),
          Expanded(
            child: widget.isLoading && widget.orders.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.clipboardList,
                                size: 40,
                                color: context.mutedTextColor
                                    .withValues(alpha: 0.55),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'No active orders found',
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: context.textColor,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Try switching filters or send a new order to kitchen.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          12,
                          12,
                          MediaQuery.of(context).padding.bottom + 18,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) => _ActiveOrderCard(
                          order: filtered[idx],
                          normalizedStatus:
                              _normalizedStatus(filtered[idx].status),
                          relativeTime: _relativeTime(filtered[idx].createdAt),
                          currencyFormatter: formatter,
                          formatQty: _formatQty,
                          onRecall: widget.onRecall,
                          onPay: widget.onPay,
                          onDelete: widget.onDelete,
                          onToggleItem: widget.onToggleItem,
                          onPriorityChanged: widget.onPriorityChanged,
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final int? count;
  final bool active;
  final Color activeBg;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    this.count,
    required this.active,
    required this.activeBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final bg = active
        ? activeBg
        : (isDark ? AppColors.surfaceMutedDark : const Color(0xFFF1F5F9));
    final fg = active
        ? Colors.white
        : (isDark ? AppColors.textMutedDark : const Color(0xFF475569));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? Colors.white.withValues(alpha: 0.22)
                        : (isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: active
                          ? Colors.white
                          : (isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF334155)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveOrderCard extends StatelessWidget {
  final QsrActiveOrderItem order;
  final String normalizedStatus;
  final String relativeTime;
  final NumberFormat currencyFormatter;
  final String Function(double) formatQty;
  final ValueChanged<QsrActiveOrderItem>? onRecall;
  final ValueChanged<QsrActiveOrderItem>? onPay;
  final ValueChanged<QsrActiveOrderItem>? onDelete;
  final void Function(
    QsrActiveOrderItem order,
    QsrActiveOrderLineItem item,
    bool isCompleted,
  )? onToggleItem;
  final void Function(QsrActiveOrderItem order, String priority)?
      onPriorityChanged;

  const _ActiveOrderCard({
    required this.order,
    required this.normalizedStatus,
    required this.relativeTime,
    required this.currencyFormatter,
    required this.formatQty,
    this.onRecall,
    this.onPay,
    this.onDelete,
    this.onToggleItem,
    this.onPriorityChanged,
  });

  String _nextPriority(String current) {
    switch (current.toLowerCase()) {
      case 'high':
        return 'urgent';
      case 'urgent':
        return 'normal';
      default:
        return 'high';
    }
  }

  String _orderTypeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'takeaway':
        return 'Takeaway';
      case 'delivery':
        return 'Delivery';
      case 'nc':
      case 'non-chargeable':
        return 'N-C';
      default:
        return 'Dine In';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final palette = _StatusCardStyle.of(normalizedStatus, isDark: isDark);
    final priorityLower = order.priority.toLowerCase();
    final priorityColor = priorityLower == 'urgent'
        ? const Color(0xFFDC2626)
        : priorityLower == 'high'
            ? const Color(0xFFD97706)
            : const Color(0xFF64748B);
    final priorityBg = priorityLower == 'urgent'
        ? const Color(0xFFFEE2E2)
        : priorityLower == 'high'
            ? const Color(0xFFFEF3C7)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9));
    final title = (order.tableName != null && order.tableName!.trim().isNotEmpty)
        ? order.tableName!.trim()
        : _orderTypeLabel(order.orderType);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: palette.accent.withValues(alpha: isDark ? 0.14 : 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
            color: palette.headerBg,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    palette.label,
                    style: GoogleFonts.poppins(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  currencyFormatter.format(order.totalAmount),
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFF8FAFC)
                        : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.clock,
                      size: 11.5,
                      color: context.mutedTextColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      relativeTime,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '• ${order.totalItemCount} item${order.totalItemCount == 1 ? '' : 's'}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.mutedTextColor,
                      ),
                    ),
                    if (order.customerName != null &&
                        order.customerName!.trim().isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '• ${order.customerName!.trim()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (order.totalItemCount > 0) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: order.progress,
                            minHeight: 5,
                            backgroundColor: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                            valueColor:
                                AlwaysStoppedAnimation<Color>(palette.accent),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${order.completedCount}/${order.totalItemCount}',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: palette.accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final item in order.items)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: onToggleItem != null
                          ? () => onToggleItem!(order, item, !item.isCompleted)
                          : null,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: item.isCompleted
                              ? (isDark
                                  ? const Color(0xFF064E3B)
                                      .withValues(alpha: 0.45)
                                  : const Color(0xFFECFDF5))
                              : (isDark
                                  ? AppColors.surfaceMutedDark
                                  : const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              item.isCompleted
                                  ? LucideIcons.checkSquare
                                  : LucideIcons.square,
                              size: 15,
                              color: item.isCompleted
                                  ? const Color(0xFF10B981)
                                  : context.mutedTextColor,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${formatQty(item.quantity)}× ${item.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: item.isCompleted
                                      ? context.mutedTextColor
                                      : context.textColor,
                                  decoration: item.isCompleted
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            if (item.isComplimentary)
                              Container(
                                margin: const EdgeInsets.only(left: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'COMP',
                                  style: GoogleFonts.inter(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: onPriorityChanged != null
                            ? () => onPriorityChanged!(
                                  order,
                                  _nextPriority(order.priority),
                                )
                            : null,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: priorityBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.flag,
                                size: 11,
                                color: priorityColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                order.priority.toUpperCase(),
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: priorityColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (onDelete != null) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onDelete!(order),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF450A0A)
                                : const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            LucideIcons.trash2,
                            size: 14,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (onRecall != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          side: const BorderSide(color: Color(0xFFC7D2FE)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: () => onRecall!(order),
                        icon: const Icon(LucideIcons.rotateCcw, size: 13),
                        label: Text(
                          'Recall',
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (onPay != null) ...[
                      const SizedBox(width: 6),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                          ),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => onPay!(order),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.indianRupee,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Pay',
                                    style: GoogleFonts.poppins(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCardStyle {
  final String label;
  final Color accent;
  final Color border;
  final Color headerBg;

  const _StatusCardStyle({
    required this.label,
    required this.accent,
    required this.border,
    required this.headerBg,
  });

  factory _StatusCardStyle.of(String status, {required bool isDark}) {
    switch (status) {
      case 'ready':
        return _StatusCardStyle(
          label: 'READY',
          accent: const Color(0xFF10B981),
          border: const Color(0xFF34D399),
          headerBg: isDark
              ? const Color(0xFF064E3B).withValues(alpha: 0.45)
              : const Color(0xFFECFDF5),
        );
      case 'preparing':
        return _StatusCardStyle(
          label: 'PREP',
          accent: const Color(0xFF2563EB),
          border: const Color(0xFF60A5FA),
          headerBg: isDark
              ? const Color(0xFF1E3A8A).withValues(alpha: 0.35)
              : const Color(0xFFEFF6FF),
        );
      case 'held':
        return _StatusCardStyle(
          label: 'HELD',
          accent: const Color(0xFF7C3AED),
          border: const Color(0xFFA78BFA),
          headerBg: isDark
              ? const Color(0xFF4C1D95).withValues(alpha: 0.35)
              : const Color(0xFFF5F3FF),
        );
      default:
        return _StatusCardStyle(
          label: 'NEW',
          accent: const Color(0xFFF59E0B),
          border: const Color(0xFFFBBF24),
          headerBg: isDark
              ? const Color(0xFF78350F).withValues(alpha: 0.35)
              : const Color(0xFFFFFBEB),
        );
    }
  }
}
