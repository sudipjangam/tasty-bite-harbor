import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/bill_matching_utils.dart';
import '../../data/inventory_service.dart';
import '../../models/inventory_item_model.dart';

/// Matches web `src/components/Inventory/InventoryItemDetail.tsx` (FIFO batches & waste).
class InventoryItemDetailSheet extends StatefulWidget {
  final InventoryItem item;
  final String restaurantId;
  final String currencySymbol;
  final VoidCallback onAddStock;
  final VoidCallback onEdit;
  final VoidCallback? onLinkBarcode;
  final VoidCallback onDelete;
  final VoidCallback onChanged;

  const InventoryItemDetailSheet({
    super.key,
    required this.item,
    required this.restaurantId,
    this.currencySymbol = '₹',
    required this.onAddStock,
    required this.onEdit,
    this.onLinkBarcode,
    required this.onDelete,
    required this.onChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required InventoryItem item,
    required String restaurantId,
    String currencySymbol = '₹',
    required VoidCallback onAddStock,
    required VoidCallback onEdit,
    VoidCallback? onLinkBarcode,
    required VoidCallback onDelete,
    required VoidCallback onChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InventoryItemDetailSheet(
        item: item,
        restaurantId: restaurantId,
        currencySymbol: currencySymbol,
        onAddStock: onAddStock,
        onEdit: onEdit,
        onLinkBarcode: onLinkBarcode,
        onDelete: onDelete,
        onChanged: onChanged,
      ),
    );
  }

  @override
  State<InventoryItemDetailSheet> createState() =>
      _InventoryItemDetailSheetState();
}

class _InventoryItemDetailSheetState extends State<InventoryItemDetailSheet> {
  List<InventoryLotModel> _lots = [];
  bool _loading = true;
  String? _busyLotId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final lots = await InventoryService.fetchItemLots(widget.item.id);
      if (!mounted) return;
      setState(() {
        _lots = lots;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markWaste(InventoryLotModel lot) async {
    setState(() => _busyLotId = lot.id);
    try {
      await InventoryService.markLotAsWaste(
        restaurantId: widget.restaurantId,
        item: widget.item,
        lot: lot,
      );
      widget.onChanged();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Expired batch marked as waste.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyLotId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLow = widget.item.isLowStock;
    final usedCost = _lots.fold<double>(
      0,
      (s, l) => s + ((l.quantityPurchased - l.quantityRemaining) * l.unitCost),
    );
    final remValue = _lots.fold<double>(
      0,
      (s, l) => s + (l.quantityRemaining * l.unitCost),
    );

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 14, 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isLow
                    ? const [Color(0xFFEF4444), Color(0xFFE11D48)]
                    : const [Color(0xFF10B981), Color(0xFF059669)],
              ),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.package, color: Colors.white, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item.name,
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${widget.item.category} • ${BillMatchingUtils.formatQty(widget.item.quantity)} ${widget.item.unit} in stock',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                      if (widget.item.barcode != null &&
                          widget.item.barcode!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.scanLine,
                              size: 12,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                widget.item.barcode!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.robotoMono(
                                  fontSize: 11,
                                  color: Colors.white.withValues(alpha: 0.92),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, color: Colors.white),
                ),
              ],
            ),
          ),

          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Action buttons
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onAddStock();
                        },
                        icon: const Icon(LucideIcons.plus, size: 15),
                        label: const Text('Add Stock Batch'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onEdit();
                        },
                        icon: const Icon(LucideIcons.edit, size: 15),
                        label: const Text('Edit'),
                      ),
                      if (widget.onLinkBarcode != null)
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onLinkBarcode!();
                          },
                          icon: const Icon(LucideIcons.scanLine, size: 15),
                          label: Text(
                            widget.item.barcode != null &&
                                    widget.item.barcode!.trim().isNotEmpty
                                ? 'Change Barcode'
                                : 'Link Barcode',
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onDelete();
                        },
                        icon: const Icon(LucideIcons.trash2,
                            size: 15, color: AppColors.destructive),
                        label: const Text(
                          'Delete',
                          style: TextStyle(color: AppColors.destructive),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // FIFO Summary
                  Row(
                    children: [
                      Expanded(
                        child: _FifoMetric(
                          label: 'Used Value (FIFO)',
                          value:
                              '${widget.currencySymbol}${usedCost.toStringAsFixed(0)}',
                          color: const Color(0xFF4F46E5),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _FifoMetric(
                          label: 'Remaining Value',
                          value:
                              '${widget.currencySymbol}${remValue.toStringAsFixed(0)}',
                          color: const Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Text(
                    'Batch / Lot History (${_lots.length})',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 8),

                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_lots.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        'No batch lots recorded yet. Tap "Add Stock Batch" to create one.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    )
                  else
                    ..._lots.map((lot) {
                      final status = lot.isDepleted
                          ? 'Depleted'
                          : lot.isExpired
                              ? 'Expired'
                              : lot.isExpiringSoon
                                  ? 'Expiring Soon'
                                  : 'Active';
                      final statusColor = lot.isDepleted
                          ? Colors.grey
                          : lot.isExpired
                              ? AppColors.destructive
                              : lot.isExpiringSoon
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF059669);
                      final pDate = DateTime.tryParse(lot.purchaseDate);
                      final expDate = lot.expiryDate != null
                          ? DateTime.tryParse(lot.expiryDate!)
                          : null;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.surfaceMutedColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: lot.isExpired
                                ? AppColors.destructive.withValues(alpha: 0.4)
                                : context.borderColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    lot.lotNumber ?? 'LOT',
                                    style: GoogleFonts.robotoMono(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    status,
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Remaining: ${BillMatchingUtils.formatQty(lot.quantityRemaining)} / ${BillMatchingUtils.formatQty(lot.quantityPurchased)} ${widget.item.unit}  •  ${widget.currencySymbol}${BillMatchingUtils.formatQty(lot.unitCost)}/${widget.item.unit}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Purchased: ${pDate != null ? DateFormat("dd MMM yyyy").format(pDate) : lot.purchaseDate}${expDate != null ? "  •  Exp: ${DateFormat("dd MMM yyyy").format(expDate)}" : ""}',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: context.mutedTextColor,
                              ),
                            ),
                            if (lot.isExpired && lot.quantityRemaining > 0) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: _busyLotId == lot.id
                                      ? null
                                      : () => _markWaste(lot),
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 14,
                                    color: AppColors.destructive,
                                  ),
                                  label: const Text(
                                    'Mark as Waste',
                                    style:
                                        TextStyle(color: AppColors.destructive),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FifoMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _FifoMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: context.mutedTextColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
