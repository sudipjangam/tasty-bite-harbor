import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Lightweight past order view-model for [QsrPastOrdersSheet].
class QsrPastOrderItem {
  final String id;
  final String? orderNumber;
  final String? tableName;
  final String orderType;
  final String? customerName;
  final String? customerPhone;
  final String status;
  final String? paymentMethod;
  final double totalAmount;
  final double discountAmount;
  final int itemCount;
  final List<String> itemsSummary;
  final DateTime createdAt;
  final String? ncReason;

  const QsrPastOrderItem({
    required this.id,
    this.orderNumber,
    this.tableName,
    this.orderType = 'dine_in',
    this.customerName,
    this.customerPhone,
    this.status = 'completed',
    this.paymentMethod,
    required this.totalAmount,
    this.discountAmount = 0,
    this.itemCount = 0,
    this.itemsSummary = const [],
    required this.createdAt,
    this.ncReason,
  });
}

/// Past orders bottom sheet with navy header, search, date pills, status filter,
/// completed/cancelled/NC cards, payment method chip, Reprint & WhatsApp buttons.
class QsrPastOrdersSheet extends StatefulWidget {
  final List<QsrPastOrderItem> orders;
  final bool isLoading;
  final String selectedDateFilter;
  final String selectedStatusFilter;
  final NumberFormat? currencyFormatter;
  final VoidCallback? onRefresh;
  final ValueChanged<QsrPastOrderItem>? onReprint;
  final ValueChanged<QsrPastOrderItem>? onWhatsApp;
  final void Function(
    String statusFilter,
    String dateFilter,
    String searchQuery,
  )? onFilterChanged;

  const QsrPastOrdersSheet({
    super.key,
    required this.orders,
    this.isLoading = false,
    this.selectedDateFilter = 'today',
    this.selectedStatusFilter = 'all',
    this.currencyFormatter,
    this.onRefresh,
    this.onReprint,
    this.onWhatsApp,
    this.onFilterChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required List<QsrPastOrderItem> orders,
    bool isLoading = false,
    String selectedDateFilter = 'today',
    String selectedStatusFilter = 'all',
    NumberFormat? currencyFormatter,
    VoidCallback? onRefresh,
    ValueChanged<QsrPastOrderItem>? onReprint,
    ValueChanged<QsrPastOrderItem>? onWhatsApp,
    void Function(
      String statusFilter,
      String dateFilter,
      String searchQuery,
    )? onFilterChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => QsrPastOrdersSheet(
        orders: orders,
        isLoading: isLoading,
        selectedDateFilter: selectedDateFilter,
        selectedStatusFilter: selectedStatusFilter,
        currencyFormatter: currencyFormatter,
        onRefresh: onRefresh,
        onReprint: onReprint,
        onWhatsApp: onWhatsApp,
        onFilterChanged: onFilterChanged,
      ),
    );
  }

  @override
  State<QsrPastOrdersSheet> createState() => _QsrPastOrdersSheetState();
}

class _QsrPastOrdersSheetState extends State<QsrPastOrdersSheet> {
  static const _dateFilters = <(String, String)>[
    ('today', 'Today'),
    ('yesterday', 'Yesterday'),
    ('last_7_days', 'Last 7 Days'),
    ('this_month', 'This Month'),
  ];

  static const _statusFilters = <(String, String)>[
    ('all', 'All'),
    ('completed', 'Completed'),
    ('cancelled', 'Cancelled'),
    ('nc', 'N-C'),
  ];

  final TextEditingController _searchController = TextEditingController();
  late String _dateFilter;
  late String _statusFilter;

  @override
  void initState() {
    super.initState();
    _dateFilter = widget.selectedDateFilter;
    _statusFilter = widget.selectedStatusFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _normalizedStatus(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'non-chargeable' || lower == 'non_chargeable') return 'nc';
    if (lower == 'paid' || lower == 'served') return 'completed';
    return lower;
  }

  List<QsrPastOrderItem> get _filteredOrders {
    final q = _searchController.text.trim().toLowerCase();
    return widget.orders.where((order) {
      if (_statusFilter != 'all' &&
          _normalizedStatus(order.status) != _statusFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = [
        order.orderNumber ?? '',
        order.tableName ?? '',
        order.customerName ?? '',
        order.customerPhone ?? '',
        order.paymentMethod ?? '',
        ...order.itemsSummary,
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  void _emitFilterChange() {
    widget.onFilterChanged?.call(
      _statusFilter,
      _dateFilter,
      _searchController.text.trim(),
    );
  }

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
    final timeFormat = DateFormat('dd MMM, hh:mm a');
    final filtered = _filteredOrders;

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.9,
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
                        LucideIcons.history,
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
                            'Past Orders',
                            style: GoogleFonts.poppins(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.15,
                            ),
                          ),
                          Text(
                            '${filtered.length} records',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.onRefresh != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onRefresh,
                        icon: const Icon(
                          LucideIcons.refreshCw,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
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
                    hintText: 'Search bill #, table, phone or payment...',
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
                      return _PastPill(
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
                      return _PastPill(
                        label: label,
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
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.receipt,
                              size: 40,
                              color: context.mutedTextColor
                                  .withValues(alpha: 0.55),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No past orders found',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ],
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
                        itemBuilder: (_, idx) => _PastOrderCard(
                          order: filtered[idx],
                          normalizedStatus:
                              _normalizedStatus(filtered[idx].status),
                          formattedTime:
                              timeFormat.format(filtered[idx].createdAt),
                          currencyFormatter: formatter,
                          onReprint: widget.onReprint,
                          onWhatsApp: widget.onWhatsApp,
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _PastPill extends StatelessWidget {
  final String label;
  final bool active;
  final Color activeBg;
  final VoidCallback onTap;

  const _PastPill({
    required this.label,
    required this.active,
    required this.activeBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
          decoration: BoxDecoration(
            color: active
                ? activeBg
                : (isDark
                    ? AppColors.surfaceMutedDark
                    : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active
                  ? Colors.white
                  : (isDark
                      ? AppColors.textMutedDark
                      : const Color(0xFF475569)),
            ),
          ),
        ),
      ),
    );
  }
}

class _PastOrderCard extends StatelessWidget {
  final QsrPastOrderItem order;
  final String normalizedStatus;
  final String formattedTime;
  final NumberFormat currencyFormatter;
  final ValueChanged<QsrPastOrderItem>? onReprint;
  final ValueChanged<QsrPastOrderItem>? onWhatsApp;

  const _PastOrderCard({
    required this.order,
    required this.normalizedStatus,
    required this.formattedTime,
    required this.currencyFormatter,
    this.onReprint,
    this.onWhatsApp,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final borderCol = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final isCancelled = normalizedStatus == 'cancelled';
    final isNc = normalizedStatus == 'nc';

    final statusColor = isCancelled
        ? const Color(0xFFDC2626)
        : isNc
            ? const Color(0xFFD97706)
            : const Color(0xFF059669);
    final statusBg = isCancelled
        ? (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEE2E2))
        : isNc
            ? (isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7))
            : (isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5));
    final statusLabel = isCancelled
        ? 'CANCELLED'
        : isNc
            ? 'N-C'
            : normalizedStatus == 'refunded'
                ? 'REFUNDED'
                : 'COMPLETED';

    final headline = (order.tableName != null && order.tableName!.isNotEmpty)
        ? order.tableName!
        : (order.orderNumber != null && order.orderNumber!.isNotEmpty)
            ? '#${order.orderNumber}'
            : order.orderType.toUpperCase();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusLabel,
                  style: GoogleFonts.poppins(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: statusColor,
                    height: 1.1,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              Text(
                currencyFormatter.format(order.totalAmount),
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isCancelled
                      ? context.mutedTextColor
                      : (isDark
                          ? const Color(0xFFF8FAFC)
                          : const Color(0xFF0F172A)),
                  decoration: isCancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                formattedTime,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: context.mutedTextColor,
                ),
              ),
              if (order.paymentMethod != null &&
                  order.paymentMethod!.trim().isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    order.paymentMethod!.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? const Color(0xFF93C5FD)
                          : const Color(0xFF1D4ED8),
                    ),
                  ),
                ),
              if (order.itemCount > 0)
                Text(
                  '${order.itemCount} item${order.itemCount == 1 ? '' : 's'}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: context.mutedTextColor,
                  ),
                ),
            ],
          ),
          if (order.itemsSummary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              order.itemsSummary.join(', '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: context.mutedTextColor,
              ),
            ),
          ],
          if (order.ncReason != null && order.ncReason!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Reason: ${order.ncReason!.trim()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFD97706),
              ),
            ),
          ],
          const SizedBox(height: 9),
          Row(
            children: [
              if (order.customerName != null &&
                  order.customerName!.trim().isNotEmpty)
                Expanded(
                  child: Text(
                    order.customerName!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: context.textColor,
                    ),
                  ),
                )
              else
                const Spacer(),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF0F172A),
                  side: BorderSide(color: borderCol),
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
                onPressed: onReprint != null ? () => onReprint!(order) : null,
                icon: const Icon(LucideIcons.printer, size: 13),
                label: Text(
                  'Reprint',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF059669),
                  backgroundColor: isDark
                      ? const Color(0xFF064E3B).withValues(alpha: 0.3)
                      : const Color(0xFFECFDF5),
                  side: BorderSide(
                    color: const Color(0xFF10B981).withValues(alpha: 0.55),
                  ),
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
                onPressed:
                    onWhatsApp != null ? () => onWhatsApp!(order) : null,
                icon: const Icon(LucideIcons.messageCircle, size: 13),
                label: Text(
                  'WhatsApp',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
