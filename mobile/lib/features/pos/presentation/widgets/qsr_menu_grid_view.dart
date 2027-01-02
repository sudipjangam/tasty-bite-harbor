import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/pos_models.dart';

/// Menu grid view with sticky search bar, `+ Custom` shortcut chip,
/// horizontal category pills with active navy-indigo gradient, and 2-column
/// menu cards with 40x40 thumbnail (FSSAI veg/non-veg fallback), `N Sizes`,
/// `• V`/`• NV` dot, out-of-stock 86 dim badge, and floating navy qty circle.
class QsrMenuGridView extends StatefulWidget {
  final List<MenuItem> items;
  final Map<String, num> itemQuantities;
  final ValueChanged<MenuItem> onItemTap;
  final ValueChanged<MenuItem>? onOutOfStockTap;
  final VoidCallback? onCustomItemTap;
  final String? selectedCategory;
  final ValueChanged<String>? onCategoryChanged;
  final String? searchQuery;
  final ValueChanged<String>? onSearchChanged;
  final NumberFormat? currencyFormatter;
  final int? crossAxisCount;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final EdgeInsetsGeometry gridPadding;

  const QsrMenuGridView({
    super.key,
    required this.items,
    this.itemQuantities = const {},
    required this.onItemTap,
    this.onOutOfStockTap,
    this.onCustomItemTap,
    this.selectedCategory,
    this.onCategoryChanged,
    this.searchQuery,
    this.onSearchChanged,
    this.currencyFormatter,
    this.crossAxisCount,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    this.gridPadding = const EdgeInsets.fromLTRB(12, 10, 12, 96),
  });

  @override
  State<QsrMenuGridView> createState() => _QsrMenuGridViewState();
}

class _QsrMenuGridViewState extends State<QsrMenuGridView> {
  late final TextEditingController _searchController;
  late String _activeCategory;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.searchQuery ?? '');
    _activeCategory = widget.selectedCategory ?? 'All';
  }

  @override
  void didUpdateWidget(covariant QsrMenuGridView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedCategory != null &&
        widget.selectedCategory != _activeCategory) {
      _activeCategory = widget.selectedCategory!;
    }
    if (widget.searchQuery != null &&
        widget.searchQuery != _searchController.text) {
      _searchController.value = TextEditingValue(
        text: widget.searchQuery!,
        selection: TextSelection.collapsed(offset: widget.searchQuery!.length),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<String> get _categories {
    final seen = <String>{};
    final out = <String>['All'];
    for (final item in widget.items) {
      final cat = item.category.trim();
      if (cat.isNotEmpty && seen.add(cat)) {
        out.add(cat);
      }
    }
    return out;
  }

  List<MenuItem> get _filteredItems {
    final q = _searchController.text.trim().toLowerCase();
    return widget.items.where((item) {
      if (_activeCategory != 'All' &&
          item.category.trim() != _activeCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return item.name.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q) ||
          (item.description?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  num _quantityForItem(MenuItem item) {
    num total = 0;
    for (final entry in widget.itemQuantities.entries) {
      if (item.matchesCartMenuItemId(entry.key)) {
        total += entry.value;
      }
    }
    return total;
  }

  String _formatQty(num qty) {
    final d = qty.toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final headerBg = isDark ? AppColors.cardDark : Colors.white;
    final borderCol = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final categories = _categories;
    final filtered = _filteredItems;
    final formatter = widget.currencyFormatter ??
        NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        );

    return Column(
      children: [
        Container(
          color: headerBg,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) {
                          setState(() {});
                          widget.onSearchChanged?.call(v);
                        },
                        style: GoogleFonts.inter(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Search menu items...',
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
                                    widget.onSearchChanged?.call('');
                                  },
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          filled: true,
                          fillColor: isDark
                              ? AppColors.surfaceMutedDark
                              : const Color(0xFFF8FAFC),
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
                    ),
                  ),
                  if (widget.onCustomItemTap != null) ...[
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: widget.onCustomItemTap,
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF312E81)
                                : const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF6366F1)
                                  : const Color(0xFFC7D2FE),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.plus,
                                size: 14,
                                color: isDark
                                    ? const Color(0xFFC7D2FE)
                                    : const Color(0xFF4338CA),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Custom',
                                style: GoogleFonts.poppins(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? const Color(0xFFC7D2FE)
                                      : const Color(0xFF4338CA),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 32,
                child: Stack(
                  children: [
                    ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 20),
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, idx) {
                        final cat = categories[idx];
                        final active = cat == _activeCategory;
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () {
                              setState(() => _activeCategory = cat);
                              widget.onCategoryChanged?.call(cat);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                gradient: active
                                    ? const LinearGradient(
                                        colors: [
                                          Color(0xFF0F172A),
                                          Color(0xFF3730A3),
                                          Color(0xFF4F46E5),
                                        ],
                                      )
                                    : null,
                                color: active
                                    ? null
                                    : (isDark
                                        ? AppColors.surfaceMutedDark
                                        : const Color(0xFFF1F5F9)),
                                borderRadius: BorderRadius.circular(18),
                                border: active
                                    ? null
                                    : Border.all(color: borderCol),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                cat,
                                style: GoogleFonts.poppins(
                                  fontSize: 11.5,
                                  fontWeight: active
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: active
                                      ? Colors.white
                                      : (isDark
                                          ? AppColors.textMutedDark
                                          : const Color(0xFF334155)),
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: 24,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                headerBg.withValues(alpha: 0),
                                headerBg,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: borderCol),
        Expanded(
          child: _buildBody(
            context,
            filtered: filtered,
            formatter: formatter,
          ),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required List<MenuItem> filtered,
    required NumberFormat formatter,
  }) {
    if (widget.isLoading && widget.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (widget.errorMessage != null && widget.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.alertTriangle,
                size: 36,
                color: Color(0xFFEA580C),
              ),
              const SizedBox(height: 8),
              Text(
                widget.errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: context.mutedTextColor,
                ),
              ),
              if (widget.onRetry != null) ...[
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: widget.onRetry,
                  icon: const Icon(LucideIcons.refreshCw, size: 15),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.searchX,
                size: 38,
                color: context.mutedTextColor.withValues(alpha: 0.55),
              ),
              const SizedBox(height: 10),
              Text(
                'No matching items',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Try another keyword or category.',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = widget.crossAxisCount ??
            (constraints.maxWidth >= 840
                ? 4
                : constraints.maxWidth >= 600
                    ? 3
                    : 2);
        return GridView.builder(
          padding: widget.gridPadding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 10,
            mainAxisExtent: 128,
          ),
          itemCount: filtered.length,
          itemBuilder: (_, idx) {
            final item = filtered[idx];
            final qty = _quantityForItem(item);
            return _MenuItemCard(
              item: item,
              qtyText: qty > 0 ? _formatQty(qty) : null,
              priceText: formatter.format(item.price),
              onTap: item.isAvailable
                  ? () => widget.onItemTap(item)
                  : (widget.onOutOfStockTap != null
                      ? () => widget.onOutOfStockTap!(item)
                      : null),
            );
          },
        );
      },
    );
  }
}

class _MenuItemCard extends StatelessWidget {
  final MenuItem item;
  final String? qtyText;
  final String priceText;
  final VoidCallback? onTap;

  const _MenuItemCard({
    required this.item,
    required this.qtyText,
    required this.priceText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final borderCol = qtyText != null
        ? const Color(0xFF0F172A)
        : (isDark ? AppColors.borderDark : const Color(0xFFE2E8F0));
    final hasImage =
        item.imageUrl != null && item.imageUrl!.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 4),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Opacity(
            opacity: item.isAvailable ? 1.0 : 0.56,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: borderCol,
                      width: qtyText != null ? 1.5 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: isDark ? 0.2 : 0.04),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: hasImage
                                  ? Image.network(
                                      item.imageUrl!.trim(),
                                      fit: BoxFit.cover,
                                      cacheWidth: 120,
                                      errorBuilder: (_, _, _) =>
                                          _FssaiFallbackBox(isVeg: item.isVeg),
                                    )
                                  : _FssaiFallbackBox(isVeg: item.isVeg),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.w600,
                                    color: context.textColor,
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              priceText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFF8FAFC)
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _DietDotLabel(isVeg: item.isVeg),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          if (item.hasVariants)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF312E81)
                                    : const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${item.variants.length} Sizes',
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? const Color(0xFFC7D2FE)
                                      : const Color(0xFF4F46E5),
                                  height: 1.1,
                                ),
                              ),
                            )
                          else if (!item.isAvailable)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '86 • Out',
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFFDC2626),
                                  height: 1.1,
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: Text(
                                item.category,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!item.isAvailable && item.hasVariants)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '86',
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1,
                  ),
                ),
              ),
            ),
          if (qtyText != null)
            Positioned(
              top: -7,
              right: -4,
              child: Container(
                constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  shape: qtyText!.length <= 2
                      ? BoxShape.circle
                      : BoxShape.rectangle,
                  borderRadius:
                      qtyText!.length <= 2 ? null : BorderRadius.circular(11),
                  border: Border.all(color: Colors.white, width: 1.8),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x330F172A),
                      blurRadius: 4,
                      offset: Offset(0, 1.5),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  qtyText!,
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FssaiFallbackBox extends StatelessWidget {
  final bool isVeg;

  const _FssaiFallbackBox({required this.isVeg});

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final markColor =
        isVeg ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
    final bg = isVeg
        ? (isDark ? const Color(0xFF052E16) : const Color(0xFFF0FDF4))
        : (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2));

    return Container(
      color: bg,
      alignment: Alignment.center,
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          border: Border.all(color: markColor, width: 1.6),
          borderRadius: BorderRadius.circular(4),
        ),
        alignment: Alignment.center,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: markColor,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class _DietDotLabel extends StatelessWidget {
  final bool isVeg;

  const _DietDotLabel({required this.isVeg});

  @override
  Widget build(BuildContext context) {
    final color = isVeg ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 3),
        Text(
          isVeg ? 'V' : 'NV',
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}
