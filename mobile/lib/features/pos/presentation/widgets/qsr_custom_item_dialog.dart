import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Immutable payload emitted by [QsrCustomItemDialog] when adding a custom item.
class QsrCustomItemData {
  final String name;
  final double price;
  final int quantity;
  final String note;
  final bool isVeg;

  const QsrCustomItemData({
    required this.name,
    required this.price,
    required this.quantity,
    this.note = '',
    this.isVeg = true,
  });

  double get totalPrice => price * quantity;
}

class _QuickAddPreset {
  final String name;
  final double price;

  const _QuickAddPreset({
    required this.name,
    required this.price,
  });
}

/// Flutter parity widget for Web `QSRCustomItemDialog` with quick-add chips,
/// name & price inputs, qty stepper, optional note, veg/non-veg toggle, and
/// live total preview.
class QsrCustomItemDialog extends StatefulWidget {
  final ValueChanged<QsrCustomItemData> onAddItem;
  final String currencySymbol;

  const QsrCustomItemDialog({
    super.key,
    required this.onAddItem,
    this.currencySymbol = '₹',
  });

  static const List<_QuickAddPreset> _presets = [
    _QuickAddPreset(name: 'Water Bottle (1L)', price: 20),
    _QuickAddPreset(name: 'Soft Drink / Can', price: 40),
    _QuickAddPreset(name: 'Disposable Packaging', price: 10),
    _QuickAddPreset(name: 'Extra Dip / Sauce', price: 15),
  ];

  /// Shows [QsrCustomItemDialog] as a rounded centered dialog on wide screens
  /// (`>=600px`) or as a rounded modal bottom sheet on phones.
  static Future<void> show(
    BuildContext context, {
    required ValueChanged<QsrCustomItemData> onAddItem,
    String currencySymbol = '₹',
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final content = QsrCustomItemDialog(
      onAddItem: onAddItem,
      currencySymbol: currencySymbol,
    );

    if (isWide) {
      return showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: content,
          ),
        ),
      );
    }

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => content,
    );
  }

  @override
  State<QsrCustomItemDialog> createState() => _QsrCustomItemDialogState();
}

class _QsrCustomItemDialogState extends State<QsrCustomItemDialog> {
  final _nameController = TextEditingController();
  final _priceController = TextEditingController();
  final _noteController = TextEditingController();

  int _quantity = 1;
  bool _isVeg = true;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_refresh);
    _priceController.addListener(_refresh);
  }

  @override
  void dispose() {
    _nameController.removeListener(_refresh);
    _priceController.removeListener(_refresh);
    _nameController.dispose();
    _priceController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  double? get _parsedPrice {
    final raw = _priceController.text.trim();
    if (raw.isEmpty) return null;
    final val = double.tryParse(raw);
    if (val == null || val < 0) return null;
    return val;
  }

  bool get _canSubmit =>
      _nameController.text.trim().isNotEmpty && _parsedPrice != null;

  void _applyPreset(_QuickAddPreset preset) {
    _nameController.text = preset.name;
    _priceController.text = preset.price == preset.price.roundToDouble()
        ? preset.price.toInt().toString()
        : preset.price.toStringAsFixed(2);
    setState(() {
      _isVeg = true;
      if (_quantity < 1) _quantity = 1;
    });
  }

  void _changeQty(int delta) {
    final next = _quantity + delta;
    if (next < 1) return;
    setState(() => _quantity = next);
  }

  void _handleSubmit() {
    final price = _parsedPrice;
    final name = _nameController.text.trim();
    if (name.isEmpty || price == null) return;

    widget.onAddItem(
      QsrCustomItemData(
        name: name,
        price: price,
        quantity: _quantity,
        note: _noteController.text.trim(),
        isVeg: _isVeg,
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final cardBg = isDark ? AppColors.cardDark : AppColors.cardLight;
    final textCol = isDark ? AppColors.textDark : AppColors.textLight;
    final mutedCol = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final borderCol = isDark ? AppColors.borderDark : AppColors.borderLight;
    final surfaceCol =
        isDark ? const Color(0xFF162032) : const Color(0xFFF8FAFC);

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomSafePad = MediaQuery.of(context).padding.bottom;
    final parsedPrice = _parsedPrice;

    return Padding(
      padding: EdgeInsets.only(bottom: isWide ? 0 : bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: isWide
              ? BorderRadius.circular(24)
              : const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: borderCol),
          boxShadow: const [
            BoxShadow(
              color: Color(0x330F172A),
              blurRadius: 28,
              offset: Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isWide)
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: mutedCol.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),

              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.primary.withValues(alpha: 0.18)
                            : const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.packagePlus,
                        size: 18,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Add Custom Item',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: textCol,
                        ),
                      ),
                    ),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: surfaceCol,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: borderCol.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Icon(
                            LucideIcons.x,
                            size: 16,
                            color: mutedCol,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Divider(height: 1, thickness: 1, color: borderCol),

              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Quick-add chips
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.sparkles,
                          size: 13,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Quick Add',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: mutedCol,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: QsrCustomItemDialog._presets.map((preset) {
                        final selected =
                            _nameController.text.trim() == preset.name &&
                                parsedPrice == preset.price;
                        final priceStr = preset.price ==
                                preset.price.roundToDouble()
                            ? '${widget.currencySymbol}${preset.price.toInt()}'
                            : '${widget.currencySymbol}${preset.price.toStringAsFixed(2)}';

                        return InkWell(
                          onTap: () => _applyPreset(preset),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primary
                                      .withValues(alpha: isDark ? 0.25 : 0.1)
                                  : surfaceCol,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selected ? AppColors.primary : borderCol,
                                width: selected ? 1.4 : 1,
                              ),
                            ),
                            child: Text(
                              '${preset.name} $priceStr',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: selected ? AppColors.primary : textCol,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 16),

                    // Item Name
                    _FieldLabel(text: 'Item Name'),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _nameController,
                      autofocus: true,
                      textCapitalization: TextCapitalization.words,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: textCol,
                      ),
                      decoration: _inputDecoration(
                        hintText: 'e.g., Extra Cheese, Special Sauce',
                        fillCol: isDark ? const Color(0xFF0F172A) : Colors.white,
                        borderCol: borderCol,
                        mutedCol: mutedCol,
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Price + Veg/Non-Veg toggle
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _FieldLabel(
                                text: 'Price (${widget.currencySymbol})',
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _priceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'^\d*\.?\d{0,2}'),
                                  ),
                                ],
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: textCol,
                                ),
                                decoration: _inputDecoration(
                                  hintText: '0.00',
                                  prefixText: '${widget.currencySymbol} ',
                                  fillCol: isDark
                                      ? const Color(0xFF0F172A)
                                      : Colors.white,
                                  borderCol: borderCol,
                                  mutedCol: mutedCol,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _FieldLabel(text: 'Type'),
                              const SizedBox(height: 6),
                              Container(
                                height: 46,
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: surfaceCol,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _FoodTypeToggleButton(
                                        label: 'Veg',
                                        color: AppColors.vegGreen,
                                        selected: _isVeg,
                                        onTap: () =>
                                            setState(() => _isVeg = true),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: _FoodTypeToggleButton(
                                        label: 'Non-Veg',
                                        color: AppColors.nonVegRed,
                                        selected: !_isVeg,
                                        onTap: () =>
                                            setState(() => _isVeg = false),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // Quantity Stepper
                    const _FieldLabel(text: 'Quantity'),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _StepperCircleButton(
                          icon: LucideIcons.minus,
                          color: AppColors.destructive,
                          bgColor: AppColors.destructive
                              .withValues(alpha: isDark ? 0.2 : 0.12),
                          enabled: _quantity > 1,
                          onTap: () => _changeQty(-1),
                        ),
                        SizedBox(
                          width: 68,
                          child: Text(
                            '$_quantity',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: textCol,
                            ),
                          ),
                        ),
                        _StepperCircleButton(
                          icon: LucideIcons.plus,
                          color: AppColors.available,
                          bgColor: AppColors.available
                              .withValues(alpha: isDark ? 0.2 : 0.14),
                          enabled: true,
                          onTap: () => _changeQty(1),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // Optional Note
                    const _FieldLabel(text: 'Note (Optional)'),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _noteController,
                      maxLines: 2,
                      minLines: 1,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: textCol,
                      ),
                      decoration: _inputDecoration(
                        hintText: 'e.g., Less spicy, serve chilled',
                        fillCol: isDark ? const Color(0xFF0F172A) : Colors.white,
                        borderCol: borderCol,
                        mutedCol: mutedCol,
                      ),
                    ),

                    // Live preview
                    if (_canSubmit && parsedPrice != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: surfaceCol,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderCol),
                        ),
                        child: Row(
                          children: [
                            _DietIndicatorDot(
                              color: _isVeg
                                  ? AppColors.vegGreen
                                  : AppColors.nonVegRed,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${_quantity}x ${_nameController.text.trim()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: textCol,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${widget.currencySymbol}${(parsedPrice * _quantity).toStringAsFixed(2)}',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Footer buttons
              Divider(height: 1, thickness: 1, color: borderCol),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  isWide ? 18 : (bottomSafePad > 0 ? bottomSafePad + 10 : 18),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: borderCol, width: 1.2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: textCol,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: _canSubmit
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFF6366F1),
                                      Color(0xFF9333EA),
                                    ],
                                  )
                                : null,
                            color: _canSubmit
                                ? null
                                : mutedCol.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ElevatedButton(
                            onPressed: _canSubmit ? _handleSubmit : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              disabledBackgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              'Add Item',
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _canSubmit
                                    ? Colors.white
                                    : mutedCol.withValues(alpha: 0.7),
                              ),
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
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hintText,
    String? prefixText,
    required Color fillCol,
    required Color borderCol,
    required Color mutedCol,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: GoogleFonts.inter(
        fontSize: 13,
        color: mutedCol.withValues(alpha: 0.75),
      ),
      prefixText: prefixText,
      prefixStyle: GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: mutedCol,
      ),
      filled: true,
      fillColor: fillCol,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: borderCol),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: borderCol),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;

  const _FieldLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: isDark ? AppColors.textDark : AppColors.textLight,
      ),
    );
  }
}

class _FoodTypeToggleButton extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _FoodTypeToggleButton({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: isDark ? 0.25 : 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: selected ? Border.all(color: color, width: 1.2) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _DietIndicatorDot(color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? color
                      : (isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DietIndicatorDot extends StatelessWidget {
  final Color color;

  const _DietIndicatorDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.3),
        borderRadius: BorderRadius.circular(3),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _StepperCircleButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bgColor;
  final bool enabled;
  final VoidCallback onTap;

  const _StepperCircleButton({
    required this.icon,
    required this.color,
    required this.bgColor,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: enabled ? bgColor : bgColor.withValues(alpha: 0.4),
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 18,
            color: enabled ? color : color.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
  }
}
