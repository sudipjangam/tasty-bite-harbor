import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../pos/data/qsr_order_checkout_service.dart';
import '../../../pos/models/pos_models.dart';
import 'qs_customer_input.dart';

/// Matches Images 8, 13, 14, 15 (Customer lookup + Order cart + Discount + Points Slider + Coupon + Hold/Kitchen/Pay).
class QsOrderSheet extends StatefulWidget {
  final String restaurantId;
  final List<CartItem> items;
  final TextEditingController nameController;
  final TextEditingController phoneController;
  final QsrOrderCheckoutService checkoutService;
  final CustomerLoyaltyProfile? loyaltyCustomer;
  final LoyaltyProgramConfig? loyaltyProgram;
  final int loyaltyPointsUsed;
  final double loyaltyDiscountAmount;
  final double discountAmount;
  final double discountPercentage;
  final PromoValidationResult? appliedCoupon;
  final bool couponLoading;
  final String? couponError;
  final String currencySymbol;
  final bool sendingToKitchen;

  final ValueChanged<CustomerLoyaltyLookupResult?> onCustomerResolved;
  final ValueChanged<List<({int quantity, String name, double price})>>
      onRepeatLastOrder;
  final ValueChanged<String> onIncrement;
  final ValueChanged<String> onDecrement;
  final ValueChanged<String> onRemove;
  final void Function(String id, String note) onSaveNote;
  final void Function(String id, String priority) onCyclePriority;
  final VoidCallback onAddCustom;
  final VoidCallback onClear;
  final void Function(double flat, double pct) onDiscountChange;
  final void Function(int pts, double discount) onLoyaltyChange;
  final ValueChanged<String> onApplyCoupon;
  final VoidCallback onRemoveCoupon;
  final VoidCallback onHold;
  final VoidCallback onSendToKitchen;
  final VoidCallback onPay;

  const QsOrderSheet({
    super.key,
    required this.restaurantId,
    required this.items,
    required this.nameController,
    required this.phoneController,
    required this.checkoutService,
    required this.loyaltyCustomer,
    required this.loyaltyProgram,
    required this.loyaltyPointsUsed,
    required this.loyaltyDiscountAmount,
    required this.discountAmount,
    required this.discountPercentage,
    required this.appliedCoupon,
    required this.couponLoading,
    required this.couponError,
    this.currencySymbol = '₹',
    this.sendingToKitchen = false,
    required this.onCustomerResolved,
    required this.onRepeatLastOrder,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    required this.onSaveNote,
    required this.onCyclePriority,
    required this.onAddCustom,
    required this.onClear,
    required this.onDiscountChange,
    required this.onLoyaltyChange,
    required this.onApplyCoupon,
    required this.onRemoveCoupon,
    required this.onHold,
    required this.onSendToKitchen,
    required this.onPay,
  });

  @override
  State<QsOrderSheet> createState() => _QsOrderSheetState();
}

class _QsOrderSheetState extends State<QsOrderSheet> {
  bool _showDiscount = false;
  bool _discountIsPct = false;
  bool _showPoints = false;
  bool _showCoupon = false;
  final _discountCtrl = TextEditingController();
  final _couponCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _discountIsPct = widget.discountPercentage > 0;
    if (_discountIsPct) {
      _discountCtrl.text = widget.discountPercentage.toStringAsFixed(0);
    } else if (widget.discountAmount > 0) {
      _discountCtrl.text = widget.discountAmount.toStringAsFixed(0);
    }
    if (widget.loyaltyPointsUsed > 0) _showPoints = true;
    if (widget.appliedCoupon != null) _showCoupon = true;
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _couponCtrl.dispose();
    super.dispose();
  }

  Future<void> _editNoteDialog(CartItem item) async {
    final ctrl = TextEditingController(text: item.notes);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note for ${item.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. Less spicy, no onion',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null) {
      widget.onSaveNote(item.id, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtotal = widget.items.fold<double>(
      0,
      (s, i) => s + (i.effectiveUnitPrice * i.quantity),
    );
    final manualDisc = widget.discountPercentage > 0
        ? (subtotal * widget.discountPercentage) / 100
        : widget.discountAmount;
    final couponDisc = widget.appliedCoupon?.calculatedDiscount ?? 0;
    final afterDisc = math.max(0.0, subtotal - manualDisc - couponDisc);
    final finalTotal = math.max(0.0, afterDisc - widget.loyaltyDiscountAmount);

    final ptValue = widget.loyaltyProgram?.amountPerPoint ?? 1.0;
    final maxPct = widget.loyaltyProgram?.maxRedemptionPercentage ?? 100.0;
    final maxVal = (afterDisc * maxPct) / 100.0;
    final maxPts = widget.loyaltyCustomer == null
        ? 0
        : math.min(
            widget.loyaltyCustomer!.loyaltyPoints,
            ptValue > 0 ? (maxVal / ptValue).floor() : 0,
          );

    final itemCount = widget.items.fold<int>(0, (s, i) => s + i.quantity);
    final sym = widget.currencySymbol;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 48,
            height: 4,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFDBA74), Color(0xFFF472B6)],
              ),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          // Scrollable middle (Customer + Order header + Items + Discounts/Points/Coupon)
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                    child: Column(
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(LucideIcons.x, size: 19),
                          ),
                        ),
                        QsCustomerInput(
                          restaurantId: widget.restaurantId,
                          nameController: widget.nameController,
                          phoneController: widget.phoneController,
                          currencySymbol: sym,
                          checkoutService: widget.checkoutService,
                          onCustomerResolved: widget.onCustomerResolved,
                          onRepeatLastOrder: widget.onRepeatLastOrder,
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),

                  // Order Header
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFF97316), Color(0xFFEC4899)],
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                LucideIcons.shoppingBag,
                                size: 13,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Order',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFF97316), Color(0xFFEC4899)],
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$itemCount',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: widget.onAddCustom,
                              icon: const Icon(LucideIcons.plus,
                                  size: 13, color: Color(0xFFF97316)),
                              label: const Text(
                                'Custom',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFF97316),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed:
                                  widget.items.isEmpty ? null : widget.onClear,
                              icon: const Icon(LucideIcons.trash2,
                                  size: 13, color: Color(0xFFEF4444)),
                              label: const Text(
                                'Clear',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFEF4444),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Cart items
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    itemCount: widget.items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                final it = widget.items[idx];
                final line = it.effectiveUnitPrice * it.quantity;
                return Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: context.surfaceMutedColor.withValues(alpha: 0.65),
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '$sym${line.toStringAsFixed(2)}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFFEC4899),
                              ),
                            ),
                            if (it.notes.isNotEmpty)
                              Text(
                                'Note: ${it.notes}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 10.5,
                                  color: context.mutedTextColor,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => it.quantity <= 1
                            ? widget.onRemove(it.id)
                            : widget.onDecrement(it.id),
                        icon: Icon(
                          it.quantity <= 1
                              ? LucideIcons.trash2
                              : LucideIcons.minus,
                          size: 15,
                        ),
                      ),
                      Text(
                        '${it.quantity}',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => widget.onIncrement(it.id),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFEDD5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            LucideIcons.plus,
                            size: 15,
                            color: Color(0xFFEA580C),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () {
                          const order = ['normal', 'first', 'last'];
                          final cur = order.indexOf(it.priority);
                          widget.onCyclePriority(
                            it.id,
                            order[(cur + 1) % order.length],
                          );
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: it.priority == 'first'
                                ? const Color(0xFFFEE2E2)
                                : it.priority == 'last'
                                    ? const Color(0xFFDBEAFE)
                                    : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            it.priority == 'first'
                                ? '1st'
                                : it.priority == 'last'
                                    ? 'Lst'
                                    : 'Norm',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: it.priority == 'first'
                                  ? const Color(0xFFB91C1C)
                                  : it.priority == 'last'
                                      ? const Color(0xFF1D4ED8)
                                      : const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _editNoteDialog(it),
                        icon: Icon(
                          LucideIcons.edit3,
                          size: 15,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

          const Divider(height: 1),
          // Discounts, Points Slider, Coupon
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Add Discount toggle
                _ToggleLink(
                  icon: LucideIcons.tag,
                  label: _showDiscount ? 'Hide Discount' : 'Add Discount',
                  color: const Color(0xFF64748B),
                  onTap: () => setState(() => _showDiscount = !_showDiscount),
                ),
                if (_showDiscount) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      ChoiceChip(
                        label: Text(sym),
                        selected: !_discountIsPct,
                        onSelected: (_) {
                          setState(() => _discountIsPct = false);
                          final val = double.tryParse(_discountCtrl.text) ?? 0;
                          widget.onDiscountChange(val, 0);
                        },
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('%'),
                        selected: _discountIsPct,
                        onSelected: (_) {
                          setState(() => _discountIsPct = true);
                          final val = double.tryParse(_discountCtrl.text) ?? 0;
                          widget.onDiscountChange(0, val.clamp(0, 100));
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _discountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            hintText: _discountIsPct ? '0-100%' : 'Amount',
                            isDense: true,
                          ),
                          onChanged: (v) {
                            final n = double.tryParse(v) ?? 0;
                            if (_discountIsPct) {
                              widget.onDiscountChange(0, n.clamp(0, 100));
                            } else {
                              widget.onDiscountChange(n, 0);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],

                // Loyalty Points Redeem toggle + Slider (Image 14)
                if (widget.loyaltyCustomer != null &&
                    widget.loyaltyCustomer!.loyaltyPoints > 0 &&
                    maxPts > 0) ...[
                  const SizedBox(height: 6),
                  _ToggleLink(
                    icon: LucideIcons.gift,
                    label: _showPoints
                        ? 'Hide Points'
                        : 'Redeem Points (${widget.loyaltyCustomer!.loyaltyPoints} pts)',
                    color: const Color(0xFF312E81),
                    onTap: () => setState(() => _showPoints = !_showPoints),
                  ),
                  if (_showPoints) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFDDD6FE)),
                      ),
                      child: Column(
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              Text(
                                'Available: ${widget.loyaltyCustomer!.loyaltyPoints} pts',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF312E81),
                                ),
                              ),
                              Text(
                                '1pt = $sym${ptValue.toStringAsFixed(ptValue % 1 == 0 ? 0 : 1)} • Max ${maxPct.toStringAsFixed(0)}%',
                                style: GoogleFonts.inter(
                                  fontSize: 10.5,
                                  color: const Color(0xFF6D28D9),
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            min: 0,
                            max: maxPts.toDouble(),
                            divisions: maxPts > 0 ? maxPts : 1,
                            value: widget.loyaltyPointsUsed
                                .clamp(0, maxPts)
                                .toDouble(),
                            activeColor: const Color(0xFF1E3A8A),
                            onChanged: (v) {
                              final pts = v.round();
                              widget.onLoyaltyChange(pts, pts * ptValue);
                            },
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Using ${widget.loyaltyPointsUsed} pts',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1E1B4B),
                                ),
                              ),
                              Text(
                                '-$sym${widget.loyaltyDiscountAmount.toStringAsFixed(0)} off',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF4338CA),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],

                // Coupon toggle (Image 15)
                const SizedBox(height: 6),
                _ToggleLink(
                  icon: LucideIcons.ticket,
                  label: _showCoupon ? 'Hide Coupon' : 'Apply Coupon',
                  color: const Color(0xFF059669),
                  onTap: () => setState(() => _showCoupon = !_showCoupon),
                ),
                if (_showCoupon) ...[
                  const SizedBox(height: 6),
                  if (widget.appliedCoupon != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF6EE7B7)),
                      ),
                      child: Row(
                        children: [
                          const Icon(LucideIcons.check,
                              size: 15, color: Color(0xFF059669)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${widget.appliedCoupon!.code} (-$sym${couponDisc.toStringAsFixed(0)})',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF065F46),
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onRemoveCoupon,
                            icon: const Icon(LucideIcons.x, size: 15),
                          ),
                        ],
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _couponCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              hintText: 'ENTER CODE',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: widget.couponLoading
                              ? null
                              : () =>
                                  widget.onApplyCoupon(_couponCtrl.text.trim()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                          ),
                          child: widget.couponLoading
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Apply'),
                        ),
                      ],
                    ),
                  if ((widget.couponError ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      widget.couponError!,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: AppColors.destructive,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          ],
          ),
          ),
          ),
          const Divider(height: 1),
          // Pinned footer: Totals & CTA Buttons
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (manualDisc > 0 ||
                    couponDisc > 0 ||
                    widget.loyaltyDiscountAmount > 0) ...[
                  _sumRow('Subtotal', '$sym${subtotal.toStringAsFixed(2)}'),
                  if (manualDisc > 0)
                    _sumRow(
                      'Discount',
                      '-$sym${manualDisc.toStringAsFixed(2)}',
                      color: const Color(0xFF059669),
                    ),
                  if (couponDisc > 0)
                    _sumRow(
                      'Coupon (${widget.appliedCoupon?.code ?? ""})',
                      '-$sym${couponDisc.toStringAsFixed(2)}',
                      color: const Color(0xFF059669),
                    ),
                  if (widget.loyaltyDiscountAmount > 0)
                    _sumRow(
                      'Points (${widget.loyaltyPointsUsed} pts)',
                      '-$sym${widget.loyaltyDiscountAmount.toStringAsFixed(2)}',
                      color: const Color(0xFF312E81),
                    ),
                  const SizedBox(height: 4),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: context.mutedTextColor,
                      ),
                    ),
                    Text(
                      '$sym${finalTotal.toStringAsFixed(2)}',
                      style: GoogleFonts.poppins(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFEC4899),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Hold | Kitchen
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: widget.items.isEmpty ? null : widget.onHold,
                        icon: const Icon(LucideIcons.pauseCircle,
                            size: 16, color: Color(0xFFB45309)),
                        label: const Text('Hold'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF92400E),
                          backgroundColor: const Color(0xFFFEFCE8),
                          side: const BorderSide(color: Color(0xFFFDE047)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: widget.items.isEmpty || widget.sendingToKitchen
                            ? null
                            : widget.onSendToKitchen,
                        borderRadius: BorderRadius.circular(14),
                        child: Ink(
                          height: 46,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF2563EB), Color(0xFF0F172A)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Center(
                            child: widget.sendingToKitchen
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(LucideIcons.chefHat,
                                          size: 16, color: Colors.white),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Kitchen',
                                        style: GoogleFonts.inter(
                                          fontSize: 13.5,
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
                const SizedBox(height: 10),

                // Pay button
                InkWell(
                  onTap: widget.items.isEmpty ? null : widget.onPay,
                  borderRadius: BorderRadius.circular(16),
                  child: Ink(
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF97316), Color(0xFFEC4899)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFEC4899).withValues(alpha: 0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.sparkles,
                              size: 17, color: Colors.white),
                          const SizedBox(width: 8),
                          Text(
                            'Pay $sym${finalTotal.toStringAsFixed(2)}',
                            style: GoogleFonts.poppins(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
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

  Widget _sumRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: color ?? context.mutedTextColor,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: color ?? context.textColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleLink extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ToggleLink({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
