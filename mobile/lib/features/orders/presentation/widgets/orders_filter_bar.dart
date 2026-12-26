import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../../core/theme/app_theme.dart';

/// KPI cards, search input, source/date dropdowns, scrollable status pill strip,
/// count + sort row for Orders Management (1:1 web Image 1 parity).
class OrdersFilterBar extends StatelessWidget {
  const OrdersFilterBar({
    super.key,
    required this.activeCount,
    required this.completedCount,
    required this.totalCount,
    required this.revenue,
    required this.showRevenue,
    required this.searchController,
    required this.onSearchChanged,
    required this.sourceFilter,
    required this.onSourceChanged,
    required this.dateFilter,
    required this.onDateChanged,
    required this.selectedStatus,
    required this.statusCounts,
    required this.onStatusChanged,
    required this.sortBy,
    required this.onSortChanged,
    required this.showingCount,
    required this.onClearFilters,
    this.onExport,
    this.currencySymbol = '₹',
    this.pendingApprovalCount = 0,
  });

  final int activeCount;
  final int completedCount;
  final int totalCount;
  final double revenue;
  final bool showRevenue;

  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;

  final String sourceFilter;
  final ValueChanged<String> onSourceChanged;

  final String dateFilter;
  final ValueChanged<String> onDateChanged;

  final String selectedStatus;
  final Map<String, int> statusCounts;
  final ValueChanged<String> onStatusChanged;

  final String sortBy;
  final ValueChanged<String> onSortChanged;

  final int showingCount;
  final VoidCallback onClearFilters;
  final VoidCallback? onExport;
  final String currencySymbol;
  final int pendingApprovalCount;

  static const List<MapEntry<String, String>> sourceOptions = [
    MapEntry('all', 'All Sources'),
    MapEntry('pos', 'POS'),
    MapEntry('swiggy', 'Swiggy'),
    MapEntry('zomato', 'Zomato'),
    MapEntry('magicpin', 'Magicpin'),
    MapEntry('urbanpiper', 'UrbanPiper'),
    MapEntry('table', 'Table'),
    MapEntry('qr', 'QR'),
    MapEntry('manual', 'Manual'),
    MapEntry('quickserve', 'QuickServe'),
    MapEntry('room_service', 'Room Service'),
  ];

  static const List<MapEntry<String, String>> dateOptions = [
    MapEntry('today', 'Today'),
    MapEntry('yesterday', 'Yesterday'),
    MapEntry('last7days', 'Last 7 Days'),
    MapEntry('last30days', 'Last 30 Days'),
    MapEntry('lastMonth', 'Last Month'),
    MapEntry('all', 'All Time'),
  ];

  static const List<MapEntry<String, String>> statusTabs = [
    MapEntry('all', 'All Orders'),
    MapEntry('pending', 'New'),
    MapEntry('preparing', 'Preparing'),
    MapEntry('ready', 'Ready'),
    MapEntry('completed', 'Completed'),
    MapEntry('held', 'Held'),
    MapEntry('cancelled', 'Cancelled'),
    MapEntry('pay_later', 'Pay Later'),
    MapEntry('pending_approval', 'QR Pending'),
  ];

  static const List<MapEntry<String, String>> sortOptions = [
    MapEntry('newest', 'Newest first'),
    MapEntry('oldest', 'Oldest first'),
    MapEntry('highest', 'Highest amount'),
  ];

  bool get _hasActiveFilters =>
      searchController.text.trim().isNotEmpty ||
      sourceFilter != 'all' ||
      dateFilter != 'today' ||
      selectedStatus != 'all';

  String _formatRevenue(double value) {
    final fmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: currencySymbol,
      decimalDigits: 0,
    );
    return fmt.format(value);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final safeSource =
        sourceOptions.any((e) => e.key == sourceFilter) ? sourceFilter : 'all';
    final safeDate =
        dateOptions.any((e) => e.key == dateFilter) ? dateFilter : 'today';
    final safeSort =
        sortOptions.any((e) => e.key == sortBy) ? sortBy : 'newest';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 4 Gradient KPI Cards in 1 clean row (3 when showRevenue is false)
        Row(
          children: [
            Expanded(
              child: _KpiGradientCard(
                label: 'ACTIVE',
                value: '$activeCount',
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF97316), Color(0xFFEA580C)],
                ),
                subtitle: pendingApprovalCount > 0
                    ? '+$pendingApprovalCount QR'
                    : null,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: _KpiGradientCard(
                label: 'DONE',
                value: '$completedCount',
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF10B981), Color(0xFF059669)],
                ),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: _KpiGradientCard(
                label: 'TOTAL',
                value: '$totalCount',
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2563EB), Color(0xFF1E3A8A)],
                ),
              ),
            ),
            if (showRevenue) ...[
              const SizedBox(width: 7),
              Expanded(
                child: _KpiGradientCard(
                  label: 'REVENUE',
                  value: _formatRevenue(revenue),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
                  ),
                ),
              ),
            ],
          ],
        ),

        const SizedBox(height: 12),

        // Search box
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: searchController,
          builder: (context, value, _) {
            return TextField(
              controller: searchController,
              onChanged: onSearchChanged,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: context.textColor,
              ),
              decoration: InputDecoration(
                hintText: 'Search orders...',
                hintStyle: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: context.mutedTextColor,
                ),
                prefixIcon: Icon(
                  LucideIcons.search,
                  size: 17,
                  color: context.mutedTextColor,
                ),
                suffixIcon: value.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          LucideIcons.x,
                          size: 16,
                          color: context.mutedTextColor,
                        ),
                        onPressed: () {
                          searchController.clear();
                          onSearchChanged('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: context.cardColor,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: AppColors.primary, width: 1.4),
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 10),

        // Side-by-side dropdowns: All Sources | Today
        Row(
          children: [
            Expanded(
              child: _StyledDropdownField(
                icon: LucideIcons.layers,
                value: safeSource,
                options: sourceOptions,
                onChanged: onSourceChanged,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StyledDropdownField(
                icon: LucideIcons.calendar,
                value: safeDate,
                options: dateOptions,
                onChanged: onDateChanged,
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Scrollable status pill strip with counts
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: statusTabs.map((entry) {
              final key = entry.key;
              final label = entry.value;
              final isActive = selectedStatus == key;
              final count = statusCounts[key] ??
                  (key == 'pending_approval' ? pendingApprovalCount : 0);
              final isQrTab = key == 'pending_approval';

              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    onTap: () => onStatusChanged(key),
                    borderRadius: BorderRadius.circular(24),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7.5,
                      ),
                      decoration: BoxDecoration(
                        gradient: isActive
                            ? const LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [Color(0xFF0F172A), Color(0xFFEA580C)],
                              )
                            : null,
                        color: isActive ? null : context.cardColor,
                        borderRadius: BorderRadius.circular(24),
                        border: isActive
                            ? null
                            : Border.all(
                                color: isQrTab && count > 0
                                    ? const Color(0xFF8B5CF6)
                                        .withValues(alpha: 0.65)
                                    : context.borderColor,
                              ),
                        boxShadow: isActive
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFEA580C)
                                      .withValues(alpha: 0.25),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isQrTab && count > 0 && !isActive) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: Color(0xFF8B5CF6),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            label,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight:
                                  isActive ? FontWeight.w700 : FontWeight.w600,
                              color: isActive
                                  ? Colors.white
                                  : context.textColor,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? Colors.white.withValues(alpha: 0.22)
                                  : (isQrTab && count > 0
                                      ? const Color(0xFF8B5CF6)
                                          .withValues(alpha: isDark ? 0.28 : 0.14)
                                      : context.surfaceMutedColor),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '$count',
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: isActive
                                    ? Colors.white
                                    : (isQrTab && count > 0
                                        ? (isDark
                                            ? const Color(0xFFC4B5FD)
                                            : const Color(0xFF6D28D9))
                                        : context.mutedTextColor),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),

        const SizedBox(height: 10),

        // Showing N orders + Clear + Sort (+ optional Export)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Showing $showingCount ${showingCount == 1 ? 'order' : 'orders'}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.mutedTextColor,
                  ),
                ),
                if (_hasActiveFilters) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: onClearFilters,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.rotateCcw,
                            size: 11,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Clear',
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onExport != null) ...[
                  InkWell(
                    onTap: onExport,
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.download,
                            size: 12.5,
                            color: context.textColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Export',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: context.textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                    color: context.cardColor,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: safeSort,
                      isDense: true,
                      borderRadius: BorderRadius.circular(12),
                      dropdownColor: context.cardColor,
                      icon: Icon(
                        LucideIcons.chevronDown,
                        size: 14,
                        color: context.mutedTextColor,
                      ),
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                      selectedItemBuilder: (ctx) => sortOptions
                          .map(
                            (o) => Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Sort: ${o.value}',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: ctx.textColor,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      items: sortOptions
                          .map(
                            (o) => DropdownMenuItem<String>(
                              value: o.key,
                              child: Text(o.value),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) onSortChanged(val);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _KpiGradientCard extends StatelessWidget {
  const _KpiGradientCard({
    required this.label,
    required this.value,
    required this.gradient,
    this.subtitle,
  });

  final String label;
  final String value;
  final LinearGradient gradient;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: gradient.colors.first.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: GoogleFonts.poppins(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                height: 1.1,
                color: Colors.white,
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StyledDropdownField extends StatelessWidget {
  const _StyledDropdownField({
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final IconData icon;
  final String value;
  final List<MapEntry<String, String>> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14.5, color: context.mutedTextColor),
          const SizedBox(width: 7),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                isDense: true,
                borderRadius: BorderRadius.circular(12),
                dropdownColor: context.cardColor,
                icon: Icon(
                  LucideIcons.chevronDown,
                  size: 15,
                  color: context.mutedTextColor,
                ),
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
                items: options
                    .map(
                      (o) => DropdownMenuItem<String>(
                        value: o.key,
                        child: Text(
                          o.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) onChanged(val);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
