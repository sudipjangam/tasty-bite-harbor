import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/bill_matching_utils.dart';
import '../../data/inventory_service.dart';
import '../../models/inventory_item_model.dart';

/// Matches web `src/components/Inventory/PurchaseOrders.tsx` & Image 5.
class PurchaseOrdersTab extends StatefulWidget {
  final List<PurchaseOrderModel> purchaseOrders;
  final List<SupplierModel> suppliers;
  final List<InventoryItem> inventoryItems;
  final String restaurantId;
  final String currencySymbol;
  final bool isLoading;
  final VoidCallback onUploadBillAi;
  final VoidCallback onChanged;

  const PurchaseOrdersTab({
    super.key,
    required this.purchaseOrders,
    required this.suppliers,
    required this.inventoryItems,
    required this.restaurantId,
    this.currencySymbol = '₹',
    this.isLoading = false,
    required this.onUploadBillAi,
    required this.onChanged,
  });

  @override
  State<PurchaseOrdersTab> createState() => _PurchaseOrdersTabState();
}

class _PurchaseOrdersTabState extends State<PurchaseOrdersTab> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static const Map<String, Color> _statusColor = {
    'draft': Color(0xFF64748B),
    'pending': Color(0xFFD97706),
    'approved': Color(0xFF2563EB),
    'ordered': Color(0xFF7C3AED),
    'partially_received': Color(0xFFEA580C),
    'completed': Color(0xFF16A34A),
    'cancelled': Color(0xFFDC2626),
  };

  static const Map<String, List<String>> _statusFlow = {
    'draft': ['pending', 'cancelled'],
    'pending': ['approved', 'cancelled'],
    'approved': ['ordered', 'cancelled'],
    'ordered': ['partially_received', 'completed', 'cancelled'],
    'partially_received': ['completed', 'cancelled'],
    'completed': [],
    'cancelled': [],
  };

  Future<void> _openCreateDialog() async {
    if (widget.suppliers.isEmpty || widget.inventoryItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one supplier and inventory item first.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    String supplierId = widget.suppliers.first.id;
    final notesCtrl = TextEditingController();
    final lines = <({String itemId, double qty, double cost})>[
      (
        itemId: widget.inventoryItems.first.id,
        qty: 1,
        cost: widget.inventoryItems.first.costPerUnit,
      ),
    ];
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final total =
              lines.fold<double>(0, (s, l) => s + (l.qty * l.cost));
          return Dialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500, maxHeight: 640),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Create Purchase Order',
                      style: GoogleFonts.poppins(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: supplierId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Supplier',
                        isDense: true,
                      ),
                      items: widget.suppliers
                          .map((s) => DropdownMenuItem(
                                value: s.id,
                                child: Text(s.name),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setS(() => supplierId = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: lines[i].itemId,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Item',
                                          isDense: true,
                                        ),
                                        items: widget.inventoryItems
                                            .map((it) => DropdownMenuItem(
                                                  value: it.id,
                                                  child: Text(
                                                    it.name,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 12),
                                                  ),
                                                ))
                                            .toList(),
                                        onChanged: (id) {
                                          if (id == null) return;
                                          final picked = widget.inventoryItems
                                              .firstWhere((it) => it.id == id);
                                          setS(() {
                                            lines[i] = (
                                              itemId: picked.id,
                                              qty: lines[i].qty,
                                              cost: picked.costPerUnit,
                                            );
                                          });
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 2,
                                      child: TextFormField(
                                        initialValue: BillMatchingUtils
                                            .formatQty(lines[i].qty),
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                          labelText: 'Qty',
                                          isDense: true,
                                        ),
                                        onChanged: (v) => setS(() {
                                          lines[i] = (
                                            itemId: lines[i].itemId,
                                            qty: double.tryParse(v) ?? 0,
                                            cost: lines[i].cost,
                                          );
                                        }),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 2,
                                      child: TextFormField(
                                        initialValue: BillMatchingUtils
                                            .formatQty(lines[i].cost),
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                          labelText: 'Rate',
                                          isDense: true,
                                        ),
                                        onChanged: (v) => setS(() {
                                          lines[i] = (
                                            itemId: lines[i].itemId,
                                            qty: lines[i].qty,
                                            cost: double.tryParse(v) ?? 0,
                                          );
                                        }),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: lines.length > 1
                                          ? () => setS(() => lines.removeAt(i))
                                          : null,
                                      icon: const Icon(LucideIcons.trash2,
                                          size: 16),
                                    ),
                                  ],
                                ),
                              ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => setS(() => lines.add((
                                      itemId: widget.inventoryItems.first.id,
                                      qty: 1,
                                      cost: widget
                                          .inventoryItems.first.costPerUnit,
                                    ))),
                                icon: const Icon(LucideIcons.plus, size: 14),
                                label: const Text('Add Line Item'),
                              ),
                            ),
                            TextField(
                              controller: notesCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Notes (Optional)',
                                isDense: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Total: ${widget.currencySymbol}${total.toStringAsFixed(2)}',
                      textAlign: TextAlign.right,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: saving
                                ? null
                                : () => Navigator.of(ctx).pop(),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: saving
                                ? null
                                : () async {
                                    setS(() => saving = true);
                                    try {
                                      await InventoryService
                                          .createPurchaseOrder(
                                        restaurantId: widget.restaurantId,
                                        supplierId: supplierId,
                                        notes: notesCtrl.text.trim(),
                                        items: lines
                                            .map((l) => (
                                                  itemId: l.itemId,
                                                  quantity: l.qty,
                                                  unitCost: l.cost,
                                                ))
                                            .toList(),
                                      );
                                      widget.onChanged();
                                      if (ctx.mounted) Navigator.of(ctx).pop();
                                    } catch (e) {
                                      setS(() => saving = false);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text('Failed: $e'),
                                            backgroundColor:
                                                AppColors.destructive,
                                          ),
                                        );
                                      }
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF141B41),
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Create PO'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    notesCtrl.dispose();
  }

  Future<void> _openReceiveDialog(PurchaseOrderModel po) async {
    final ctrls = {
      for (final it in po.items)
        it.id: TextEditingController(
          text: BillMatchingUtils.formatQty(
            it.receivedQuantity > 0 ? it.receivedQuantity : it.quantity,
          ),
        ),
    };
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Receive Items • ${po.orderNumber}',
                  style: GoogleFonts.poppins(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Updates inventory stock & creates FIFO lots via DB trigger.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: context.mutedTextColor,
                  ),
                ),
                const SizedBox(height: 12),
                for (final it in po.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.itemName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                'Ordered: ${BillMatchingUtils.formatQty(it.quantity)} ${it.itemUnit}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: ctrls[it.id],
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Received',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed:
                            saving ? null : () => Navigator.of(ctx).pop(),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                setS(() => saving = true);
                                try {
                                  await InventoryService
                                      .receivePurchaseOrderItems(
                                    po.items
                                        .map((it) => (
                                              poItemId: it.id,
                                              receivedQty: double.tryParse(
                                                    ctrls[it.id]!.text.trim(),
                                                  ) ??
                                                  0,
                                              expiryDate: it.expiryDate,
                                            ))
                                        .toList(),
                                  );
                                  widget.onChanged();
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                } catch (e) {
                                  setS(() => saving = false);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Receive failed: $e'),
                                        backgroundColor: AppColors.destructive,
                                      ),
                                    );
                                  }
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Confirm Receipt'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.purchaseOrders
        .where((po) =>
            q.isEmpty ||
            po.orderNumber.toLowerCase().contains(q) ||
            po.supplierName.toLowerCase().contains(q))
        .toList();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Purchase Orders',
          style: GoogleFonts.poppins(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Manage your purchase orders and supplier relationships',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: context.mutedTextColor,
          ),
        ),
        const SizedBox(height: 14),

        // Create PO button (dark navy)
        Align(
          alignment: Alignment.centerLeft,
          child: ElevatedButton.icon(
            onPressed: _openCreateDialog,
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('Create Purchase Order'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF141B41),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Upload Bill (AI) button
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: widget.onUploadBillAi,
            icon: const Icon(LucideIcons.upload, size: 16),
            label: const Text('Upload Bill (AI)'),
            style: OutlinedButton.styleFrom(
              backgroundColor: context.cardColor,
              side: BorderSide(color: border),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Search
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(LucideIcons.search, size: 16),
            hintText: 'Search by order number or supplier...',
            isDense: true,
            filled: true,
            fillColor: context.cardColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
          ),
        ),
        const SizedBox(height: 14),

        if (widget.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: border),
            ),
            child: Column(
              children: [
                Icon(
                  LucideIcons.package,
                  size: 40,
                  color: context.mutedTextColor,
                ),
                const SizedBox(height: 12),
                Text(
                  'No purchase orders yet',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create your first purchase order to get started',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          )
        else
          ...filtered.map((po) {
            final color = _statusColor[po.status] ?? const Color(0xFF64748B);
            final nextStatuses = _statusFlow[po.status] ?? const [];
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          po.orderNumber,
                          style: GoogleFonts.poppins(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          po.status.replaceAll('_', ' ').toUpperCase(),
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${po.supplierName} • ${po.orderDate} • ${po.items.length} items',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: context.mutedTextColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${widget.currencySymbol}${po.totalAmount.toStringAsFixed(2)}',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF059669),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (po.status == 'ordered' ||
                          po.status == 'partially_received')
                        ElevatedButton.icon(
                          onPressed: () => _openReceiveDialog(po),
                          icon: const Icon(LucideIcons.truck, size: 14),
                          label: const Text('Receive'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 34),
                          ),
                        ),
                      for (final ns in nextStatuses)
                        OutlinedButton(
                          onPressed: () async {
                            await InventoryService.updatePurchaseOrderStatus(
                              po.id,
                              ns,
                            );
                            widget.onChanged();
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 34),
                          ),
                          child: Text(ns.replaceAll('_', ' ').toUpperCase()),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          await InventoryService.deletePurchaseOrder(po.id);
                          widget.onChanged();
                        },
                        icon: const Icon(
                          LucideIcons.trash2,
                          size: 16,
                          color: AppColors.destructive,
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
