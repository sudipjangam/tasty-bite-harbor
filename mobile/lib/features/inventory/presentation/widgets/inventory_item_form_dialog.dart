import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/barcode_lookup_service.dart';
import '../../data/bill_matching_utils.dart';
import '../../models/inventory_item_model.dart';
import '../barcode_scanner_dialog.dart';

enum InventoryFormMode { add, edit, addStock }

/// Matches Images 3 & 4 (`Add Stock to <item>`, `Edit Item`, `Add Item`).
class InventoryItemFormDialog extends StatefulWidget {
  final InventoryFormMode mode;
  final InventoryItem? existingItem;
  final List<InventoryItem> allItems;
  final String? initialBarcode;
  final String? initialName;
  final String? initialCategory;
  final String? initialUnit;
  final String? detectedPackSize;
  final Future<void> Function({
    required String name,
    required String category,
    required double quantity,
    required String unit,
    double? reorderLevel,
    required double costPerUnit,
    String? expiryDate,
    String? barcode,
    bool isHomemade,
    List<HomemadeMaterialInput> rawMaterials,
  }) onSubmit;

  const InventoryItemFormDialog({
    super.key,
    required this.mode,
    this.existingItem,
    this.allItems = const [],
    this.initialBarcode,
    this.initialName,
    this.initialCategory,
    this.initialUnit,
    this.detectedPackSize,
    required this.onSubmit,
  });

  static Future<bool?> show(
    BuildContext context, {
    required InventoryFormMode mode,
    InventoryItem? existingItem,
    List<InventoryItem> allItems = const [],
    String? initialBarcode,
    String? initialName,
    String? initialCategory,
    String? initialUnit,
    String? detectedPackSize,
    required Future<void> Function({
      required String name,
      required String category,
      required double quantity,
      required String unit,
      double? reorderLevel,
      required double costPerUnit,
      String? expiryDate,
      String? barcode,
      bool isHomemade,
      List<HomemadeMaterialInput> rawMaterials,
    }) onSubmit,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => InventoryItemFormDialog(
        mode: mode,
        existingItem: existingItem,
        allItems: allItems,
        initialBarcode: initialBarcode,
        initialName: initialName,
        initialCategory: initialCategory,
        initialUnit: initialUnit,
        detectedPackSize: detectedPackSize,
        onSubmit: onSubmit,
      ),
    );
  }

  @override
  State<InventoryItemFormDialog> createState() =>
      _InventoryItemFormDialogState();
}

class _InventoryItemFormDialogState extends State<InventoryItemFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _reorderCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _barcodeCtrl;
  late String _category;
  late String _unit;
  DateTime? _expiryDate;
  bool _isHomemade = false;
  final List<HomemadeMaterialInput> _rawMaterials = [];
  bool _submitting = false;
  bool _lookingUpBarcode = false;
  int _lookupSeq = 0;
  String? _detectedPackSize;

  @override
  void initState() {
    super.initState();
    final it = widget.existingItem;
    _nameCtrl = TextEditingController(
      text: it?.name ?? widget.initialName ?? '',
    );
    _qtyCtrl = TextEditingController(
      text: widget.mode == InventoryFormMode.addStock
          ? ''
          : (it != null ? BillMatchingUtils.formatQty(it.quantity) : ''),
    );
    _reorderCtrl = TextEditingController(
      text: (it?.reorderLevel != null && it!.reorderLevel! > 0)
          ? BillMatchingUtils.formatQty(it.reorderLevel!)
          : '',
    );
    _costCtrl = TextEditingController(
      text: (it != null && it.costPerUnit > 0)
          ? BillMatchingUtils.formatQty(it.costPerUnit)
          : '',
    );
    _barcodeCtrl = TextEditingController(
      text: widget.initialBarcode ?? it?.barcode ?? '',
    );
    _detectedPackSize = widget.detectedPackSize;

    final rawCat = widget.initialCategory ?? it?.category ?? 'Other';
    _category = BillMatchingUtils.inventoryCategories.contains(rawCat)
        ? rawCat
        : 'Other';
    final rawUnit = BillMatchingUtils.normalizeUnitString(
      widget.initialUnit ?? it?.unit ?? 'kg',
    );
    _unit = BillMatchingUtils.standardUnits.contains(rawUnit)
        ? rawUnit
        : 'kg';
  }

  @override
  void dispose() {
    _lookupSeq++;
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    _reorderCtrl.dispose();
    _costCtrl.dispose();
    _barcodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookupBarcodeDetails({String? overrideCode}) async {
    final code = (overrideCode ?? _barcodeCtrl.text).trim();
    if (code.isEmpty) return;
    final seq = ++_lookupSeq;
    setState(() => _lookingUpBarcode = true);
    final info = await BarcodeLookupService.lookupBarcode(code);
    if (!mounted) return;
    if (seq == _lookupSeq) {
      setState(() => _lookingUpBarcode = false);
    }
    // Discard stale lookup responses if the barcode changed or a newer request started.
    if (seq != _lookupSeq || _barcodeCtrl.text.trim() != code) return;
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No public product info found. Enter details manually.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() {
      if (_nameCtrl.text.trim().isEmpty || widget.mode == InventoryFormMode.add) {
        _nameCtrl.text = info.name;
      }
      if (BillMatchingUtils.inventoryCategories.contains(info.category)) {
        _category = info.category;
      }
      if (BillMatchingUtils.standardUnits.contains(info.suggestedUnit)) {
        _unit = info.suggestedUnit;
      }
      _detectedPackSize = info.packSize;
    });
  }

  Future<void> _scanBarcodeIntoField() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const BarcodeScannerDialog(),
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      final clean = code.trim();
      setState(() => _barcodeCtrl.text = clean);
      if (widget.mode == InventoryFormMode.add && _nameCtrl.text.trim().isEmpty) {
        await _lookupBarcodeDetails(overrideCode: clean);
      }
    }
  }

  String get _title {
    switch (widget.mode) {
      case InventoryFormMode.edit:
        return 'Edit Item';
      case InventoryFormMode.addStock:
        return 'Add Stock to ${widget.existingItem?.name ?? "item"}';
      case InventoryFormMode.add:
        return _isHomemade ? 'Produce Homemade Item' : 'Add Inventory Item';
    }
  }

  String get _subtitle {
    switch (widget.mode) {
      case InventoryFormMode.edit:
        return 'Update the details below';
      case InventoryFormMode.addStock:
        return 'Add a new lot/batch for this item';
      case InventoryFormMode.add:
        return _isHomemade
            ? 'Deducts raw ingredients & logs production batch'
            : 'Add stock item and initial batch';
    }
  }

  String get _ctaLabel {
    switch (widget.mode) {
      case InventoryFormMode.edit:
        return 'Update Item';
      case InventoryFormMode.addStock:
        return 'Add Stock';
      case InventoryFormMode.add:
        return _isHomemade ? 'Produce & Add' : 'Add to Inventory';
    }
  }

  IconData get _headerIcon {
    switch (widget.mode) {
      case InventoryFormMode.edit:
        return LucideIcons.edit;
      case InventoryFormMode.addStock:
        return LucideIcons.plus;
      case InventoryFormMode.add:
        return _isHomemade ? LucideIcons.home : LucideIcons.packagePlus;
    }
  }

  Future<void> _pickExpiry() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiryDate ?? DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 1095)),
    );
    if (picked != null && mounted) {
      setState(() => _expiryDate = picked);
    }
  }

  void _addRawMaterial() {
    final available = widget.allItems.where((i) => !i.isProduced).toList();
    if (available.isEmpty) return;
    final first = available.first;
    setState(() {
      _rawMaterials.add(
        HomemadeMaterialInput(
          inventoryItemId: first.id,
          name: first.name,
          unit: first.unit,
          costPerUnit: first.costPerUnit,
          quantity: 1,
        ),
      );
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0;
    if (widget.mode == InventoryFormMode.addStock && qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter quantity greater than 0'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_isHomemade && widget.mode == InventoryFormMode.add && _rawMaterials.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one raw material for homemade production'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final cleanBarcode = _barcodeCtrl.text.trim();
      await widget.onSubmit(
        name: _nameCtrl.text.trim(),
        category: _category,
        quantity: qty,
        unit: _unit,
        reorderLevel: _reorderCtrl.text.trim().isEmpty
            ? null
            : double.tryParse(_reorderCtrl.text.trim()),
        costPerUnit: double.tryParse(_costCtrl.text.trim()) ?? 0,
        expiryDate: _expiryDate != null
            ? DateFormat('yyyy-MM-dd').format(_expiryDate!)
            : null,
        barcode: cleanBarcode.isEmpty ? null : cleanBarcode,
        isHomemade: _isHomemade && widget.mode == InventoryFormMode.add,
        rawMaterials: _rawMaterials,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final isReadOnlyName = widget.mode == InventoryFormMode.addStock;
    final gradientColors = _isHomemade && widget.mode == InventoryFormMode.add
        ? const [Color(0xFFF59E0B), Color(0xFFEA580C)]
        : const [Color(0xFF10B981), Color(0xFF0D9488)];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      backgroundColor: isDark ? AppColors.cardDark : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Emerald gradient header
              Container(
                padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: gradientColors,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_headerIcon, color: Colors.white, size: 19),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _subtitle,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: const Icon(LucideIcons.x,
                          size: 18, color: Colors.white),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(18),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Item Name *
                      _FieldLabel(
                        icon: LucideIcons.tag,
                        iconColor: const Color(0xFF10B981),
                        label: 'Item Name',
                        requiredField: true,
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _nameCtrl,
                        readOnly: isReadOnlyName,
                        decoration: _deco(isDark, border, 'e.g. baking soda'),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: 14),

                      // Category
                      _FieldLabel(
                        icon: LucideIcons.layers,
                        iconColor: const Color(0xFF3B82F6),
                        label: 'Category',
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: _category,
                        isExpanded: true,
                        decoration: _deco(isDark, border, 'Select category'),
                        items: BillMatchingUtils.inventoryCategories
                            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: isReadOnlyName || _submitting
                            ? null
                            : (v) {
                                if (v != null) setState(() => _category = v);
                              },
                      ),
                      const SizedBox(height: 14),
                      Divider(height: 1, color: border),
                      const SizedBox(height: 14),

                      // Quantity * | Unit *
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _FieldLabel(
                                  icon: LucideIcons.box,
                                  iconColor: const Color(0xFF6366F1),
                                  label: 'Quantity',
                                  requiredField: true,
                                ),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: _qtyCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: _deco(isDark, border, '0'),
                                  validator: (v) {
                                    final n = double.tryParse((v ?? '').trim());
                                    if (n == null || n < 0) return 'Invalid';
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(
                                  label: 'Unit',
                                  requiredField: true,
                                ),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  initialValue: _unit,
                                  decoration: _deco(isDark, border, 'kg'),
                                  items: BillMatchingUtils.standardUnits
                                      .map((u) => DropdownMenuItem(
                                          value: u, child: Text(u)))
                                      .toList(),
                                  onChanged: _submitting
                                      ? null
                                      : (v) {
                                          if (v != null) {
                                            setState(() => _unit = v);
                                          }
                                        },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Reorder Level | Cost/Unit (₹)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: 'Reorder Level'),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: _reorderCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: _deco(
                                    isDark,
                                    border,
                                    'Low stock alert',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: 'Cost/Unit (₹)'),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: _costCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: _deco(isDark, border, '0'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      if (widget.mode != InventoryFormMode.addStock) ...[
                        const SizedBox(height: 14),
                        const _FieldLabel(
                          icon: LucideIcons.scanLine,
                          iconColor: Color(0xFF4F46E5),
                          label: 'Barcode (Optional)',
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _barcodeCtrl,
                          enabled: !_submitting,
                          decoration: _deco(
                            isDark,
                            border,
                            'e.g. 8904482800948',
                          ).copyWith(
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_lookingUpBarcode)
                                  const Padding(
                                    padding: EdgeInsets.all(10),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                else
                                  IconButton(
                                    icon: const Icon(LucideIcons.sparkles,
                                        size: 16),
                                    tooltip: 'Auto-fill Product Info',
                                    onPressed: _submitting
                                        ? null
                                        : _lookupBarcodeDetails,
                                  ),
                                IconButton(
                                  icon: const Icon(LucideIcons.scanLine,
                                      size: 18),
                                  tooltip: 'Scan Barcode',
                                  onPressed: _submitting
                                      ? null
                                      : _scanBarcodeIntoField,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_detectedPackSize != null &&
                            _detectedPackSize!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF6EE7B7),
                              ),
                            ),
                            child: Text(
                              'Auto-filled from OpenFoodFacts · Pack size: $_detectedPackSize. Enter stock qty (packs) & cost/unit.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF047857),
                              ),
                            ),
                          ),
                        ],
                      ],
                      if (widget.mode != InventoryFormMode.edit) ...[
                        const SizedBox(height: 12),
                        InkWell(
                          onTap: _submitting ? null : _pickExpiry,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.surfaceMutedDark
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: border),
                            ),
                            child: Row(
                              children: [
                                Icon(LucideIcons.calendar,
                                    size: 15, color: context.mutedTextColor),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _expiryDate != null
                                        ? 'Expiry: ${DateFormat("dd MMM yyyy").format(_expiryDate!)}'
                                        : 'Batch Expiry Date (Optional)',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: _expiryDate != null
                                          ? context.textColor
                                          : context.mutedTextColor,
                                    ),
                                  ),
                                ),
                                if (_expiryDate != null)
                                  GestureDetector(
                                    onTap: () =>
                                        setState(() => _expiryDate = null),
                                    child: const Icon(LucideIcons.x, size: 15),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // Homemade toggle for Add mode
                      if (widget.mode == InventoryFormMode.add) ...[
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _isHomemade,
                          onChanged: _submitting
                              ? null
                              : (v) => setState(() => _isHomemade = v),
                          title: Text(
                            'Homemade / Produced Batch',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'Deduct raw materials automatically',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ),
                        if (_isHomemade) ...[
                          ..._rawMaterials.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final mat = entry.value;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: DropdownButtonFormField<String>(
                                      initialValue: mat.inventoryItemId,
                                      isExpanded: true,
                                      decoration:
                                          _deco(isDark, border, 'Ingredient'),
                                      items: widget.allItems
                                          .where((i) => !i.isProduced)
                                          .map((i) => DropdownMenuItem(
                                                value: i.id,
                                                child: Text(
                                                  '${i.name} (${i.unit})',
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontSize: 12),
                                                ),
                                              ))
                                          .toList(),
                                      onChanged: (id) {
                                        if (id == null) return;
                                        final picked = widget.allItems
                                            .firstWhere((i) => i.id == id);
                                        setState(() {
                                          _rawMaterials[idx] =
                                              HomemadeMaterialInput(
                                            inventoryItemId: picked.id,
                                            name: picked.name,
                                            unit: picked.unit,
                                            costPerUnit: picked.costPerUnit,
                                            quantity: mat.quantity,
                                          );
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    flex: 2,
                                    child: TextFormField(
                                      initialValue: BillMatchingUtils.formatQty(
                                          mat.quantity),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: _deco(isDark, border, 'Qty'),
                                      onChanged: (v) {
                                        _rawMaterials[idx].quantity =
                                            double.tryParse(v) ?? 0;
                                      },
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => setState(
                                        () => _rawMaterials.removeAt(idx)),
                                    icon: const Icon(LucideIcons.trash2,
                                        size: 16, color: AppColors.destructive),
                                  ),
                                ],
                              ),
                            );
                          }),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _addRawMaterial,
                              icon: const Icon(LucideIcons.plus, size: 15),
                              label: const Text('Add Raw Material'),
                            ),
                          ),
                        ],
                      ],

                      const SizedBox(height: 18),
                      // Full-width gradient CTA
                      SizedBox(
                        height: 46,
                        child: InkWell(
                          onTap: _submitting ? null : _submit,
                          borderRadius: BorderRadius.circular(14),
                          child: Ink(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: gradientColors),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: gradientColors.first
                                      .withValues(alpha: 0.3),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Center(
                              child: _submitting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(_headerIcon,
                                            size: 16, color: Colors.white),
                                        const SizedBox(width: 8),
                                        Text(
                                          _ctaLabel,
                                          style: GoogleFonts.inter(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _deco(bool isDark, Color border, String hint) {
    return InputDecoration(
      hintText: hint,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      filled: true,
      fillColor: isDark ? AppColors.surfaceMutedDark : const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String label;
  final bool requiredField;

  const _FieldLabel({
    this.icon,
    this.iconColor,
    required this.label,
    this.requiredField = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: iconColor),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
        ),
        if (requiredField)
          const Text(
            ' *',
            style: TextStyle(color: Color(0xFFEF4444), fontSize: 12),
          ),
      ],
    );
  }
}
