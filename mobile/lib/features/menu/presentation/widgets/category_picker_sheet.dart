import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/menu_item_model.dart';
import 'menu_helpers.dart';

/// Mirror of web `CategoryPickerSheet.tsx`.
class CategoryPickerSheet extends StatefulWidget {
  final List<String> categories;
  final Map<String, List<MenuItem>> groupedItems;
  final String activeCategory;
  final int totalItemsCount;
  final ValueChanged<String> onSelect;

  const CategoryPickerSheet({
    super.key,
    required this.categories,
    required this.groupedItems,
    required this.activeCategory,
    required this.totalItemsCount,
    required this.onSelect,
  });

  static Future<void> show(
    BuildContext context, {
    required List<String> categories,
    required Map<String, List<MenuItem>> groupedItems,
    required String activeCategory,
    required int totalItemsCount,
    required ValueChanged<String> onSelect,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CategoryPickerSheet(
        categories: categories,
        groupedItems: groupedItems,
        activeCategory: activeCategory,
        totalItemsCount: totalItemsCount,
        onSelect: onSelect,
      ),
    );
  }

  @override
  State<CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<CategoryPickerSheet> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.categories
        : widget.categories
            .where((c) => c.toLowerCase().contains(q))
            .toList();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.layers,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'All Categories',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1FAE5),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${widget.categories.length}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF047857),
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(LucideIcons.x, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    suffixIcon: q.isNotEmpty
                        ? TextButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                            child: const Text('Clear',
                                style: TextStyle(fontSize: 12)),
                          )
                        : null,
                    hintText: 'Search category name...',
                    isDense: true,
                    filled: true,
                    fillColor: context.surfaceMutedColor,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: context.borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: context.borderColor),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(14),
              children: [
                if (q.isEmpty) ...[
                  _catTile(
                    context,
                    selected: widget.activeCategory == 'all',
                    emoji: '✨',
                    title: 'All Categories',
                    count: widget.totalItemsCount,
                    isAll: true,
                    onTap: () {
                      widget.onSelect('all');
                      Navigator.of(context).pop();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        'No category matches "$q"',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ),
                  )
                else
                  ...filtered.map((cat) => Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: _catTile(
                          context,
                          selected: widget.activeCategory == cat,
                          emoji: getCategoryEmoji(cat),
                          title: cat,
                          count: widget.groupedItems[cat]?.length ?? 0,
                          onTap: () {
                            widget.onSelect(cat);
                            Navigator.of(context).pop();
                          },
                        ),
                      )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _catTile(
    BuildContext context, {
    required bool selected,
    required String emoji,
    required String title,
    required int count,
    bool isAll = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          gradient: selected && isAll
              ? const LinearGradient(
                  colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                )
              : null,
          color: selected && isAll
              ? null
              : selected
                  ? const Color(0xFFECFDF5)
                  : context.surfaceMutedColor.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xFF10B981)
                : context.borderColor,
          ),
        ),
        child: Row(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected && isAll
                      ? Colors.white
                      : selected
                          ? const Color(0xFF047857)
                          : context.textColor,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: selected && isAll
                    ? Colors.white.withValues(alpha: 0.22)
                    : selected
                        ? const Color(0xFF10B981)
                        : context.cardColor,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                isAll ? '$count items' : '$count',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? Colors.white
                      : context.mutedTextColor,
                ),
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(
                LucideIcons.check,
                size: 16,
                color: isAll ? Colors.white : const Color(0xFF059669),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
