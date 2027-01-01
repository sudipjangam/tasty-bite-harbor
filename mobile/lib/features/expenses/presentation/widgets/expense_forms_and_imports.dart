import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../financial/data/financial_models.dart';
import '../../data/expense_models.dart';
import '../../data/expense_service.dart';

/// Full Add / Edit / Duplicate / Recurring "Log Now" Expense bottom sheet.
class AddEditExpenseSheet extends StatefulWidget {
  final String restaurantId;
  final ExpenseService service;
  final List<ExpenseCategoryInfo> customCategories;
  final List<String> vendorSuggestions;
  final Map<String, dynamic>? initialExpense;
  final bool isEdit;
  final ValueChanged<ExpenseCategoryInfo> onCategoryCreated;
  final void Function(Map<String, dynamic> row, bool queued, bool isEdit) onSaved;

  const AddEditExpenseSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.customCategories,
    required this.vendorSuggestions,
    this.initialExpense,
    this.isEdit = false,
    required this.onCategoryCreated,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    required String restaurantId,
    required ExpenseService service,
    required List<ExpenseCategoryInfo> customCategories,
    required List<String> vendorSuggestions,
    Map<String, dynamic>? initialExpense,
    bool isEdit = false,
    required ValueChanged<ExpenseCategoryInfo> onCategoryCreated,
    required void Function(Map<String, dynamic> row, bool queued, bool isEdit)
        onSaved,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddEditExpenseSheet(
        restaurantId: restaurantId,
        service: service,
        customCategories: customCategories,
        vendorSuggestions: vendorSuggestions,
        initialExpense: initialExpense,
        isEdit: isEdit,
        onCategoryCreated: onCategoryCreated,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<AddEditExpenseSheet> createState() => _AddEditExpenseSheetState();
}

class _AddEditExpenseSheetState extends State<AddEditExpenseSheet> {
  final _picker = ImagePicker();
  final _amountCtrl = TextEditingController();
  final _subcatCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _newCatNameCtrl = TextEditingController();
  final _newCatDescCtrl = TextEditingController();

  late List<ExpenseCategoryInfo> _customCats;
  String _category = 'groceries';
  String _paymentMethod = 'cash';
  String _status = 'paid';
  DateTime _date = DateTime.now();
  bool _isRecurring = false;
  String _frequency = 'monthly';
  bool _showNewCat = false;
  bool _savingCat = false;
  bool _saving = false;
  String? _receiptUrl;
  XFile? _pickedReceipt;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _customCats = List.of(widget.customCategories);
    final init = widget.initialExpense;
    if (init != null) {
      _category = normalizeExpenseCategory(init['category']);
      _paymentMethod = normalizePaymentMethod(init['payment_method']);
      final st = (init['status'] ?? 'paid').toString().toLowerCase();
      _status = (st == 'pending' || st == 'overdue') ? st : 'paid';
      final amt = asExpenseDouble(init['amount']);
      if (amt > 0) {
        _amountCtrl.text =
            amt == amt.roundToDouble() ? amt.toInt().toString() : amt.toStringAsFixed(2);
      }
      _subcatCtrl.text = (init['subcategory'] ?? '').toString();
      _vendorCtrl.text = (init['vendor_name'] ?? '').toString();
      _descCtrl.text = (init['description'] ?? '').toString();
      _isRecurring = init['is_recurring'] == true;
      final freq = (init['recurring_frequency'] ?? 'monthly').toString().toLowerCase();
      _frequency = kRecurringFrequencies.any((f) => f.$1 == freq) ? freq : 'monthly';
      if (widget.isEdit) {
        _date = parseExpenseDate(init['expense_date']) ?? DateTime.now();
        final url = (init['receipt_url'] ?? '').toString().trim();
        _receiptUrl = url.isEmpty ? null : url;
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _subcatCtrl.dispose();
    _vendorCtrl.dispose();
    _descCtrl.dispose();
    _newCatNameCtrl.dispose();
    _newCatDescCtrl.dispose();
    super.dispose();
  }

  List<ExpenseCategoryInfo> get _allCategories {
    final map = <String, ExpenseCategoryInfo>{};
    for (final c in kSystemExpenseCategories) {
      map[c.slug] = c;
    }
    for (final c in _customCats) {
      map[c.slug] = c;
    }
    if (!map.containsKey(_category)) {
      map[_category] = resolveExpenseCategory(_category, customCategories: _customCats);
    }
    return map.values.toList();
  }

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1400,
        imageQuality: 78,
      );
      if (file != null && mounted) {
        setState(() => _pickedReceipt = file);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = 'Could not pick receipt photo: $e');
      }
    }
  }

  Future<void> _createCategory() async {
    final name = _newCatNameCtrl.text.trim();
    if (name.isEmpty || _savingCat) return;
    setState(() {
      _savingCat = true;
      _errorText = null;
    });
    try {
      final created = await widget.service.createCustomCategory(
        restaurantId: widget.restaurantId,
        name: name,
        description: _newCatDescCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _customCats.add(created);
        _category = created.slug;
        _showNewCat = false;
        _newCatNameCtrl.clear();
        _newCatDescCtrl.clear();
      });
      widget.onCategoryCreated(created);
    } catch (e) {
      if (mounted) setState(() => _errorText = 'Category save failed: $e');
    } finally {
      if (mounted) setState(() => _savingCat = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final rawAmount = double.tryParse(_amountCtrl.text.trim());
    final roundedAmount = rawAmount != null && rawAmount.isFinite
        ? (rawAmount * 100).roundToDouble() / 100.0
        : 0.0;
    if (roundedAmount <= 0) {
      setState(() => _errorText = 'Enter a valid amount greater than ₹0.');
      return;
    }
    if (widget.restaurantId.isEmpty) {
      setState(() => _errorText = 'No active restaurant selected.');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      String? receiptUrl = _receiptUrl;
      if (_pickedReceipt != null) {
        try {
          receiptUrl = await widget.service.uploadReceiptPhoto(
            restaurantId: widget.restaurantId,
            file: _pickedReceipt!,
          );
        } catch (e) {
          if (mounted) {
            setState(() {
              _saving = false;
              _errorText = 'Receipt upload failed (save again without photo or retry): $e';
            });
          }
          return;
        }
      }
      final existingId = widget.isEdit && widget.initialExpense != null
          ? widget.initialExpense!['id']?.toString()
          : null;
      final res = await widget.service.saveExpense(
        restaurantId: widget.restaurantId,
        existingId: existingId,
        data: {
          'category': _category,
          'subcategory': _subcatCtrl.text,
          'amount': roundedAmount,
          'description': _descCtrl.text,
          'expense_date': DateFormat('yyyy-MM-dd').format(_date),
          'payment_method': _paymentMethod,
          'vendor_name': _vendorCtrl.text,
          'is_recurring': _isRecurring,
          'recurring_frequency': _frequency,
          'status': _status,
          'receipt_url': receiptUrl,
        },
      );
      if (!mounted) return;
      widget.onSaved(res.row, res.queued, widget.isEdit);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _errorText = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isEdit
        ? 'Edit Expense'
        : (widget.initialExpense != null ? 'Log / Duplicate Expense' : 'Add Expense');
    final filteredVendors = widget.vendorSuggestions
        .where((v) {
          final q = _vendorCtrl.text.trim().toLowerCase();
          return q.isEmpty || v.toLowerCase().contains(q);
        })
        .take(5)
        .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Navy Top Handle Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 14),
              decoration: const BoxDecoration(
                gradient: SwadeshiFinColors.heroGradient,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: SwadeshiFinColors.orange,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(LucideIcons.receipt, size: 17, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Synced across Web, POS & Financials',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, color: Colors.white, size: 20),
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
                    if (_errorText != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.destructive.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.destructive.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          _errorText!,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.destructive,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // Category + Inline + New Category
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Category *',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => setState(() => _showNewCat = !_showNewCat),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            _showNewCat ? LucideIcons.x : LucideIcons.plus,
                            size: 13,
                            color: SwadeshiFinColors.orangeDeep,
                          ),
                          label: Text(
                            _showNewCat ? 'Cancel' : 'New Category',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: SwadeshiFinColors.orangeDeep,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_showNewCat)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: SwadeshiFinColors.navy.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: SwadeshiFinColors.navy.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _newCatNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Category name (e.g., LPG Gas)',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _newCatDescCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Description (optional)',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ElevatedButton(
                              onPressed: _savingCat ? null : _createCategory,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: SwadeshiFinColors.navy,
                                foregroundColor: Colors.white,
                              ),
                              child: Text(_savingCat ? 'Saving...' : 'Create Category'),
                            ),
                          ],
                        ),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: _category,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: _allCategories
                            .map(
                              (c) => DropdownMenuItem(
                                value: c.slug,
                                child: Row(
                                  children: [
                                    Icon(c.icon, size: 15, color: c.color),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        c.isCustom ? '${c.label} ★' : c.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _category = v ?? 'other'),
                      ),
                    const SizedBox(height: 12),

                    // Amount + Date side by side
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Amount (₹) *',
                              prefixText: '₹ ',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: _pickDate,
                            borderRadius: BorderRadius.circular(10),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Expense Date *',
                                isDense: true,
                              ),
                              child: Row(
                                children: [
                                  Icon(LucideIcons.calendar, size: 14, color: context.mutedTextColor),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      DateFormat('dd MMM yyyy').format(_date),
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: context.textColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Payment method chips
                    Text(
                      'Payment Method',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: kExpensePaymentMethods.map((m) {
                        final selected = _paymentMethod == m.$1;
                        return ChoiceChip(
                          avatar: Icon(
                            m.$3,
                            size: 14,
                            color: selected ? Colors.white : m.$4,
                          ),
                          label: Text(m.$2),
                          selected: selected,
                          selectedColor: SwadeshiFinColors.navy,
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: selected ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => setState(() => _paymentMethod = m.$1),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),

                    // Status chips
                    Text(
                      'Status',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: kExpenseStatuses.map((s) {
                        final selected = _status == s.$1;
                        return ChoiceChip(
                          label: Text(s.$2),
                          selected: selected,
                          selectedColor: s.$3,
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: selected ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => setState(() => _status = s.$1),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),

                    // Subcategory + Vendor
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _subcatCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Subcategory',
                              hintText: 'e.g. Vegetables',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _vendorCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Vendor / Supplier',
                              hintText: 'Payee name',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (filteredVendors.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: filteredVendors
                            .map(
                              (v) => ActionChip(
                                label: Text(v, style: GoogleFonts.inter(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(() => _vendorCtrl.text = v),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: 12),

                    TextField(
                      controller: _descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Notes / Description',
                        hintText: 'Bill number, items, or notes',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Receipt Photo Attachment (Android Photo Picker — no READ_MEDIA_IMAGES)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.camera,
                            size: 18,
                            color: SwadeshiFinColors.navy,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _pickedReceipt != null
                                  ? 'Receipt ready: ${_pickedReceipt!.name}'
                                  : (_receiptUrl != null
                                      ? 'Receipt attached'
                                      : 'Attach receipt photo (optional)'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          if (_pickedReceipt != null || _receiptUrl != null)
                            IconButton(
                              tooltip: 'Remove receipt',
                              onPressed: () => setState(() {
                                _pickedReceipt = null;
                                _receiptUrl = null;
                              }),
                              icon: const Icon(LucideIcons.x, size: 16),
                            )
                          else ...[
                            IconButton(
                              tooltip: 'Take photo',
                              onPressed: () => _pickReceipt(ImageSource.camera),
                              icon: const Icon(LucideIcons.camera, size: 18),
                            ),
                            IconButton(
                              tooltip: 'Choose from gallery',
                              onPressed: () => _pickReceipt(ImageSource.gallery),
                              icon: const Icon(LucideIcons.image, size: 18),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Recurring toggle + frequency
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _isRecurring
                            ? SwadeshiFinColors.orange.withValues(alpha: 0.1)
                            : context.surfaceMutedColor.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _isRecurring
                              ? SwadeshiFinColors.orange.withValues(alpha: 0.4)
                              : context.borderColor,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                LucideIcons.repeat,
                                size: 16,
                                color: SwadeshiFinColors.orangeDeep,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Recurring expense reminder',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.textColor,
                                  ),
                                ),
                              ),
                              Switch(
                                value: _isRecurring,
                                activeThumbColor: SwadeshiFinColors.orangeDeep,
                                onChanged: (v) => setState(() => _isRecurring = v),
                              ),
                            ],
                          ),
                          if (_isRecurring) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: kRecurringFrequencies.map((f) {
                                final sel = _frequency == f.$1;
                                return ChoiceChip(
                                  label: Text(f.$2),
                                  selected: sel,
                                  selectedColor: SwadeshiFinColors.orangeDeep,
                                  labelStyle: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: sel ? Colors.white : context.textColor,
                                  ),
                                  onSelected: (_) => setState(() => _frequency = f.$1),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    ElevatedButton.icon(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(LucideIcons.check, size: 17),
                      label: Text(
                        _saving
                            ? 'Saving...'
                            : (widget.isEdit ? 'Update Expense' : 'Save Expense'),
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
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
    );
  }
}

/// FIFO Inventory Usage & Wastage Import sheet (1:1 Web InventoryExpenseDialog).
class ImportInventoryExpensesSheet extends StatefulWidget {
  final String restaurantId;
  final ExpenseService service;
  final List<Map<String, dynamic>> inventoryTxns;
  final List<Map<String, dynamic>> existingExpenses;
  final ValueChanged<List<Map<String, dynamic>>> onImported;

  const ImportInventoryExpensesSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.inventoryTxns,
    required this.existingExpenses,
    required this.onImported,
  });

  @override
  State<ImportInventoryExpensesSheet> createState() =>
      _ImportInventoryExpensesSheetState();
}

class _ImportInventoryExpensesSheetState
    extends State<ImportInventoryExpensesSheet> {
  int _monthOffset = 0;
  bool _importing = false;
  String? _error;
  final Set<String> _savedUsageMonths = {};
  final Set<String> _savedWasteMonths = {};

  bool _hasExistingImport(InventoryImportSummary summary) {
    if (_savedUsageMonths.contains(summary.monthLabel)) return true;
    final target = DateTime(DateTime.now().year, DateTime.now().month - _monthOffset, 1);
    final next = DateTime(target.year, target.month + 1, 1);
    return widget.existingExpenses.any((e) {
      final sub = (e['subcategory'] ?? '').toString();
      if (sub != 'Inventory Consumption (FIFO)') return false;
      final dt = parseExpenseDate(e['expense_date']);
      return dt != null && !dt.isBefore(target) && dt.isBefore(next);
    });
  }

  Future<void> _import(InventoryImportSummary summary) async {
    if (_importing || summary.grandTotal <= 0) return;
    final skipUsage = _savedUsageMonths.contains(summary.monthLabel);
    final skipWaste = _savedWasteMonths.contains(summary.monthLabel);
    if ((skipUsage || summary.totalUsage <= 0) &&
        (skipWaste || summary.totalWaste <= 0)) {
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() {
      _importing = true;
      _error = null;
    });
    final newlySaved = <Map<String, dynamic>>[];
    try {
      await widget.service.importInventoryExpenses(
        restaurantId: widget.restaurantId,
        summary: summary,
        skipUsage: skipUsage,
        skipWaste: skipWaste,
        onItemSaved: (row) {
          newlySaved.add(row);
          if (row['subcategory'] == 'Inventory Consumption (FIFO)') {
            _savedUsageMonths.add(summary.monthLabel);
          } else if (row['subcategory'] == 'Inventory Wastage') {
            _savedWasteMonths.add(summary.monthLabel);
          }
          // Immediately surface partial progress to parent so retries won't duplicate saved rows.
          widget.onImported([row]);
        },
      );
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        final partialNote = newlySaved.isNotEmpty
            ? ' (${newlySaved.length} entry saved — retry will only import remaining.)'
            : '';
        setState(() => _error = 'Import failed: $e$partialNote');
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = computeInventoryImportSummary(
      widget.inventoryTxns,
      monthOffset: _monthOffset,
    );
    final duplicate = _hasExistingImport(summary);

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF065F46), Color(0xFF059669)],
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.shoppingCart, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Import FIFO Inventory Cost',
                    style: GoogleFonts.poppins(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x, color: Colors.white, size: 20),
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
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(4, (i) {
                        final m = DateTime(DateTime.now().year, DateTime.now().month - i, 1);
                        final sel = _monthOffset == i;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(DateFormat('MMM yyyy').format(m)),
                            selected: sel,
                            selectedColor: SwadeshiFinColors.emerald,
                            labelStyle: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: sel ? Colors.white : context.textColor,
                            ),
                            onSelected: (_) => setState(() => _monthOffset = i),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (duplicate)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: SwadeshiFinColors.amber.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(LucideIcons.alertTriangle, size: 16, color: SwadeshiFinColors.amber),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Inventory FIFO expense was already imported for ${summary.monthLabel}. Importing again may double-count.',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        _error!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppColors.destructive,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: _miniSummaryCard(
                          context,
                          'FIFO Usage',
                          fmtInr(summary.totalUsage, exact: true),
                          '${summary.usageItems.length} items',
                          SwadeshiFinColors.emerald,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _miniSummaryCard(
                          context,
                          'Wastage',
                          fmtInr(summary.totalWaste, exact: true),
                          '${summary.wasteItems.length} items',
                          SwadeshiFinColors.rose,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (summary.grandTotal <= 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'No FIFO usage or wastage transactions recorded for ${summary.monthLabel}.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(fontSize: 12.5, color: context.mutedTextColor),
                      ),
                    )
                  else ...[
                    for (final item in [...summary.usageItems.take(8)])
                      _importRow(context, 'USAGE', item, SwadeshiFinColors.emerald),
                    for (final item in [...summary.wasteItems.take(6)])
                      _importRow(context, 'WASTE', item, SwadeshiFinColors.rose),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _importing ? null : () => _import(summary),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.emerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(LucideIcons.download, size: 17),
                      label: Text(
                        _importing
                            ? 'Importing...'
                            : 'Import ${fmtInr(summary.grandTotal, exact: true)}',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniSummaryCard(
    BuildContext context,
    String title,
    String val,
    String sub,
    Color accent,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: accent)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: context.textColor),
            ),
          ),
          Text(sub, style: GoogleFonts.inter(fontSize: 10.5, color: context.mutedTextColor)),
        ],
      ),
    );
  }

  Widget _importRow(
    BuildContext context,
    String badge,
    WastageItemRow item,
    Color color,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              badge,
              style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.w800, color: color),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${item.name} (${item.qty.toStringAsFixed(2)} ${item.unit})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 12, color: context.textColor),
            ),
          ),
          Text(
            fmtInr(item.cost, exact: true),
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

/// Staff Salaries Import sheet with leave clipping & per-staff overrides (1:1 Web).
class ImportStaffSalariesSheet extends StatefulWidget {
  final String restaurantId;
  final ExpenseService service;
  final List<Map<String, dynamic>> existingExpenses;
  final ValueChanged<Map<String, dynamic>> onImported;

  const ImportStaffSalariesSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.existingExpenses,
    required this.onImported,
  });

  @override
  State<ImportStaffSalariesSheet> createState() =>
      _ImportStaffSalariesSheetState();
}

class _ImportStaffSalariesSheetState extends State<ImportStaffSalariesSheet> {
  int _monthOffset = 0;
  bool _loading = true;
  bool _importing = false;
  String? _error;
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _leaves = [];
  final Set<String> _selectedIds = {};
  final Map<String, TextEditingController> _overrideCtrls = {};

  DateTime get _targetMonth =>
      DateTime(DateTime.now().year, DateTime.now().month - _monthOffset, 1);

  String get _monthLabel => DateFormat('MMMM yyyy').format(_targetMonth);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _overrideCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.service.fetchActiveStaff(widget.restaurantId),
        widget.service.fetchApprovedLeaves(
          restaurantId: widget.restaurantId,
          targetMonth: _targetMonth,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _staff = results[0];
        _leaves = results[1];
        _selectedIds
          ..clear()
          ..addAll(
            _staff
                .where((s) => asExpenseDouble(s['salary']) > 0)
                .map((s) => (s['id'] ?? '').toString()),
          );
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Failed to load staff payroll: $e';
        });
      }
    }
  }

  double _finalAmountFor(Map<String, dynamic> staff) {
    final id = (staff['id'] ?? '').toString();
    final ctrl = _overrideCtrls[id];
    if (ctrl != null && ctrl.text.trim().isNotEmpty) {
      return (double.tryParse(ctrl.text.trim()) ?? 0).clamp(0.0, double.infinity);
    }
    final calc = computeEffectiveSalary(
      staff: staff,
      approvedLeaves: _leaves,
      targetMonth: _targetMonth,
    );
    return (calc.effectiveSalary * 100).roundToDouble() / 100.0;
  }

  bool get _hasDuplicate {
    final needle = _monthLabel.toLowerCase();
    return widget.existingExpenses.any((e) =>
        normalizeExpenseCategory(e['category']) == 'staff_salary' &&
        (e['subcategory'] ?? '').toString().toLowerCase().contains(needle));
  }

  Future<void> _import() async {
    if (_importing || _selectedIds.isEmpty) return;
    final selected = _staff
        .where((s) => _selectedIds.contains((s['id'] ?? '').toString()))
        .toList();
    if (selected.isEmpty) return;
    final total = selected.fold<double>(0, (s, r) => s + _finalAmountFor(r));
    if (total <= 0) {
      setState(() => _error = 'Total salary must be greater than ₹0.');
      return;
    }

    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final lines = selected.map((s) {
        final calc = computeEffectiveSalary(
          staff: s,
          approvedLeaves: _leaves,
          targetMonth: _targetMonth,
        );
        final finalAmt = _finalAmountFor(s);
        final name = '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();
        final pos = (s['position'] ?? 'staff').toString();
        final id = (s['id'] ?? '').toString();
        final overridden = _overrideCtrls[id]?.text.trim().isNotEmpty == true;
        if (calc.salaryType == 'daily') {
          return '$name ($pos) - ₹${calc.baseSalary}/day × ${calc.workingDays} days (${calc.leaveDays} leave) = ₹${finalAmt.toStringAsFixed(2)}${overridden ? ' [overridden]' : ''}';
        }
        return '$name ($pos) - ₹${calc.baseSalary}/month - ${calc.leaveDays} days leave (₹${calc.deduction.toStringAsFixed(2)} deducted) = ₹${finalAmt.toStringAsFixed(2)}${overridden ? ' [overridden]' : ''}';
      }).toList();
      final desc =
          'Staff salaries for $_monthLabel\n${lines.join('\n')}\nTotal: ₹${total.toStringAsFixed(2)}';
      final row = await widget.service.importStaffSalaries(
        restaurantId: widget.restaurantId,
        targetMonth: _targetMonth,
        totalAmount: total,
        description: desc,
      );
      if (!mounted) return;
      widget.onImported(row);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = 'Import failed: $e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTotal = _staff
        .where((s) => _selectedIds.contains((s['id'] ?? '').toString()))
        .fold<double>(0, (s, r) => s + _finalAmountFor(r));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
              decoration: const BoxDecoration(
                gradient: SwadeshiFinColors.navyGradient,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.users, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Import Staff Salaries',
                      style: GoogleFonts.poppins(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, color: Colors.white, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(36),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: List.generate(4, (i) {
                                final m = DateTime(DateTime.now().year, DateTime.now().month - i, 1);
                                final sel = _monthOffset == i;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(DateFormat('MMM yyyy').format(m)),
                                    selected: sel,
                                    selectedColor: SwadeshiFinColors.navy,
                                    labelStyle: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: sel ? Colors.white : context.textColor,
                                    ),
                                    onSelected: (_) {
                                      for (final c in _overrideCtrls.values) {
                                        c.clear();
                                      }
                                      setState(() => _monthOffset = i);
                                      _load();
                                    },
                                  ),
                                );
                              }),
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_hasDuplicate)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: SwadeshiFinColors.amber.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                'Salaries already imported for $_monthLabel. Check before importing again.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: context.textColor,
                                ),
                              ),
                            ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                _error!,
                                style: GoogleFonts.inter(fontSize: 12, color: AppColors.destructive),
                              ),
                            ),
                          if (_staff.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Text(
                                'No active staff members found.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(color: context.mutedTextColor),
                              ),
                            )
                          else ...[
                            for (final s in _staff) _buildStaffRow(context, s),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: (_importing || _selectedIds.isEmpty) ? null : _import,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: SwadeshiFinColors.orangeDeep,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(LucideIcons.download, size: 17),
                              label: Text(
                                _importing
                                    ? 'Importing...'
                                    : 'Import ${_selectedIds.length} Staff • ${fmtInr(selectedTotal)}',
                                style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStaffRow(BuildContext context, Map<String, dynamic> staff) {
    final id = (staff['id'] ?? '').toString();
    final name = '${staff['first_name'] ?? ''} ${staff['last_name'] ?? ''}'.trim();
    final pos = (staff['position'] ?? 'Staff').toString();
    final calc = computeEffectiveSalary(
      staff: staff,
      approvedLeaves: _leaves,
      targetMonth: _targetMonth,
    );
    final selected = _selectedIds.contains(id);
    final ctrl = _overrideCtrls.putIfAbsent(id, () => TextEditingController());

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: selected
            ? SwadeshiFinColors.navy.withValues(alpha: 0.06)
            : context.surfaceMutedColor.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected
              ? SwadeshiFinColors.navy.withValues(alpha: 0.35)
              : context.borderColor,
        ),
      ),
      child: Row(
        children: [
          Checkbox(
            value: selected,
            activeColor: SwadeshiFinColors.navy,
            onChanged: (v) => setState(() {
              if (v == true) {
                _selectedIds.add(id);
              } else {
                _selectedIds.remove(id);
              }
            }),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Staff' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                Text(
                  '$pos • ${calc.salaryType == 'daily' ? '₹${calc.baseSalary.toInt()}/day' : '₹${calc.baseSalary.toInt()}/mo'}'
                  '${calc.leaveDays > 0 ? ' • ${calc.leaveDays}d leave' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 86,
            child: TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                hintText: calc.effectiveSalary.round().toString(),
                prefixText: '₹',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
