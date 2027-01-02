import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/menu_management_service.dart';
import '../../models/menu_item_model.dart';
import 'menu_helpers.dart';

/// 1:1 mirror of web `AddMenuItemForm.tsx` & screenshots 2–3.
class AddEditMenuItemSheet extends StatefulWidget {
  final String restaurantId;
  final MenuItem? editingItem;
  final List<String> categories;
  final List<CategoryMetaModel> categoryMetas;
  final MenuManagementService? service;
  final ValueChanged<MenuItem> onSaved;

  const AddEditMenuItemSheet({
    super.key,
    required this.restaurantId,
    this.editingItem,
    required this.categories,
    this.categoryMetas = const [],
    this.service,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    required String restaurantId,
    MenuItem? editingItem,
    required List<String> categories,
    List<CategoryMetaModel> categoryMetas = const [],
    MenuManagementService? service,
    required ValueChanged<MenuItem> onSaved,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddEditMenuItemSheet(
        restaurantId: restaurantId,
        editingItem: editingItem,
        categories: categories,
        categoryMetas: categoryMetas,
        service: service,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<AddEditMenuItemSheet> createState() => _AddEditMenuItemSheetState();
}

class _VariantDraft {
  final String? id;
  final bool isExisting;
  final TextEditingController nameCtrl;
  final TextEditingController priceCtrl;

  _VariantDraft({
    this.id,
    this.isExisting = false,
    String name = '',
    String price = '',
  })  : nameCtrl = TextEditingController(text: name),
        priceCtrl = TextEditingController(text: price);

  void dispose() {
    nameCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _AddEditMenuItemSheetState extends State<AddEditMenuItemSheet> {
  final _picker = ImagePicker();
  late final MenuManagementService _service =
      widget.service ?? MenuManagementService();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _hiNameCtrl;
  late final TextEditingController _hiDescCtrl;
  late final TextEditingController _mrNameCtrl;
  late final TextEditingController _mrDescCtrl;
  late final TextEditingController _baseQtyCtrl;

  late List<String> _categories;
  String? _selectedCategory;
  String _dietType = 'veg'; // 'veg' | 'non_veg' | 'other'
  bool _isSpecial = false;
  late Set<String> _dietaryTags;
  bool _showTranslations = false;
  String _pricingType = 'fixed'; // 'fixed' | 'weight' | 'volume' | 'unit'
  String _pricingUnit = 'piece';
  String? _imageUrl;
  bool _isUploading = false;
  bool _isSaving = false;
  String? _error;

  final List<_VariantDraft> _variants = [];
  final List<String> _deletedVariantIds = [];

  bool get _isEditing => widget.editingItem != null;

  @override
  void initState() {
    super.initState();
    final it = widget.editingItem;
    _categories = [...widget.categories];
    _nameCtrl = TextEditingController(text: it?.name ?? '');
    _priceCtrl = TextEditingController(
      text: it != null ? it.price.toStringAsFixed(it.price % 1 == 0 ? 0 : 2) : '',
    );
    _descCtrl = TextEditingController(text: it?.description ?? '');
    _hiNameCtrl =
        TextEditingController(text: it?.translationField('hi', 'name') ?? '');
    _hiDescCtrl = TextEditingController(
        text: it?.translationField('hi', 'description') ?? '');
    _mrNameCtrl =
        TextEditingController(text: it?.translationField('mr', 'name') ?? '');
    _mrDescCtrl = TextEditingController(
        text: it?.translationField('mr', 'description') ?? '');
    _baseQtyCtrl = TextEditingController(
      text: it?.baseUnitQuantity != null
          ? it!.baseUnitQuantity!.toString()
          : '1',
    );

    if (it != null) {
      if (it.category.trim().isNotEmpty && !_categories.contains(it.category)) {
        _categories.insert(0, it.category);
      }
      _selectedCategory = it.category.trim().isNotEmpty ? it.category : null;
      _dietType = it.isVeg == true
          ? 'veg'
          : it.isVeg == false
              ? 'non_veg'
              : 'other';
      _isSpecial = it.isSpecial;
      _dietaryTags = {...it.dietaryTags};
      _showTranslations = it.hasTranslations;
      _pricingType = (it.pricingType ?? 'fixed').isNotEmpty
          ? it.pricingType!
          : 'fixed';
      _pricingUnit = (it.pricingUnit ?? 'piece').isNotEmpty
          ? it.pricingUnit!
          : _defaultUnitFor(_pricingType);
      _imageUrl = it.imageUrl;
      for (final v in it.variants) {
        _variants.add(
          _VariantDraft(
            id: v.id,
            isExisting: v.isExisting,
            name: v.name,
            price: v.price.toStringAsFixed(v.price % 1 == 0 ? 0 : 2),
          ),
        );
      }
    } else {
      _dietaryTags = {};
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _descCtrl.dispose();
    _hiNameCtrl.dispose();
    _hiDescCtrl.dispose();
    _mrNameCtrl.dispose();
    _mrDescCtrl.dispose();
    _baseQtyCtrl.dispose();
    for (final v in _variants) {
      v.dispose();
    }
    super.dispose();
  }

  String _defaultUnitFor(String pricingType) => switch (pricingType) {
        'weight' => 'kg',
        'volume' => 'l',
        _ => 'piece',
      };

  List<({String value, String label})> _unitOptions(String pricingType) =>
      switch (pricingType) {
        'weight' => const [
            (value: 'kg', label: 'Kilogram (kg)'),
            (value: 'g', label: 'Gram (g)'),
          ],
        'volume' => const [
            (value: 'l', label: 'Litre (l)'),
            (value: 'ml', label: 'Millilitre (ml)'),
          ],
        _ => const [
            (value: 'piece', label: 'Piece'),
            (value: 'plate', label: 'Plate'),
            (value: 'unit', label: 'Unit'),
          ],
      };

  Future<void> _addNewCategoryDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Category'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g., Jain Pizza'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
            ),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty) {
      setState(() {
        if (!_categories.contains(name)) _categories.add(name);
        _selectedCategory = name;
      });
    }
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(source: source, imageQuality: 85);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      setState(() {
        _isUploading = true;
        _error = null;
      });
      final url = await _service.uploadDishImage(
        bytes: bytes,
        fileName: picked.name,
      );
      if (mounted) {
        setState(() {
          _imageUrl = url;
          _isUploading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _error = 'Photo upload failed: $e';
        });
      }
    }
  }

  Future<void> _handleSave() async {
    final name = _nameCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim()) ?? -1;
    if (name.isEmpty) {
      setState(() => _error = 'Please enter an item name.');
      return;
    }
    if (price < 0) {
      setState(() => _error = 'Please enter a valid price.');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final translations = <String, dynamic>{};
      if (_hiNameCtrl.text.trim().isNotEmpty ||
          _hiDescCtrl.text.trim().isNotEmpty) {
        translations['hi'] = {
          if (_hiNameCtrl.text.trim().isNotEmpty) 'name': _hiNameCtrl.text.trim(),
          if (_hiDescCtrl.text.trim().isNotEmpty)
            'description': _hiDescCtrl.text.trim(),
        };
      }
      if (_mrNameCtrl.text.trim().isNotEmpty ||
          _mrDescCtrl.text.trim().isNotEmpty) {
        translations['mr'] = {
          if (_mrNameCtrl.text.trim().isNotEmpty) 'name': _mrNameCtrl.text.trim(),
          if (_mrDescCtrl.text.trim().isNotEmpty)
            'description': _mrDescCtrl.text.trim(),
        };
      }

      final variants = <MenuItemVariant>[];
      for (int i = 0; i < _variants.length; i++) {
        final vd = _variants[i];
        final vn = vd.nameCtrl.text.trim();
        final vp = double.tryParse(vd.priceCtrl.text.trim()) ?? 0;
        if (vn.isEmpty || vp <= 0) continue;
        variants.add(
          MenuItemVariant(
            id: vd.id ?? '',
            name: vn,
            price: vp,
            sortOrder: i,
            isExisting: vd.isExisting,
          ),
        );
      }

      final bool? isVeg = _dietType == 'veg'
          ? true
          : _dietType == 'non_veg'
              ? false
              : null;

      final draft = MenuItem(
        id: widget.editingItem?.id ?? '',
        restaurantId: widget.restaurantId,
        name: name,
        description: _descCtrl.text.trim(),
        price: price,
        category: (_selectedCategory ?? '').trim().isNotEmpty
            ? _selectedCategory!.trim()
            : 'Other',
        imageUrl: _imageUrl,
        isAvailable: widget.editingItem?.isAvailable ?? true,
        isVeg: isVeg,
        isSpecial: _isSpecial,
        dietaryTags: _dietaryTags.toList(),
        translations: translations,
        pricingType: _pricingType,
        pricingUnit: _pricingType != 'fixed' ? _pricingUnit : null,
        baseUnitQuantity: _pricingType != 'fixed'
            ? (double.tryParse(_baseQtyCtrl.text.trim()) ?? 1.0)
            : null,
        variants: variants,
      );

      final saved = await _service.saveMenuItem(
        restaurantId: widget.restaurantId,
        item: draft,
        isEditing: _isEditing,
        deletedVariantIds: _deletedVariantIds,
      );

      if (!mounted) return;
      widget.onSaved(saved);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.92,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 6),
          // Soft Mint Header (matching screenshots 2 & 3)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFECFDF5), Color(0xFFD1FAE5)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    LucideIcons.chefHat,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isEditing ? 'Edit Item' : 'Add New Item',
                        style: GoogleFonts.poppins(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF047857),
                        ),
                      ),
                      Text(
                        _isEditing
                            ? 'Update dish details, price & tags'
                            : 'Create delicious restaurant offering',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x,
                      size: 19, color: Color(0xFF475569)),
                ),
              ],
            ),
          ),

          // Scrollable Form
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        _error!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],

                  // Row: ITEM NAME | PRICE (₹)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('📝 ITEM NAME'),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _nameCtrl,
                              decoration: _inputDeco('e.g., Paneer Tikka'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('💰 PRICE (₹)'),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _priceCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: _inputDeco('0.00'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // CATEGORY dropdown + quick "+ New"
                  Row(
                    children: [
                      _fieldLabel('📁 CATEGORY'),
                      const Spacer(),
                      InkWell(
                        onTap: _addNewCategoryDialog,
                        child: const Text(
                          '+ New',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategory != null &&
                            _categories.contains(_selectedCategory)
                        ? _selectedCategory
                        : null,
                    isExpanded: true,
                    decoration: _inputDeco('Select category'),
                    items: _categories
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                '${getCategoryEmoji(c)} $c',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedCategory = v),
                  ),
                  const SizedBox(height: 14),

                  // DESCRIPTION
                  _fieldLabel('📄 DESCRIPTION'),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _descCtrl,
                    decoration: _inputDeco('Short description...'),
                  ),
                  const SizedBox(height: 16),

                  // DIET / FOOD TYPE (3-way segmented)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _fieldLabel('DIET / FOOD TYPE'),
                      Text(
                        'SELECT ONE',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        _dietBtn('veg', 'Veg', const Color(0xFF059669),
                            const VegIndicator(isVeg: true, size: 12)),
                        _dietBtn('non_veg', 'Non-Veg', const Color(0xFFE11D48),
                            const VegIndicator(isVeg: false, size: 12)),
                        _dietBtn(
                          'other',
                          'Other',
                          const Color(0xFF7C3AED),
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0xFFC4B5FD), Color(0xFF8B5CF6)],
                              ),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Special Toggle Card
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF5FF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE9D5FF)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '⭐ Special',
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF7E22CE),
                                ),
                              ),
                              Text(
                                'Highlight',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: const Color(0xFFA855F7),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _isSpecial,
                          activeTrackColor: const Color(0xFF9333EA),
                          onChanged: (v) => setState(() => _isSpecial = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Dietary & Highlight Tags (Multi-select)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      _fieldLabel('🏷️ DIETARY & HIGHLIGHT TAGS'),
                      Text(
                        'Multi-select',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: kDietaryTagOptions.map((opt) {
                      final active = _dietaryTags.contains(opt.id);
                      return InkWell(
                        onTap: () => setState(() {
                          if (active) {
                            _dietaryTags.remove(opt.id);
                          } else {
                            _dietaryTags.add(opt.id);
                          }
                        }),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFFECFDF5)
                                : context.cardColor,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: active
                                  ? const Color(0xFF10B981)
                                  : context.borderColor,
                              width: active ? 1.5 : 1,
                            ),
                          ),
                          child: Text(
                            opt.label,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w600,
                              color: active
                                  ? const Color(0xFF047857)
                                  : context.textColor,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),

                  // Hindi & Marathi Translations Accordion
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Column(
                      children: [
                        InkWell(
                          onTap: () => setState(
                            () => _showTranslations = !_showTranslations,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.languages,
                                  size: 16,
                                  color: Color(0xFFB45309),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'HINDI & MARATHI TRANSLATIONS (OPTIONAL)',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF92400E),
                                    ),
                                  ),
                                ),
                                Icon(
                                  _showTranslations
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: 16,
                                  color: const Color(0xFF92400E),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_showTranslations)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: Column(
                              children: [
                                TextField(
                                  controller: _hiNameCtrl,
                                  decoration: _inputDeco('Hindi Name (हिंदी)'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _hiDescCtrl,
                                  decoration:
                                      _inputDeco('Hindi Description (optional)'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _mrNameCtrl,
                                  decoration:
                                      _inputDeco('Marathi Name (मराठी)'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _mrDescCtrl,
                                  decoration: _inputDeco(
                                      'Marathi Description (optional)'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Pricing Configuration card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF).withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: [
                            Text(
                              '⚖️ PRICING CONFIGURATION',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF1E3A8A),
                              ),
                            ),
                            Text(
                              'Fixed or weight/volume',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: _pricingType,
                          isExpanded: true,
                          decoration: _inputDeco('Pricing type'),
                          items: const [
                            DropdownMenuItem(
                              value: 'fixed',
                              child: Text('📦 Fixed Price',
                                  overflow: TextOverflow.ellipsis),
                            ),
                            DropdownMenuItem(
                              value: 'weight',
                              child: Text('⚖️ By Weight (kg/g)',
                                  overflow: TextOverflow.ellipsis),
                            ),
                            DropdownMenuItem(
                              value: 'volume',
                              child: Text('🧴 By Volume (L/ml)',
                                  overflow: TextOverflow.ellipsis),
                            ),
                            DropdownMenuItem(
                              value: 'unit',
                              child: Text('🔢 By Unit/Piece',
                                  overflow: TextOverflow.ellipsis),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _pricingType = v;
                              _pricingUnit = _defaultUnitFor(v);
                            });
                          },
                        ),
                        if (_pricingType != 'fixed') ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _unitOptions(_pricingType)
                                          .any((u) => u.value == _pricingUnit)
                                      ? _pricingUnit
                                      : _defaultUnitFor(_pricingType),
                                  decoration: _inputDeco('Unit'),
                                  items: _unitOptions(_pricingType)
                                      .map((u) => DropdownMenuItem(
                                            value: u.value,
                                            child: Text(u.label),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _pricingUnit = v);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _baseQtyCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: _inputDeco('Base Qty (e.g. 1)'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Size Variants card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF).withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFC7D2FE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: [
                            Text(
                              '📚 SIZE VARIANTS',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF3730A3),
                              ),
                            ),
                            Text(
                              'e.g. Half / Full',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ..._variants.asMap().entries.map((entry) {
                          final i = entry.key;
                          final vd = entry.value;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: vd.nameCtrl,
                                    decoration: _inputDeco('Half / Full'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: vd.priceCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: _inputDeco('₹ Price'),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setState(() {
                                      if (vd.isExisting &&
                                          (vd.id ?? '').isNotEmpty) {
                                        _deletedVariantIds.add(vd.id!);
                                      }
                                      vd.dispose();
                                      _variants.removeAt(i);
                                    });
                                  },
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 16,
                                    color: Color(0xFFEF4444),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        OutlinedButton.icon(
                          onPressed: () =>
                              setState(() => _variants.add(_VariantDraft())),
                          icon: const Icon(LucideIcons.plus, size: 15),
                          label: const Text('Add Size Variant'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF4F46E5),
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFA5B4FC)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ITEM PHOTO Upload Box
                  _fieldLabel('ITEM PHOTO'),
                  const SizedBox(height: 8),
                  _buildPhotoBox(context),
                ],
              ),
            ),
          ),

          const Divider(height: 1),
          // Pinned Footer: Cancel | Add Item / Save Changes
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed:
                      _isSaving ? null : () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: _isSaving || _isUploading ? null : _handleSave,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(LucideIcons.chefHat, size: 16),
                  label: Text(
                    _isSaving
                        ? 'Saving...'
                        : _isEditing
                            ? 'Save Changes'
                            : 'Add Item',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String? _cachedImageDataUri;
  Uint8List? _cachedImageBytes;

  Widget _buildPhotoBox(BuildContext context) {
    final hasImg = (_imageUrl ?? '').trim().isNotEmpty &&
        !_imageUrl!.contains('placeholder');
    if (hasImg) {
      Widget img;
      if (_imageUrl!.startsWith('data:image')) {
        if (_cachedImageDataUri != _imageUrl) {
          _cachedImageDataUri = _imageUrl;
          final comma = _imageUrl!.indexOf(',');
          try {
            _cachedImageBytes =
                comma > 0 ? base64Decode(_imageUrl!.substring(comma + 1)) : null;
          } catch (_) {
            _cachedImageBytes = null;
          }
        }
        img = _cachedImageBytes != null
            ? Image.memory(
                _cachedImageBytes!,
                height: 130,
                width: double.infinity,
                cacheWidth: 512,
                fit: BoxFit.cover,
              )
            : const SizedBox.shrink();
      } else {
        img = Image.network(
          _imageUrl!,
          height: 130,
          width: double.infinity,
          cacheWidth: 512,
          fit: BoxFit.cover,
        );
      }
      return Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: img,
          ),
          Positioned(
            top: 8,
            right: 8,
            child: InkWell(
              onTap: () => setState(() => _imageUrl = null),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Colors.black87,
                  shape: BoxShape.circle,
                ),
                child: const Icon(LucideIcons.x, size: 14, color: Colors.white),
              ),
            ),
          ),
        ],
      );
    }

    return InkWell(
      onTap: _isUploading
          ? null
          : () => showModalBottomSheet<void>(
                context: context,
                builder: (sheetCtx) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: const Icon(LucideIcons.camera),
                        title: const Text('Take Photo'),
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          _pickAndUploadImage(ImageSource.camera);
                        },
                      ),
                      ListTile(
                        leading: const Icon(LucideIcons.image),
                        title: const Text('Choose from Gallery'),
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          _pickAndUploadImage(ImageSource.gallery);
                        },
                      ),
                    ],
                  ),
                ),
              ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5).withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFF6EE7B7),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFD1FAE5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: _isUploading
                  ? const Padding(
                      padding: EdgeInsets.all(9),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF059669),
                      ),
                    )
                  : const Icon(
                      LucideIcons.image,
                      size: 18,
                      color: Color(0xFF059669),
                    ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isUploading ? 'Uploading...' : 'Upload Dish Image',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF047857),
                    ),
                  ),
                  Text(
                    'PNG, JPG, GIF or HEIC (max 5MB)',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      color: context.mutedTextColor,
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

  Widget _dietBtn(
    String value,
    String label,
    Color activeColor,
    Widget icon,
  ) {
    final active = _dietType == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _dietType = value),
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? context.cardColor : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            border: active ? Border.all(color: activeColor, width: 1.4) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon,
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: active ? activeColor : context.textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.4,
        color: context.textColor,
      ),
    );
  }

  InputDecoration _inputDeco(String hint) {
    return InputDecoration(
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: context.cardColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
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
        borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
      ),
    );
  }
}
