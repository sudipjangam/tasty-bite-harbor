import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/pos_models.dart';

/// Clean 2-line QSR cart item card matching Web `QSRCartBottomSheet` (Image 5).
///
/// Line 1: drag grip, 2-line name + modifier/note/CUSTOM/COMP/1/2/1ST/LAST chips,
/// circular rose `-` / green `+` quantity steppers.
/// Line 2: `@unit · total` (strikethrough when complimentary) + compact
/// micro-actions (Priority cycle, `½`, `Comp`, `Edit`, `Delete`).
class QsrOrderCartItemTile extends StatelessWidget {
  final CartItem item;
  final String currencySymbol;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;
  final VoidCallback onToggleHalf;
  final VoidCallback onToggleComplimentary;
  final VoidCallback onCyclePriority;
  final void Function(double? customPrice, String notes) onEditItem;
  final bool showDragHandle;
  final int? reorderIndex;

  const QsrOrderCartItemTile({
    super.key,
    required this.item,
    this.currencySymbol = '₹',
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    required this.onToggleHalf,
    required this.onToggleComplimentary,
    required this.onCyclePriority,
    required this.onEditItem,
    this.showDragHandle = true,
    this.reorderIndex,
  });

  static String _formatAmount(double value, String symbol) {
    final absVal = value.abs();
    final numStr = absVal == absVal.roundToDouble()
        ? absVal.toInt().toString()
        : absVal.toStringAsFixed(2);
    return value < 0 ? '-$symbol$numStr' : '$symbol$numStr';
  }

  double get _baseModifiersTotal =>
      item.selectedModifiers.fold(0.0, (sum, mod) => sum + mod.price);

  double get _referenceUnitPrice =>
      (item.originalPrice ?? item.price) + _baseModifiersTotal;

  double get _referenceLineTotal => _referenceUnitPrice * item.quantity;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderCol = item.isComplimentary
        ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.55 : 0.45)
        : (isDark ? AppColors.borderDark : const Color(0xFFE2E8F0));
    final textCol = isDark ? AppColors.textDark : const Color(0xFF0F172A);
    final mutedCol = isDark ? AppColors.textMutedDark : const Color(0xFF64748B);

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 9, 9, 7),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderCol, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Line 1: Grip | Name + Chips | - qty + ───────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showDragHandle)
                _buildDragHandle(mutedCol),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: item.isComplimentary ? mutedCol : textCol,
                      ),
                    ),
                    if (_hasBadgesOrMeta) ...[
                      const SizedBox(height: 4),
                      _buildBadgesWrap(isDark, mutedCol),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildQtyStepper(isDark, textCol),
            ],
          ),

          const SizedBox(height: 7),

          // ── Line 2: @unit · total | Micro-actions ───────────────────────
          Padding(
            padding: EdgeInsets.only(left: showDragHandle ? 20 : 0),
            child: Row(
              children: [
                Expanded(
                  child: _buildPriceSummary(isDark, textCol, mutedCol),
                ),
                const SizedBox(width: 6),
                _buildMicroActions(context, isDark, mutedCol),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDragHandle(Color mutedCol) {
    final grip = Padding(
      padding: const EdgeInsets.only(top: 2, right: 4),
      child: Icon(
        LucideIcons.gripVertical,
        size: 16,
        color: mutedCol.withValues(alpha: 0.55),
      ),
    );
    if (reorderIndex != null) {
      return ReorderableDragStartListener(
        index: reorderIndex!,
        child: grip,
      );
    }
    return grip;
  }

  bool get _hasBadgesOrMeta =>
      item.isCustom ||
      item.isComplimentary ||
      item.isHalf ||
      item.priority == 'first' ||
      item.priority == 'last' ||
      item.customPrice != null ||
      item.selectedModifiers.isNotEmpty ||
      item.notes.trim().isNotEmpty;

  Widget _buildBadgesWrap(bool isDark, Color mutedCol) {
    final chips = <Widget>[];

    if (item.isCustom) {
      chips.add(_miniBadge(
        label: 'CUSTOM',
        bg: isDark ? const Color(0xFF312E81) : const Color(0xFFEEF2FF),
        fg: isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5),
        border: const Color(0xFF6366F1).withValues(alpha: 0.3),
      ));
    }

    if (item.isComplimentary) {
      chips.add(_miniBadge(
        label: 'COMP',
        bg: isDark ? const Color(0xFF064E3B) : const Color(0xFFD1FAE5),
        fg: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
        border: const Color(0xFF10B981).withValues(alpha: 0.35),
      ));
    }

    if (item.isHalf) {
      chips.add(_miniBadge(
        label: '1/2',
        bg: isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7),
        fg: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
        border: const Color(0xFFF59E0B).withValues(alpha: 0.4),
      ));
    }

    if (item.priority == 'first') {
      chips.add(_miniBadge(
        label: '1ST',
        bg: isDark ? const Color(0xFF7C2D12) : const Color(0xFFFFEDD5),
        fg: isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
        border: const Color(0xFFF97316).withValues(alpha: 0.45),
      ));
    } else if (item.priority == 'last') {
      chips.add(_miniBadge(
        label: 'LAST',
        bg: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        fg: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
        border: const Color(0xFF64748B).withValues(alpha: 0.35),
      ));
    }

    if (item.customPrice != null && !item.isComplimentary) {
      chips.add(_miniBadge(
        label: 'EDITED',
        bg: isDark ? const Color(0xFF1E3A8A) : const Color(0xFFDBEAFE),
        fg: isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
        border: const Color(0xFF3B82F6).withValues(alpha: 0.35),
      ));
    }

    for (final mod in item.selectedModifiers) {
      final pricePart = mod.price > 0
          ? ' +${_formatAmount(mod.price, currencySymbol)}'
          : '';
      chips.add(
        Text(
          '+ ${mod.name}$pricePart',
          style: GoogleFonts.inter(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: AppColors.primary,
          ),
        ),
      );
    }

    if (item.notes.trim().isNotEmpty) {
      chips.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.messageSquare,
              size: 10,
              color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
            ),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                item.notes.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontStyle: FontStyle.italic,
                  color: mutedCol,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 4,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }

  Widget _miniBadge({
    required String label,
    required Color bg,
    required Color fg,
    required Color border,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildQtyStepper(bool isDark, Color textCol) {
    final minusBg = isDark ? const Color(0xFF4C1D24) : const Color(0xFFFFE4E6);
    final minusFg = isDark ? const Color(0xFFFDA4AF) : const Color(0xFFE11D48);
    final plusBg = isDark ? const Color(0xFF14532D) : const Color(0xFFDCFCE7);
    final plusFg = isDark ? const Color(0xFF86EFAC) : const Color(0xFF16A34A);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _circleStepperButton(
          icon: LucideIcons.minus,
          bg: minusBg,
          fg: minusFg,
          onTap: onDecrement,
          tooltip: 'Decrease quantity',
        ),
        Container(
          constraints: const BoxConstraints(minWidth: 24),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '${item.quantity}',
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: textCol,
            ),
          ),
        ),
        _circleStepperButton(
          icon: LucideIcons.plus,
          bg: plusBg,
          fg: plusFg,
          onTap: onIncrement,
          tooltip: 'Increase quantity',
        ),
      ],
    );
  }

  Widget _circleStepperButton({
    required IconData icon,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 15, color: fg),
          ),
        ),
      ),
    );
  }

  Widget _buildPriceSummary(bool isDark, Color textCol, Color mutedCol) {
    if (item.isComplimentary) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '@${_formatAmount(_referenceUnitPrice, currencySymbol)} · ${_formatAmount(_referenceLineTotal, currencySymbol)}',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: mutedCol.withValues(alpha: 0.75),
                decoration: TextDecoration.lineThrough,
                decorationColor: mutedCol,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              'FREE',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF059669),
              ),
            ),
          ],
        ),
      );
    }

    final unitText = _formatAmount(item.unitPrice, currencySymbol);
    final totalText = _formatAmount(item.totalPrice, currencySymbol);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: RichText(
        maxLines: 1,
        text: TextSpan(
          style: GoogleFonts.inter(fontSize: 11.5, color: mutedCol),
          children: [
            TextSpan(text: '@$unitText · '),
            TextSpan(
              text: totalText,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: textCol,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMicroActions(
    BuildContext context,
    bool isDark,
    Color mutedCol,
  ) {
    final isFirst = item.priority == 'first';
    final isLast = item.priority == 'last';
    final priorityBg = isFirst
        ? (isDark ? const Color(0xFF7C2D12) : const Color(0xFFFFEDD5))
        : (isLast
            ? (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))
            : (isDark ? const Color(0xFF0F172A) : Colors.white));
    final priorityFg = isFirst
        ? (isDark ? const Color(0xFFFDBA74) : const Color(0xFFEA580C))
        : (isLast
            ? (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155))
            : mutedCol);
    final priorityIcon = isFirst
        ? LucideIcons.flame
        : (isLast ? LucideIcons.arrowDownToLine : LucideIcons.clock);

    final halfBg = item.isHalf
        ? (isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7))
        : (isDark ? const Color(0xFF0F172A) : Colors.white);
    final halfFg = item.isHalf
        ? (isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309))
        : mutedCol;

    final compBg = item.isComplimentary
        ? (isDark ? const Color(0xFF064E3B) : const Color(0xFFD1FAE5))
        : (isDark ? const Color(0xFF0F172A) : Colors.white);
    final compFg = item.isComplimentary
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857))
        : mutedCol;

    final defaultBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final defaultBorder = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Priority cycle
        _microActionPill(
          tooltip: isFirst
              ? 'Priority: 1ST (tap for LAST)'
              : (isLast
                  ? 'Priority: LAST (tap for Normal)'
                  : 'Priority: Normal (tap for 1ST)'),
          bg: priorityBg,
          border: isFirst
              ? const Color(0xFFF97316).withValues(alpha: 0.45)
              : defaultBorder,
          onTap: onCyclePriority,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(priorityIcon, size: 12.5, color: priorityFg),
              if (isFirst || isLast) ...[
                const SizedBox(width: 2),
                Text(
                  isFirst ? '1ST' : 'LST',
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: priorityFg,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 4),

        // Half toggle (½)
        _microActionPill(
          tooltip: item.isHalf ? 'Remove Half (1/2)' : 'Mark Half (1/2)',
          bg: halfBg,
          border: item.isHalf
              ? const Color(0xFFF59E0B).withValues(alpha: 0.5)
              : defaultBorder,
          onTap: onToggleHalf,
          child: Text(
            '½',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: halfFg,
              height: 1,
            ),
          ),
        ),
        const SizedBox(width: 4),

        // Complimentary toggle
        _microActionPill(
          tooltip: item.isComplimentary
              ? 'Remove Complimentary'
              : 'Mark Complimentary',
          bg: compBg,
          border: item.isComplimentary
              ? const Color(0xFF10B981).withValues(alpha: 0.5)
              : defaultBorder,
          onTap: onToggleComplimentary,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Comp',
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: compFg,
              height: 1,
            ),
          ),
        ),
        const SizedBox(width: 4),

        // Edit price & note
        _microActionPill(
          tooltip: 'Edit price & note',
          bg: defaultBg,
          border: defaultBorder,
          onTap: () => _showEditDialog(context),
          child: Icon(
            LucideIcons.pencil,
            size: 12.5,
            color: item.customPrice != null || item.notes.trim().isNotEmpty
                ? AppColors.primary
                : mutedCol,
          ),
        ),
        const SizedBox(width: 4),

        // Delete item
        _microActionPill(
          tooltip: 'Remove item',
          bg: isDark ? const Color(0xFF4C1D24) : const Color(0xFFFFF1F2),
          border: const Color(0xFFE11D48).withValues(alpha: 0.25),
          onTap: onRemove,
          child: Icon(
            LucideIcons.trash2,
            size: 12.5,
            color: isDark ? const Color(0xFFFDA4AF) : const Color(0xFFE11D48),
          ),
        ),
      ],
    );
  }

  Widget _microActionPill({
    required String tooltip,
    required Color bg,
    required Color border,
    required VoidCallback onTap,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 5),
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: Container(
            height: 26,
            constraints: const BoxConstraints(minWidth: 26),
            padding: padding,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: border, width: 0.9),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  Future<void> _showEditDialog(BuildContext context) async {
    final initialPrice = item.customPrice ?? item.price;
    final priceCtrl = TextEditingController(
      text: initialPrice == initialPrice.roundToDouble()
          ? initialPrice.toInt().toString()
          : initialPrice.toStringAsFixed(2),
    );
    final noteCtrl = TextEditingController(text: item.notes);

    final result = await showDialog<_EditedItemPayload>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final mutedCol =
            isDark ? AppColors.textMutedDark : const Color(0xFF64748B);
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
          title: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Edit Item',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: mutedCol,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x, size: 18),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: InputDecoration(
                  labelText: 'Custom Unit Price ($currencySymbol)',
                  helperText:
                      'Base price: ${_formatAmount(item.price, currencySymbol)}',
                  border: const OutlineInputBorder(),
                  suffixIcon: item.customPrice != null
                      ? TextButton(
                          onPressed: () {
                            priceCtrl.text =
                                item.price == item.price.roundToDouble()
                                    ? item.price.toInt().toString()
                                    : item.price.toStringAsFixed(2);
                          },
                          child: const Text('Reset'),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: noteCtrl,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Kitchen Note',
                  hintText: 'e.g. Less spicy, no onion, extra crispy',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                final raw = priceCtrl.text.trim();
                final parsed = double.tryParse(raw);
                double? nextCustomPrice;
                if (parsed != null && parsed >= 0) {
                  final sameAsBase = (parsed - item.price).abs() < 0.001;
                  nextCustomPrice = sameAsBase ? null : parsed;
                }
                Navigator.of(ctx).pop(
                  _EditedItemPayload(
                    customPrice: nextCustomPrice,
                    notes: noteCtrl.text.trim(),
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    priceCtrl.dispose();
    noteCtrl.dispose();

    if (result != null) {
      onEditItem(result.customPrice, result.notes);
    }
  }
}

class _EditedItemPayload {
  final double? customPrice;
  final String notes;

  const _EditedItemPayload({
    required this.customPrice,
    required this.notes,
  });
}
