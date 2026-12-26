import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/bill_matching_utils.dart';
import '../../models/inventory_item_model.dart';

/// Suggestions tab: shows items at/below reorder level with suggested order qty.
class InventorySuggestionsTab extends StatelessWidget {
  final List<InventoryItem> items;
  final String currencySymbol;
  final ValueChanged<InventoryItem> onAddStock;

  const InventorySuggestionsTab({
    super.key,
    required this.items,
    this.currencySymbol = '₹',
    required this.onAddStock,
  });

  @override
  Widget build(BuildContext context) {
    final lowItems = items
        .where((i) => i.reorderLevel != null && i.quantity <= i.reorderLevel!)
        .toList();
    if (lowItems.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.borderColor),
        ),
        child: Column(
          children: [
            const Icon(LucideIcons.checkCircle2,
                size: 36, color: Color(0xFF10B981)),
            const SizedBox(height: 10),
            Text(
              'No reorder suggestions',
              style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'All items are above their reorder threshold.',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: context.mutedTextColor,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Reorder Suggestions (${lowItems.length})',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        ...lowItems.map((it) {
          final target = (it.reorderLevel ?? 1) * 3;
          final need = (target - it.quantity).clamp(1, double.infinity);
          final estCost = need * it.costPerUnit;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        it.name,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Have ${BillMatchingUtils.formatQty(it.quantity)} ${it.unit} • Reorder ${BillMatchingUtils.formatQty(it.reorderLevel!)} ${it.unit}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: AppColors.destructive,
                        ),
                      ),
                      Text(
                        'Suggested: +${BillMatchingUtils.formatQty(need)} ${it.unit} (~$currencySymbol${estCost.toStringAsFixed(0)})',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: () => onAddStock(it),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('+ Stock'),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

/// All FIFO Lots tab.
class InventoryLotsTab extends StatelessWidget {
  final List<InventoryLotModel> lots;
  final bool isLoading;
  final String currencySymbol;

  const InventoryLotsTab({
    super.key,
    required this.lots,
    this.isLoading = false,
    this.currencySymbol = '₹',
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.all(36),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (lots.isEmpty) {
      return _empty(context, LucideIcons.layers, 'No batch lots recorded yet');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Batch & FIFO Lots (${lots.length})',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        ...lots.map((l) {
          final status = l.isDepleted
              ? 'Depleted'
              : l.isExpired
                  ? 'Expired'
                  : l.isExpiringSoon
                      ? 'Expiring'
                      : 'Active';
          final color = l.isDepleted
              ? Colors.grey
              : l.isExpired
                  ? AppColors.destructive
                  : l.isExpiringSoon
                      ? const Color(0xFFD97706)
                      : const Color(0xFF059669);
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.itemName ?? 'Item',
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${l.lotNumber ?? "LOT"} • ${BillMatchingUtils.formatQty(l.quantityRemaining)}/${BillMatchingUtils.formatQty(l.quantityPurchased)} ${l.itemUnit ?? ""}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                      Text(
                        '$currencySymbol${BillMatchingUtils.formatQty(l.unitCost)}/${l.itemUnit ?? "unit"}${l.expiryDate != null ? " • Exp: ${l.expiryDate!.split("T").first}" : ""}',
                        style: GoogleFonts.inter(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    status,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

/// History / Transactions & Wastage tab.
class InventoryTransactionsTab extends StatelessWidget {
  final List<InventoryTransactionModel> transactions;
  final bool isLoading;
  final String title;
  final String currencySymbol;

  const InventoryTransactionsTab({
    super.key,
    required this.transactions,
    this.isLoading = false,
    required this.title,
    this.currencySymbol = '₹',
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.all(36),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (transactions.isEmpty) {
      return _empty(context, LucideIcons.history, 'No transactions recorded yet');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$title (${transactions.length})',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        ...transactions.map((tx) {
          final isPositive = tx.quantityChange >= 0;
          final color = isPositive
              ? const Color(0xFF059669)
              : AppColors.destructive;
          final dt = DateTime.tryParse(tx.createdAt);
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tx.itemName ?? 'Item',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${tx.transactionType.replaceAll("_", " ").toUpperCase()}${tx.notes != null && tx.notes!.isNotEmpty ? " • ${tx.notes}" : ""}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: context.mutedTextColor,
                        ),
                      ),
                      if (dt != null)
                        Text(
                          DateFormat('dd MMM, hh:mm a').format(dt.toLocal()),
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            color: context.mutedTextColor,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${isPositive ? "+" : ""}${BillMatchingUtils.formatQty(tx.quantityChange)} ${tx.itemUnit ?? ""}',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                    if (tx.totalCost > 0)
                      Text(
                        '$currencySymbol${tx.totalCost.toStringAsFixed(0)}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: context.mutedTextColor,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

Widget _empty(BuildContext context, IconData icon, String label) {
  return Container(
    padding: const EdgeInsets.all(32),
    decoration: BoxDecoration(
      color: context.cardColor,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.borderColor),
    ),
    child: Column(
      children: [
        Icon(icon, size: 32, color: context.mutedTextColor),
        const SizedBox(height: 10),
        Text(label, style: GoogleFonts.inter(color: context.mutedTextColor)),
      ],
    ),
  );
}
