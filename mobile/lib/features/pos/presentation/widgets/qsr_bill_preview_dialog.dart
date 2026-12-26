import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Immutable line-item payload displayed in [QsrBillPreviewDialog].
///
/// Decoupled from mutable cart/order models so callers can pass cart items,
/// active KOT items, or recalled orders cleanly.
class BillPreviewLineItem {
  final String name;
  final double quantity;
  final double unitPrice;
  final double? lineTotalOverride;
  final bool isComplimentary;
  final String? modifiersSummary;
  final String? note;

  const BillPreviewLineItem({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.lineTotalOverride,
    this.isComplimentary = false,
    this.modifiersSummary,
    this.note,
  });

  double get lineTotal =>
      isComplimentary ? 0.0 : (lineTotalOverride ?? (unitPrice * quantity));

  String get formattedQuantity {
    if (quantity == quantity.roundToDouble()) {
      return quantity.toInt().toString();
    }
    final formatted = quantity.toStringAsFixed(2);
    return formatted.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

/// Exact Flutter parity widget for Web `BillPreviewStep` (Image 6).
///
/// Displays itemized bill breakdown, optional promo/discount/loyalty/GST/tip/
/// round-off lines, customer mobile & name inputs, `Print Bill`, `Send WhatsApp`,
/// and full-width dark navy `Choose Payment Method →` CTA.
class QsrBillPreviewDialog extends StatefulWidget {
  final List<BillPreviewLineItem> items;
  final double subtotal;
  final double total;
  final String restaurantName;
  final String tableOrCustomer;
  final String currencySymbol;

  final double promotionDiscountAmount;
  final String? promoLabel;
  final double manualDiscountAmount;
  final double? manualDiscountPercent;
  final double loyaltyDiscountAmount;
  final double gstAmount;
  final String gstLabel;
  final double tipAmount;
  final double roundOffAmount;

  final String initialCustomerMobile;
  final String initialCustomerName;
  final bool isPrinting;
  final bool isSendingWhatsApp;
  final bool closeOnProceed;

  final VoidCallback? onPrint;
  final Future<void> Function(String mobile, String name)? onSendWhatsApp;
  final VoidCallback? onProceedToPayment;
  final void Function(String mobile, String name)? onCustomerChanged;
  final VoidCallback? onClose;

  const QsrBillPreviewDialog({
    super.key,
    required this.items,
    required this.subtotal,
    required this.total,
    required this.restaurantName,
    required this.tableOrCustomer,
    this.currencySymbol = '₹',
    this.promotionDiscountAmount = 0.0,
    this.promoLabel,
    this.manualDiscountAmount = 0.0,
    this.manualDiscountPercent,
    this.loyaltyDiscountAmount = 0.0,
    this.gstAmount = 0.0,
    this.gstLabel = 'GST',
    this.tipAmount = 0.0,
    this.roundOffAmount = 0.0,
    this.initialCustomerMobile = '',
    this.initialCustomerName = '',
    this.isPrinting = false,
    this.isSendingWhatsApp = false,
    this.closeOnProceed = true,
    this.onPrint,
    this.onSendWhatsApp,
    this.onProceedToPayment,
    this.onCustomerChanged,
    this.onClose,
  });

  /// Shows [QsrBillPreviewDialog] as a centered rounded dialog on tablets/wide
  /// screens (`>=600px`) or as a rounded modal bottom sheet on phones.
  static Future<T?> show<T>(
    BuildContext context, {
    required List<BillPreviewLineItem> items,
    required double subtotal,
    required double total,
    required String restaurantName,
    required String tableOrCustomer,
    String currencySymbol = '₹',
    double promotionDiscountAmount = 0.0,
    String? promoLabel,
    double manualDiscountAmount = 0.0,
    double? manualDiscountPercent,
    double loyaltyDiscountAmount = 0.0,
    double gstAmount = 0.0,
    String gstLabel = 'GST',
    double tipAmount = 0.0,
    double roundOffAmount = 0.0,
    String initialCustomerMobile = '',
    String initialCustomerName = '',
    bool isPrinting = false,
    bool isSendingWhatsApp = false,
    bool closeOnProceed = true,
    VoidCallback? onPrint,
    Future<void> Function(String mobile, String name)? onSendWhatsApp,
    VoidCallback? onProceedToPayment,
    void Function(String mobile, String name)? onCustomerChanged,
    VoidCallback? onClose,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final content = QsrBillPreviewDialog(
      items: items,
      subtotal: subtotal,
      total: total,
      restaurantName: restaurantName,
      tableOrCustomer: tableOrCustomer,
      currencySymbol: currencySymbol,
      promotionDiscountAmount: promotionDiscountAmount,
      promoLabel: promoLabel,
      manualDiscountAmount: manualDiscountAmount,
      manualDiscountPercent: manualDiscountPercent,
      loyaltyDiscountAmount: loyaltyDiscountAmount,
      gstAmount: gstAmount,
      gstLabel: gstLabel,
      tipAmount: tipAmount,
      roundOffAmount: roundOffAmount,
      initialCustomerMobile: initialCustomerMobile,
      initialCustomerName: initialCustomerName,
      isPrinting: isPrinting,
      isSendingWhatsApp: isSendingWhatsApp,
      closeOnProceed: closeOnProceed,
      onPrint: onPrint,
      onSendWhatsApp: onSendWhatsApp,
      onProceedToPayment: onProceedToPayment,
      onCustomerChanged: onCustomerChanged,
      onClose: onClose,
    );

    if (isWide) {
      return showDialog<T>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 460,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
            ),
            child: content,
          ),
        ),
      );
    }

    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.92,
        ),
        child: content,
      ),
    );
  }

  @override
  State<QsrBillPreviewDialog> createState() => _QsrBillPreviewDialogState();
}

class _QsrBillPreviewDialogState extends State<QsrBillPreviewDialog> {
  static const _navyButtonColor = Color(0xFF0F172A);
  static const _emeraldTextLight = Color(0xFF047857);
  static const _emeraldTextDark = Color(0xFF34D399);
  static const _emeraldBorderLight = Color(0xFF6EE7B7);
  static const _emeraldBorderDark = Color(0xFF065F46);
  static const _amberTextLight = Color(0xFFB45309);
  static const _amberTextDark = Color(0xFFFBBF24);

  late final TextEditingController _mobileController;
  late final TextEditingController _nameController;
  bool _localSendingWhatsApp = false;

  @override
  void initState() {
    super.initState();
    _mobileController =
        TextEditingController(text: widget.initialCustomerMobile);
    _nameController = TextEditingController(text: widget.initialCustomerName);
    _mobileController.addListener(_handleCustomerFieldChange);
    _nameController.addListener(_handleCustomerFieldChange);
  }

  @override
  void didUpdateWidget(covariant QsrBillPreviewDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCustomerMobile != oldWidget.initialCustomerMobile &&
        widget.initialCustomerMobile != _mobileController.text) {
      _mobileController.text = widget.initialCustomerMobile;
    }
    if (widget.initialCustomerName != oldWidget.initialCustomerName &&
        widget.initialCustomerName != _nameController.text) {
      _nameController.text = widget.initialCustomerName;
    }
  }

  @override
  void dispose() {
    _mobileController.removeListener(_handleCustomerFieldChange);
    _nameController.removeListener(_handleCustomerFieldChange);
    _mobileController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _handleCustomerFieldChange() {
    if (mounted) {
      setState(() {});
    }
    widget.onCustomerChanged?.call(
      _mobileController.text.trim(),
      _nameController.text.trim(),
    );
  }

  bool get _hasValidPhone {
    final digits = _mobileController.text.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 10;
  }

  bool get _isSendingWA => widget.isSendingWhatsApp || _localSendingWhatsApp;

  String _formatMoney(double amount) =>
      '${widget.currencySymbol}${amount.toStringAsFixed(2)}';

  String _formatSignedMoney(double amount) {
    final absFormatted = _formatMoney(amount.abs());
    return amount < 0 ? '-$absFormatted' : '+$absFormatted';
  }

  Future<void> _handleSendWhatsApp() async {
    if (!_hasValidPhone || _isSendingWA || widget.onSendWhatsApp == null) {
      return;
    }
    setState(() => _localSendingWhatsApp = true);
    try {
      await widget.onSendWhatsApp!(
        _mobileController.text.trim(),
        _nameController.text.trim(),
      );
    } finally {
      if (mounted) {
        setState(() => _localSendingWhatsApp = false);
      }
    }
  }

  void _handleClose() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _handleProceed() {
    if (widget.closeOnProceed) {
      Navigator.of(context).pop();
    }
    widget.onProceedToPayment?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final cardBg = isDark ? AppColors.cardDark : AppColors.cardLight;
    final textCol = isDark ? AppColors.textDark : AppColors.textLight;
    final mutedCol = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final borderCol = isDark ? AppColors.borderDark : AppColors.borderLight;
    final tableBg = isDark ? const Color(0xFF0B1220) : const Color(0xFFF8FAFC);
    final tableHeaderBg =
        isDark ? const Color(0xFF162032) : const Color(0xFFF1F5F9);
    final emeraldText = isDark ? _emeraldTextDark : _emeraldTextLight;
    final emeraldBorder = isDark ? _emeraldBorderDark : _emeraldBorderLight;
    final amberText = isDark ? _amberTextDark : _amberTextLight;

    final itemCount = widget.items.length;
    final itemCountLabel = '$itemCount ${itemCount == 1 ? 'item' : 'items'}';
    final subtitleParts = <String>[
      if (widget.restaurantName.trim().isNotEmpty) widget.restaurantName.trim(),
      if (widget.tableOrCustomer.trim().isNotEmpty)
        widget.tableOrCustomer.trim(),
    ];
    final subtitleText =
        subtitleParts.isEmpty ? 'Quick Order' : subtitleParts.join(' • ');

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomSafePad = MediaQuery.of(context).padding.bottom;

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
                crossAxisAlignment: CrossAxisAlignment.center,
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
                      LucideIcons.receipt,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bill Preview',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: textCol,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: mutedCol,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Item count pill (kept cleanly separated from close button)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tableHeaderBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: borderCol),
                    ),
                    child: Text(
                      itemCountLabel,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: textCol,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _handleClose,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: tableHeaderBg,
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

            // Scrollable body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Bordered item table
                    Container(
                      decoration: BoxDecoration(
                        color: tableBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderCol),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          // Table header
                          Container(
                            color: tableHeaderBg,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 6,
                                  child: Text(
                                    'ITEM',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.7,
                                      color: mutedCol,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'QTY',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.7,
                                      color: mutedCol,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    'AMOUNT',
                                    textAlign: TextAlign.right,
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.7,
                                      color: mutedCol,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, thickness: 1, color: borderCol),

                          // Item rows
                          if (widget.items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 18,
                              ),
                              child: Text(
                                'No items in bill',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: mutedCol,
                                ),
                              ),
                            )
                          else
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: widget.items.length,
                              separatorBuilder: (_, _) => Divider(
                                height: 1,
                                thickness: 1,
                                color: borderCol.withValues(alpha: 0.55),
                              ),
                              itemBuilder: (_, idx) {
                                final item = widget.items[idx];
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        flex: 6,
                                        child: Padding(
                                          padding:
                                              const EdgeInsets.only(right: 8),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      item.name,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: GoogleFonts.inter(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: textCol,
                                                      ),
                                                    ),
                                                  ),
                                                  if (item.isComplimentary) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 5,
                                                        vertical: 1,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: AppColors.warning
                                                            .withValues(
                                                                alpha: 0.16),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                      ),
                                                      child: Text(
                                                        'COMP',
                                                        style:
                                                            GoogleFonts.inter(
                                                          fontSize: 9,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: amberText,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              if (item.modifiersSummary !=
                                                      null &&
                                                  item.modifiersSummary!
                                                      .trim()
                                                      .isNotEmpty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 2),
                                                  child: Text(
                                                    item.modifiersSummary!
                                                        .trim(),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: GoogleFonts.inter(
                                                      fontSize: 10.5,
                                                      color: mutedCol,
                                                    ),
                                                  ),
                                                ),
                                              if (item.note != null &&
                                                  item.note!.trim().isNotEmpty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 1),
                                                  child: Text(
                                                    'Note: ${item.note!.trim()}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: GoogleFonts.inter(
                                                      fontSize: 10.5,
                                                      fontStyle:
                                                          FontStyle.italic,
                                                      color: mutedCol,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          '×${item.formattedQuantity}',
                                          textAlign: TextAlign.center,
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: mutedCol,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Text(
                                          _formatMoney(item.lineTotal),
                                          textAlign: TextAlign.right,
                                          style: GoogleFonts.inter(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: item.isComplimentary
                                                ? mutedCol
                                                : textCol,
                                            decoration: item.isComplimentary
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),

                          // Totals footer
                          Divider(height: 1, thickness: 1, color: borderCol),
                          Container(
                            color: cardBg,
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                            child: Column(
                              children: [
                                _SummaryRow(
                                  label: 'Subtotal',
                                  value: _formatMoney(widget.subtotal),
                                  labelColor: mutedCol,
                                  valueColor: textCol,
                                ),
                                if (widget.promotionDiscountAmount > 0) ...[
                                  const SizedBox(height: 6),
                                  _SummaryRow(
                                    label: widget.promoLabel != null &&
                                            widget.promoLabel!.trim().isNotEmpty
                                        ? 'Promo (${widget.promoLabel!.trim()})'
                                        : 'Promo Discount',
                                    value:
                                        '-${_formatMoney(widget.promotionDiscountAmount)}',
                                    labelColor: emeraldText,
                                    valueColor: emeraldText,
                                  ),
                                ],
                                if (widget.manualDiscountAmount > 0) ...[
                                  const SizedBox(height: 6),
                                  _SummaryRow(
                                    label: widget.manualDiscountPercent !=
                                                null &&
                                            widget.manualDiscountPercent! > 0
                                        ? 'Discount (${_formatPercent(widget.manualDiscountPercent!)}%)'
                                        : 'Discount',
                                    value:
                                        '-${_formatMoney(widget.manualDiscountAmount)}',
                                    labelColor: emeraldText,
                                    valueColor: emeraldText,
                                  ),
                                ],
                                if (widget.loyaltyDiscountAmount > 0) ...[
                                  const SizedBox(height: 6),
                                  _SummaryRow(
                                    leadingIcon: Icon(
                                      LucideIcons.star,
                                      size: 12,
                                      color: amberText,
                                    ),
                                    label: 'Loyalty Points',
                                    value:
                                        '-${_formatMoney(widget.loyaltyDiscountAmount)}',
                                    labelColor: amberText,
                                    valueColor: amberText,
                                  ),
                                ],
                                if (widget.gstAmount > 0) ...[
                                  const SizedBox(height: 6),
                                  _SummaryRow(
                                    label: widget.gstLabel,
                                    value: _formatMoney(widget.gstAmount),
                                    labelColor: mutedCol,
                                    valueColor: textCol,
                                  ),
                                ],
                                if (widget.tipAmount > 0) ...[
                                  const SizedBox(height: 6),
                                  _SummaryRow(
                                    label: 'Tip / Gratuity',
                                    value: _formatMoney(widget.tipAmount),
                                    labelColor: mutedCol,
                                    valueColor: textCol,
                                  ),
                                ],
                                if (widget.roundOffAmount.abs() >= 0.005) ...[
                                  const SizedBox(height: 6),
                                  _SummaryRow(
                                    label: 'Round-off',
                                    value: _formatSignedMoney(
                                      widget.roundOffAmount,
                                    ),
                                    labelColor: mutedCol,
                                    valueColor: mutedCol,
                                  ),
                                ],
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: borderCol,
                                  ),
                                ),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Total Due',
                                      style: GoogleFonts.poppins(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: textCol,
                                      ),
                                    ),
                                    Text(
                                      _formatMoney(widget.total),
                                      style: GoogleFonts.poppins(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: textCol,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Side-by-side Mobile Number & Customer Name
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _LabeledInput(
                            label: 'Mobile Number',
                            icon: LucideIcons.phone,
                            iconColor: AppColors.available,
                            controller: _mobileController,
                            hintText: '10-digit number',
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(13),
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9+\-\s]'),
                              ),
                            ],
                            suffixIcon: _hasValidPhone
                                ? const Icon(
                                    LucideIcons.checkCircle2,
                                    size: 16,
                                    color: AppColors.available,
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _LabeledInput(
                            label: 'Customer Name',
                            icon: LucideIcons.user,
                            iconColor: AppColors.primary,
                            controller: _nameController,
                            hintText: 'e.g. Rahul Sharma',
                            textCapitalization: TextCapitalization.words,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Action row: Print Bill | Send WhatsApp
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              onPressed: widget.isPrinting
                                  ? null
                                  : widget.onPrint,
                              icon: widget.isPrinting
                                  ? SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: mutedCol,
                                      ),
                                    )
                                  : Icon(
                                      LucideIcons.printer,
                                      size: 16,
                                      color: textCol,
                                    ),
                              label: Text(
                                widget.isPrinting ? 'Printing…' : 'Print Bill',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: textCol,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: isDark
                                    ? const Color(0xFF162032)
                                    : Colors.white,
                                side: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF475569)
                                      : const Color(0xFFCBD5E1),
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              onPressed: (_hasValidPhone &&
                                      !_isSendingWA &&
                                      widget.onSendWhatsApp != null)
                                  ? _handleSendWhatsApp
                                  : null,
                              icon: _isSendingWA
                                  ? SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: emeraldText,
                                      ),
                                    )
                                  : Icon(
                                      LucideIcons.messageSquare,
                                      size: 16,
                                      color: (_hasValidPhone &&
                                              widget.onSendWhatsApp != null)
                                          ? emeraldText
                                          : emeraldText.withValues(alpha: 0.45),
                                    ),
                              label: Text(
                                _isSendingWA ? 'Sending…' : 'Send WhatsApp',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: (_hasValidPhone &&
                                          widget.onSendWhatsApp != null)
                                      ? emeraldText
                                      : emeraldText.withValues(alpha: 0.45),
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: isDark
                                    ? const Color(0xFF064E3B)
                                        .withValues(alpha: 0.22)
                                    : const Color(0xFFECFDF5),
                                disabledBackgroundColor: isDark
                                    ? const Color(0xFF064E3B)
                                        .withValues(alpha: 0.1)
                                    : const Color(0xFFECFDF5)
                                        .withValues(alpha: 0.55),
                                side: BorderSide(
                                  color: (_hasValidPhone &&
                                          widget.onSendWhatsApp != null)
                                      ? emeraldBorder
                                      : emeraldBorder.withValues(alpha: 0.45),
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    if (!_hasValidPhone) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Enter mobile number to enable WhatsApp bill',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: mutedCol,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // CTA Footer
            Divider(height: 1, thickness: 1, color: borderCol),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                isWide ? 18 : (bottomSafePad > 0 ? bottomSafePad + 10 : 18),
              ),
              child: SizedBox(
                height: 48,
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: widget.onProceedToPayment == null
                      ? null
                      : _handleProceed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navyButtonColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: isDark
                          ? const BorderSide(
                              color: Color(0xFF334155),
                              width: 1,
                            )
                          : BorderSide.none,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Choose Payment Method',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        LucideIcons.arrowRight,
                        size: 18,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatPercent(double pct) {
    if (pct == pct.roundToDouble()) return pct.toInt().toString();
    return pct.toStringAsFixed(1);
  }
}

class _SummaryRow extends StatelessWidget {
  final Widget? leadingIcon;
  final String label;
  final String value;
  final Color labelColor;
  final Color valueColor;

  const _SummaryRow({
    this.leadingIcon,
    required this.label,
    required this.value,
    required this.labelColor,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (leadingIcon != null) ...[
          leadingIcon!,
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: labelColor,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}

class _LabeledInput extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color iconColor;
  final TextEditingController controller;
  final String hintText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  final Widget? suffixIcon;

  const _LabeledInput({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.controller,
    required this.hintText,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
    this.suffixIcon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textCol = isDark ? AppColors.textDark : AppColors.textLight;
    final mutedCol = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final borderCol = isDark ? AppColors.borderDark : AppColors.borderLight;
    final fillCol = isDark ? const Color(0xFF0F172A) : Colors.white;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13.5, color: iconColor),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: textCol,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 40,
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            textCapitalization: textCapitalization,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: textCol,
            ),
            decoration: InputDecoration(
              hintText: hintText,
              hintStyle: GoogleFonts.inter(
                fontSize: 12.5,
                color: mutedCol.withValues(alpha: 0.75),
              ),
              filled: true,
              fillColor: fillCol,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 11,
                vertical: 10,
              ),
              suffixIcon: suffixIcon != null
                  ? Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: suffixIcon,
                    )
                  : null,
              suffixIconConstraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 28,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: borderCol),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: borderCol),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.4,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
