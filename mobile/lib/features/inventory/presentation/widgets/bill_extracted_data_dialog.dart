import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/bill_matching_utils.dart';
import '../../data/inventory_service.dart';
import '../../models/inventory_item_model.dart';

/// Matches web `src/components/Inventory/BillExtractedDataDialog.tsx`.
class BillExtractedDataDialog extends StatefulWidget {
  final ExtractedBillData extractedData;
  final String restaurantId;
  final List<InventoryItem> existingItems;
  final List<SupplierModel> existingSuppliers;
  final String currencySymbol;
  final VoidCallback onSaved;

  const BillExtractedDataDialog({
    super.key,
    required this.extractedData,
    required this.restaurantId,
    required this.existingItems,
    required this.existingSuppliers,
    this.currencySymbol = '₹',
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    required ExtractedBillData extractedData,
    required String restaurantId,
    required List<InventoryItem> existingItems,
    required List<SupplierModel> existingSuppliers,
    String currencySymbol = '₹',
    required VoidCallback onSaved,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BillExtractedDataDialog(
        extractedData: extractedData,
        restaurantId: restaurantId,
        existingItems: existingItems,
        existingSuppliers: existingSuppliers,
        currencySymbol: currencySymbol,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<BillExtractedDataDialog> createState() =>
      _BillExtractedDataDialogState();
}

class _BillExtractedDataDialogState extends State<BillExtractedDataDialog> {
  late final TextEditingController _vendorNameCtrl;
  late final TextEditingController _vendorPhoneCtrl;
  late final TextEditingController _vendorAddressCtrl;
  late final TextEditingController _invoiceNoCtrl;
  late String _invoiceDate;
  String? _matchedSupplierId;
  late List<ExtractedBillItem> _items;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.extractedData;
    _vendorNameCtrl = TextEditingController(text: d.vendorName ?? '');
    _vendorPhoneCtrl = TextEditingController(text: d.vendorMobile ?? '');
    _vendorAddressCtrl = TextEditingController(text: d.vendorAddress ?? '');
    _invoiceNoCtrl = TextEditingController(text: d.invoiceNumber ?? '');
    _invoiceDate = d.invoiceDate ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
    _matchedSupplierId = BillMatchingUtils.findBestSupplierMatch(
      d.vendorName,
      widget.existingSuppliers,
    )?.id;

    _items = d.items.map((raw) {
      final norm = BillMatchingUtils.normalizeExtractedItem(raw);
      final match = BillMatchingUtils.findBestInventoryMatch(
        norm.itemName,
        widget.existingItems,
      );
      norm.quantity = norm.actualQuantity ?? norm.quantity;
      norm.unit = BillMatchingUtils.normalizeUnitString(
        norm.actualUnit ?? norm.unit,
      );
      if (!BillMatchingUtils.standardUnits.contains(norm.unit)) {
        norm.unit = 'kg';
      }
      norm.existingItemId = match?.item.id;
      norm.matchConfidence = match?.confidence ?? 0;
      norm.category = (match != null &&
              BillMatchingUtils.inventoryCategories
                  .contains(match.item.category))
          ? match.item.category
          : 'Other';
      return norm;
    }).toList();
  }

  @override
  void dispose() {
    _vendorNameCtrl.dispose();
    _vendorPhoneCtrl.dispose();
    _vendorAddressCtrl.dispose();
    _invoiceNoCtrl.dispose();
    super.dispose();
  }

  double get _grandTotal => _items
      .where((i) => i.addToInventory)
      .fold<double>(0, (s, i) => s + i.amount);

  void _addMissingItem() {
    setState(() {
      _items.add(
        ExtractedBillItem(
          itemName: '',
          quantity: 1,
          unit: 'kg',
          rate: 0,
          amount: 0,
          actualQuantity: 1,
          actualUnit: 'kg',
        ),
      );
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final count = await InventoryService.saveExtractedBillToInventory(
        restaurantId: widget.restaurantId,
        vendorName: _vendorNameCtrl.text.trim(),
        vendorAddress: _vendorAddressCtrl.text.trim(),
        vendorMobile: _vendorPhoneCtrl.text.trim(),
        vendorEmail: widget.extractedData.vendorEmail,
        existingSupplierId: _matchedSupplierId,
        invoiceNumber: _invoiceNoCtrl.text.trim(),
        invoiceDate: _invoiceDate,
        items: _items,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onSaved();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Inventory updated! Added $count item(s) & FIFO lots.'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF059669),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Save failed: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 760),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                border: Border(bottom: BorderSide(color: context.borderColor)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.sparkles, color: Color(0xFF059669)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Review Extracted Bill Details',
                      style: GoogleFonts.poppins(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Supplier card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(LucideIcons.building2,
                                  size: 16, color: Color(0xFF2563EB)),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text(
                                  'Supplier & Vendor Info',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              if (_matchedSupplierId != null)
                                _tag('Existing', const Color(0xFF059669))
                              else if (_vendorNameCtrl.text.trim().isNotEmpty)
                                _tag('New Supplier', const Color(0xFFD97706)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _vendorNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Supplier Name',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                            ),
                            onChanged: (v) {
                              setState(() {
                                _matchedSupplierId =
                                    BillMatchingUtils.findBestSupplierMatch(
                                  v,
                                  widget.existingSuppliers,
                                )?.id;
                              });
                            },
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _invoiceNoCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Invoice #',
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _vendorPhoneCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Phone',
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Line Items (${_items.length})',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _addMissingItem,
                          icon: const Icon(LucideIcons.plus, size: 14),
                          label: const Text('Add Item'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    for (var i = 0; i < _items.length; i++)
                      _buildItemRow(i, _items[i]),
                  ],
                ),
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.surfaceMutedColor,
                border: Border(top: BorderSide(color: context.borderColor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TOTAL',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: context.mutedTextColor,
                          ),
                        ),
                        Text(
                          '${widget.currencySymbol}${_grandTotal.toStringAsFixed(2)}',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(LucideIcons.save, size: 15),
                    label: const Text('Save'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemRow(int idx, ExtractedBillItem item) {
    final isMatched = item.existingItemId != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isMatched
              ? const Color(0xFF6EE7B7)
              : const Color(0xFF93C5FD),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(
                value: item.addToInventory,
                onChanged: (v) =>
                    setState(() => item.addToInventory = v ?? false),
              ),
              Expanded(
                child: TextFormField(
                  initialValue: item.itemName,
                  decoration: const InputDecoration(
                    hintText: 'Item name',
                    isDense: true,
                  ),
                  onChanged: (v) => item.itemName = v,
                ),
              ),
              const SizedBox(width: 6),
              _tag(
                isMatched ? 'Matched' : 'New',
                isMatched ? const Color(0xFF059669) : const Color(0xFF2563EB),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _items.removeAt(idx)),
                icon: const Icon(LucideIcons.trash2,
                    size: 16, color: AppColors.destructive),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: BillMatchingUtils.formatQty(item.quantity),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Qty',
                    isDense: true,
                  ),
                  onChanged: (v) {
                    setState(() {
                      item.quantity = double.tryParse(v) ?? 0;
                      item.actualQuantity = item.quantity;
                      item.amount =
                          ((item.quantity * item.rate) * 100).round() / 100;
                    });
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: item.unit,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Unit',
                    isDense: true,
                  ),
                  items: BillMatchingUtils.standardUnits
                      .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                      .toList(),
                  onChanged: (u) {
                    if (u != null) {
                      setState(() {
                        item.unit = u;
                        item.actualUnit = u;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextFormField(
                  initialValue: BillMatchingUtils.formatQty(item.rate),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Rate',
                    isDense: true,
                  ),
                  onChanged: (v) {
                    setState(() {
                      item.rate = double.tryParse(v) ?? 0;
                      item.amount =
                          ((item.quantity * item.rate) * 100).round() / 100;
                    });
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Amount: ${widget.currencySymbol}${item.amount.toStringAsFixed(2)}',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF059669),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
