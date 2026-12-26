import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/bill_matching_utils.dart';
import '../../models/inventory_item_model.dart';

/// Matches web `src/components/Inventory/Stocktake.tsx` & Image 6.
class InventoryStocktakeTab extends StatefulWidget {
  final List<InventoryItem> items;
  final Future<void> Function(Map<String, double> actualCounts)
      onProcessAdjustments;

  const InventoryStocktakeTab({
    super.key,
    required this.items,
    required this.onProcessAdjustments,
  });

  @override
  State<InventoryStocktakeTab> createState() => _InventoryStocktakeTabState();
}

class _InventoryStocktakeTabState extends State<InventoryStocktakeTab> {
  static const int _pageSize = 10;
  final _searchCtrl = TextEditingController();
  final Map<String, double> _actualCounts = {};
  int _page = 1;
  bool _submitting = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<InventoryItem> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return widget.items;
    return widget.items
        .where((i) =>
            i.name.toLowerCase().contains(q) ||
            i.category.toLowerCase().contains(q))
        .toList();
  }

  int get _discrepanciesCount {
    var count = 0;
    for (final it in widget.items) {
      final actual = _actualCounts[it.id];
      if (actual != null && (actual - it.quantity).abs() > 0.0001) {
        count++;
      }
    }
    return count;
  }

  Future<void> _submit() async {
    if (_discrepanciesCount == 0 || _submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.onProcessAdjustments(Map<String, double>.from(_actualCounts));
      if (!mounted) return;
      setState(() {
        _actualCounts.clear();
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stocktake failed: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    final totalPages =
        filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _pageSize) + 1;
    final safePage = _page.clamp(1, totalPages);
    final start = (safePage - 1) * _pageSize;
    final end = (start + _pageSize).clamp(0, filtered.length);
    final pageItems = filtered.sublist(start, end);
    final diffs = _discrepanciesCount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.calculator,
                size: 20, color: Color(0xFF10B981)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Physical Stocktake Audit',
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF059669),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Reconcile physical inventory with system quantities',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: context.mutedTextColor,
          ),
        ),
        const SizedBox(height: 12),

        // Search + Process Adjustments
        Row(
          children: [
            Expanded(
              flex: 4,
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() => _page = 1),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                  hintText: 'Search',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  filled: true,
                  fillColor: context.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: SizedBox(
                height: 42,
                child: ElevatedButton.icon(
                  onPressed: diffs == 0 || _submitting ? null : _submit,
                  icon: _submitting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(LucideIcons.save, size: 15),
                  label: Text(
                    'Process Adjustments ($diffs)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    disabledBackgroundColor: const Color(0xFF86D0B5),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Scrollable audit table
        Container(
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  headingRowHeight: 42,
                  dataRowMinHeight: 54,
                  dataRowMaxHeight: 62,
                  headingRowColor: WidgetStatePropertyAll(
                    isDark ? AppColors.surfaceMutedDark : const Color(0xFFF8FAFC),
                  ),
                  columns: const [
                    DataColumn(label: Text('Item Name')),
                    DataColumn(label: Text('System Qty')),
                    DataColumn(label: Text('Actual Qty')),
                    DataColumn(label: Text('Variance')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: pageItems.map((item) {
                    final actual = _actualCounts[item.id];
                    final variance = actual != null ? actual - item.quantity : null;
                    final isMod = variance != null && variance.abs() > 0.0001;
                    final statusLabel = !isMod
                        ? 'Match'
                        : (variance > 0 ? 'Surplus' : 'Loss');
                    final statusColor = !isMod
                        ? const Color(0xFF16A34A)
                        : (variance > 0
                            ? const Color(0xFF2563EB)
                            : const Color(0xFFDC2626));

                    return DataRow(
                      color: isMod
                          ? WidgetStatePropertyAll(
                              const Color(0xFFFFFBEB).withValues(alpha: 0.7),
                            )
                          : null,
                      cells: [
                        DataCell(
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: Text(
                              item.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${BillMatchingUtils.formatQty(item.quantity)} ${item.unit}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        DataCell(
                          SizedBox(
                            width: 78,
                            child: TextFormField(
                              key: ValueKey('st_${item.id}'),
                              initialValue: actual != null
                                  ? BillMatchingUtils.formatQty(actual)
                                  : '',
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: InputDecoration(
                                hintText:
                                    BillMatchingUtils.formatQty(item.quantity),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                              ),
                              onChanged: (v) {
                                final parsed =
                                    v.trim().isEmpty ? null : double.tryParse(v);
                                setState(() {
                                  if (parsed == null) {
                                    _actualCounts.remove(item.id);
                                  } else {
                                    _actualCounts[item.id] = parsed;
                                  }
                                });
                              },
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            variance == null
                                ? '-'
                                : '${variance > 0 ? "+" : ""}${BillMatchingUtils.formatQty(variance)}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: variance == null || variance == 0
                                  ? context.mutedTextColor
                                  : statusColor,
                            ),
                          ),
                        ),
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              statusLabel,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),

              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'No items found matching your search.',
                      style: GoogleFonts.inter(color: context.mutedTextColor),
                    ),
                  ),
                ),

              // Pagination footer
              if (totalPages > 1)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Showing ${start + 1}–$end of ${filtered.length}',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: safePage > 1
                            ? () => setState(() => _page = safePage - 1)
                            : null,
                        icon: const Icon(LucideIcons.chevronLeft, size: 17),
                      ),
                      for (var p = 1; p <= totalPages && p <= 4; p++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: InkWell(
                            onTap: () => setState(() => _page = p),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 30,
                              height: 30,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p == safePage
                                    ? const Color(0xFF059669)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: p == safePage
                                      ? const Color(0xFF059669)
                                      : border,
                                ),
                              ),
                              child: Text(
                                '$p',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p == safePage
                                      ? Colors.white
                                      : context.textColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: safePage < totalPages
                            ? () => setState(() => _page = safePage + 1)
                            : null,
                        icon: const Icon(LucideIcons.chevronRight, size: 17),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
