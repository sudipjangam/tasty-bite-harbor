import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/services/whatsapp_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart'
    show GstRegistrationMode, getDocumentTitle, isMeaningfulGstin;
import '../bloc/cart_bloc.dart';
import '../data/qsr_order_checkout_service.dart';
import '../models/pos_models.dart';
import 'payment_dialog.dart';
import 'widgets/qsr_bill_preview_dialog.dart';
import 'widgets/qsr_custom_item_dialog.dart';
import 'widgets/qsr_order_cart_item_tile.dart';

/// QSR POS Cart Drawer / Order Bottom Sheet matching Web `QSRCartBottomSheet` (Image 5).
///
/// Flow: CartDrawer -> Send to Kitchen (`QsrOrderCheckoutService.sendToKitchen`,
/// writes BOTH `orders` + `kitchen_orders`, never deducts inventory) OR
/// Proceed to Payment -> `QsrBillPreviewDialog` (Image 6) -> `PaymentDialog`.
class CartDrawer extends StatefulWidget {
  final VoidCallback? onClose;
  final bool isBottomSheet;
  final VoidCallback? onShiftTable;
  final VoidCallback? onAddMoreItems;
  final ValueChanged<String>? onOrderModeChanged;
  final String? existingOrderId;
  final String? existingKitchenOrderId;
  final String? tableId;

  static String? lastCreatedKitchenOrderId;
  static String? lastCreatedOrderId;

  const CartDrawer({
    super.key,
    this.onClose,
    this.isBottomSheet = false,
    this.onShiftTable,
    this.onAddMoreItems,
    this.onOrderModeChanged,
    this.existingOrderId,
    this.existingKitchenOrderId,
    this.tableId,
  });

  static Future<void> showAsBottomSheet(
    BuildContext context, {
    CartBloc? cartBloc,
    VoidCallback? onShiftTable,
    VoidCallback? onAddMoreItems,
    ValueChanged<String>? onOrderModeChanged,
    String? existingOrderId,
    String? existingKitchenOrderId,
    String? tableId,
  }) {
    final bloc = cartBloc ?? context.read<CartBloc>();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => BlocProvider.value(
        value: bloc,
        child: FractionallySizedBox(
          heightFactor: 0.90,
          child: CartDrawer(
            isBottomSheet: true,
            onShiftTable: onShiftTable,
            onAddMoreItems: onAddMoreItems,
            onOrderModeChanged: onOrderModeChanged,
            existingOrderId: existingOrderId,
            existingKitchenOrderId: existingKitchenOrderId,
            tableId: tableId,
          ),
        ),
      ),
    );
  }

  @override
  State<CartDrawer> createState() => _CartDrawerState();
}

class _CartDrawerState extends State<CartDrawer> {
  final _checkoutService = QsrOrderCheckoutService();
  final _phoneController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneFocus = FocusNode();
  final _nameFocus = FocusNode();

  String _orderMode = 'dine_in';
  String? _activeOrderId;
  String? _activeKitchenOrderId;
  bool _isSendingToKitchen = false;
  bool _modeOverriddenByUser = false;
  CartBloc? _cartBloc;

  void _syncGstConfigFromAccess() {
    if (!mounted) return;
    final bloc = _cartBloc;
    if (bloc == null) return;
    final access = AccessController();
    bloc.syncGstConfig(
      gstRate: access.effectiveGstPercent,
      isTaxInclusive: access.pricesIncludeTax,
      registrationType: access.gstRegistrationType,
    );
  }

  @override
  void initState() {
    super.initState();
    _activeOrderId = widget.existingOrderId ?? CartDrawer.lastCreatedOrderId;
    _activeKitchenOrderId =
        widget.existingKitchenOrderId ?? CartDrawer.lastCreatedKitchenOrderId;

    _cartBloc = context.read<CartBloc>();
    _syncGstConfigFromAccess();
    AccessController().addListener(_syncGstConfigFromAccess);

    final state = _cartBloc!.state;
    _phoneController.text = state.customerPhone;
    _nameController.text = state.customerName;
    _orderMode = _inferOrderMode(state.customerOrTable);
  }

  @override
  void didUpdateWidget(covariant CartDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.existingOrderId != oldWidget.existingOrderId &&
        widget.existingOrderId != null) {
      _activeOrderId = widget.existingOrderId;
    }
    if (widget.existingKitchenOrderId != oldWidget.existingKitchenOrderId &&
        widget.existingKitchenOrderId != null) {
      _activeKitchenOrderId = widget.existingKitchenOrderId;
    }
  }

  @override
  void dispose() {
    AccessController().removeListener(_syncGstConfigFromAccess);
    _phoneController.dispose();
    _nameController.dispose();
    _phoneFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  static String _inferOrderMode(String customerOrTable) {
    final norm = customerOrTable.trim().toLowerCase();
    if (norm == 'takeaway' || norm == 'take-away' || norm == 'take_away') {
      return 'takeaway';
    }
    if (norm == 'delivery') return 'delivery';
    if (norm == 'nc' ||
        norm == 'n-c' ||
        norm == 'non-chargeable' ||
        norm == 'non_chargeable') {
      return 'nc';
    }
    return 'dine_in';
  }

  static String _modeDisplayLabel(String mode) {
    return switch (mode) {
      'takeaway' => 'Takeaway',
      'delivery' => 'Delivery',
      'nc' => 'N-C',
      _ => 'Dine In',
    };
  }

  static IconData _modeIcon(String mode) {
    return switch (mode) {
      'takeaway' => LucideIcons.shoppingBag,
      'delivery' => LucideIcons.truck,
      'nc' => LucideIcons.gift,
      _ => LucideIcons.utensils,
    };
  }

  static String _shortTableChip(String customerOrTable, String mode) {
    final raw = customerOrTable.trim();
    if (raw.isEmpty) {
      return switch (mode) {
        'takeaway' => 'Takeaway',
        'delivery' => 'Delivery',
        'nc' => 'N-C',
        _ => 'Assign Table',
      };
    }
    return raw.replaceFirst(RegExp(r'^table\s+', caseSensitive: false), '');
  }

  static String _formatMoney(double value) {
    final absVal = value.abs();
    final str = absVal == absVal.roundToDouble()
        ? absVal.toInt().toString()
        : absVal.toStringAsFixed(2);
    return value < 0 ? '-₹$str' : '₹$str';
  }

  void _syncControllersFromState(CartState state) {
    if (!_phoneFocus.hasFocus && _phoneController.text != state.customerPhone) {
      _phoneController.text = state.customerPhone;
    }
    if (!_nameFocus.hasFocus && _nameController.text != state.customerName) {
      _nameController.text = state.customerName;
    }
    if (!_modeOverriddenByUser) {
      final inferred = _inferOrderMode(state.customerOrTable);
      if (inferred != _orderMode) {
        _orderMode = inferred;
      }
    }
  }

  void _selectOrderMode(String nextMode, CartBloc bloc, CartState state) {
    final norm = QsrOrderCheckoutService.normalizeKitchenOrderType(nextMode);
    setState(() {
      _orderMode = norm;
      _modeOverriddenByUser = true;
    });
    if (norm == 'takeaway') {
      bloc.setCustomerOrTable('Takeaway');
    } else if (norm == 'delivery') {
      bloc.setCustomerOrTable('Delivery');
    } else if (norm == 'nc') {
      bloc.setCustomerOrTable('NC');
    } else {
      final prev = state.customerOrTable.trim().toLowerCase();
      if (prev == 'takeaway' || prev == 'delivery' || prev == 'nc') {
        bloc.setCustomerOrTable('');
      }
    }
    widget.onOrderModeChanged?.call(norm);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final textCol = isDark ? AppColors.textDark : const Color(0xFF0F172A);
    final mutedCol = isDark ? AppColors.textMutedDark : const Color(0xFF64748B);
    final borderCol = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return BlocBuilder<CartBloc, CartState>(
      builder: (context, state) {
        final bloc = context.read<CartBloc>();
        _syncControllersFromState(state);

        return Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: widget.isBottomSheet
                ? const BorderRadius.vertical(top: Radius.circular(24))
                : null,
            border: widget.isBottomSheet
                ? null
                : Border(left: BorderSide(color: borderCol, width: 1)),
            boxShadow: widget.isBottomSheet
                ? const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 18,
                      offset: Offset(0, -4),
                    ),
                  ]
                : null,
          ),
          child: SafeArea(
            top: !widget.isBottomSheet,
            bottom: false,
            child: Column(
              children: [
                // 1. Drag handle
                if (widget.isBottomSheet)
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      margin: const EdgeInsets.only(top: 10, bottom: 2),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.22)
                            : const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),

                // 2. Header: Order (N items) | Clear | ×
                _buildHeader(context, state, bloc, isDark, textCol),

                // 3. Dark navy MODE bar with Shift + Table chip
                _buildModeBar(context, state, bloc, isDark),

                // 4. Side-by-side Mobile & Customer Name inputs
                _buildCustomerInputs(state, bloc, isDark, textCol, mutedCol, borderCol),

                Divider(color: borderCol, height: 1),

                // 5. Items List + Dashed "+ Add More Items" bar
                Expanded(
                  child: state.items.isEmpty
                      ? _buildEmptyCart(context, bloc, isDark, textCol, mutedCol)
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                          itemCount: state.items.length + 1,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            if (index == state.items.length) {
                              return _buildAddMoreBar(
                                context,
                                bloc,
                                isDark,
                              );
                            }
                            final item = state.items[index];
                            return QsrOrderCartItemTile(
                              item: item,
                              onIncrement: () => bloc.updateQuantity(
                                item.id,
                                item.quantity + 1,
                              ),
                              onDecrement: () => bloc.updateQuantity(
                                item.id,
                                item.quantity - 1,
                              ),
                              onRemove: () => bloc.removeItem(item.id),
                              onToggleHalf: () => bloc.toggleHalf(item.id),
                              onToggleComplimentary: () =>
                                  bloc.toggleComplimentary(item.id),
                              onCyclePriority: () =>
                                  bloc.cyclePriority(item.id),
                              onEditItem: (customPrice, notes) {
                                bloc.updateItemCustomPrice(
                                  item.id,
                                  customPrice,
                                );
                                bloc.updateNotes(item.id, notes);
                              },
                            );
                          },
                        ),
                ),

                // 6. Docked Footer (NC reason + Total + Action Buttons)
                if (state.items.isNotEmpty) ...[
                  if (_orderMode == 'nc')
                    _buildNcReasonBar(state, bloc, isDark, borderCol),
                  _buildDockedFooter(
                    context,
                    state,
                    bloc,
                    isDark,
                    cardBg,
                    textCol,
                    mutedCol,
                    borderCol,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    CartState state,
    CartBloc bloc,
    bool isDark,
    Color textCol,
  ) {
    final count = state.totalQuantity;
    final itemsWord = count == 1 ? 'item' : 'items';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: RichText(
              text: TextSpan(
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: textCol,
                ),
                children: [
                  const TextSpan(text: 'Order '),
                  TextSpan(
                    text: '($count $itemsWord)',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? AppColors.textMutedDark
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (state.items.isNotEmpty)
            TextButton(
              onPressed: () => _confirmClearCart(context, bloc),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFE11D48),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Clear',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          const SizedBox(width: 2),
          if (widget.isBottomSheet || widget.onClose != null)
            IconButton(
              icon: Icon(
                LucideIcons.x,
                size: 20,
                color: isDark
                    ? AppColors.textMutedDark
                    : const Color(0xFF475569),
              ),
              onPressed: widget.onClose ?? () => Navigator.of(context).pop(),
              visualDensity: VisualDensity.compact,
              tooltip: 'Close',
            ),
        ],
      ),
    );
  }

  Widget _buildModeBar(
    BuildContext context,
    CartState state,
    CartBloc bloc,
    bool isDark,
  ) {
    final tableChipText = _shortTableChip(state.customerOrTable, _orderMode);
    final showShift = widget.onShiftTable != null && _orderMode == 'dine_in';

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.16),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          // Mode dropdown selector
          PopupMenuButton<String>(
            tooltip: 'Switch Order Mode',
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (mode) => _selectOrderMode(mode, bloc, state),
            itemBuilder: (ctx) => [
              _modeMenuItem('dine_in', 'Dine In', LucideIcons.utensils),
              _modeMenuItem('takeaway', 'Takeaway', LucideIcons.shoppingBag),
              _modeMenuItem('delivery', 'Delivery', LucideIcons.truck),
              _modeMenuItem('nc', 'N-C (Non-Chargeable)', LucideIcons.gift),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _modeIcon(_orderMode),
                    size: 14,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'MODE',
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: Colors.white.withValues(alpha: 0.6),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _modeDisplayLabel(_orderMode),
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          LucideIcons.chevronDown,
                          size: 13,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          const Spacer(),

          // Shift button
          if (showShift) ...[
            Material(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: widget.onShiftTable,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.9,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.arrowLeftRight,
                        size: 12.5,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Shift',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],

          // Clickable Table / Customer chip
          Flexible(
            child: Material(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: () => _showEditCustomerDialog(context, state, bloc),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.9,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          tableChipText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 13,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _modeMenuItem(
    String value,
    String label,
    IconData icon,
  ) {
    final isActive = _orderMode == value;
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(
            icon,
            size: 16,
            color: isActive ? AppColors.primary : const Color(0xFF64748B),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? AppColors.primary : null,
              ),
            ),
          ),
          if (isActive)
            const Icon(LucideIcons.check, size: 15, color: AppColors.primary),
        ],
      ),
    );
  }

  Widget _buildCustomerInputs(
    CartState state,
    CartBloc bloc,
    bool isDark,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final fillCol = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 38,
              child: TextField(
                controller: _phoneController,
                focusNode: _phoneFocus,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(12),
                ],
                onChanged: (val) => bloc.updateCustomer(phone: val.trim()),
                style: GoogleFonts.inter(fontSize: 12.5, color: textCol),
                decoration: InputDecoration(
                  hintText: 'Mobile',
                  hintStyle: GoogleFonts.inter(fontSize: 12, color: mutedCol),
                  prefixIcon: Icon(
                    LucideIcons.phone,
                    size: 14,
                    color: _phoneController.text.length >= 10
                        ? const Color(0xFF10B981)
                        : mutedCol,
                  ),
                  filled: true,
                  fillColor: fillCol,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 9,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: borderCol),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.3,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 38,
              child: TextField(
                controller: _nameController,
                focusNode: _nameFocus,
                textCapitalization: TextCapitalization.words,
                onChanged: (val) => bloc.updateCustomer(name: val),
                style: GoogleFonts.inter(fontSize: 12.5, color: textCol),
                decoration: InputDecoration(
                  hintText: 'Customer Name',
                  hintStyle: GoogleFonts.inter(fontSize: 12, color: mutedCol),
                  prefixIcon: Icon(
                    LucideIcons.user,
                    size: 14,
                    color: mutedCol,
                  ),
                  filled: true,
                  fillColor: fillCol,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 9,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: borderCol),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.3,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCart(
    BuildContext context,
    CartBloc bloc,
    bool isDark,
    Color textCol,
    Color mutedCol,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : const Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.shoppingBag,
                size: 40,
                color: mutedCol.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Your Cart is Empty',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: textCol,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap menu items to add or create a custom item',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 12.5, color: mutedCol),
            ),
            const SizedBox(height: 16),
            _buildAddMoreBar(context, bloc, isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildAddMoreBar(
    BuildContext context,
    CartBloc bloc,
    bool isDark,
  ) {
    final accentCol = isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5);
    final bgCol = isDark
        ? const Color(0xFF312E81).withValues(alpha: 0.25)
        : const Color(0xFFEEF2FF).withValues(alpha: 0.65);

    return CustomPaint(
      painter: _DashedRoundedRectPainter(
        color: accentCol.withValues(alpha: 0.45),
        radius: 12,
        strokeWidth: 1.2,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bgCol,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () {
                  if (widget.onAddMoreItems != null) {
                    widget.onAddMoreItems!.call();
                  } else if (widget.isBottomSheet) {
                    Navigator.of(context).pop();
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.plus, size: 15, color: accentCol),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Add More Items',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: accentCol,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: () => _openCustomItemDialog(context, bloc),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: accentCol.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.packagePlus, size: 13.5, color: accentCol),
                      const SizedBox(width: 5),
                      Text(
                        'Custom Item',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: accentCol,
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
    );
  }

  Widget _buildNcReasonBar(
    CartState state,
    CartBloc bloc,
    bool isDark,
    Color borderCol,
  ) {
    final bg = isDark ? const Color(0xFF431407) : const Color(0xFFFFF7ED);
    final fg = isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C);
    final currentReason = state.ncReason;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(
            color: const Color(0xFFF97316).withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.gift, size: 15, color: fg),
          const SizedBox(width: 7),
          Text(
            'NC Reason:',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFF97316).withValues(alpha: 0.4),
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: ncReasons.any((r) => r.value == currentReason)
                      ? currentReason
                      : null,
                  hint: Text(
                    'Select reason',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: isDark
                          ? AppColors.textMutedDark
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                  isExpanded: true,
                  isDense: true,
                  icon: Icon(LucideIcons.chevronDown, size: 15, color: fg),
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.textDark : const Color(0xFF0F172A),
                  ),
                  items: ncReasons
                      .map(
                        (opt) => DropdownMenuItem<String>(
                          value: opt.value,
                          child: Text(opt.label),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => bloc.setNcReason(val),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDockedFooter(
    BuildContext context,
    CartState state,
    CartBloc bloc,
    bool isDark,
    Color cardBg,
    Color textCol,
    Color mutedCol,
    Color borderCol,
  ) {
    final isNc = _orderMode == 'nc';
    final effectiveTotal = isNc ? 0.0 : state.grandTotal;
    final bottomPad = widget.isBottomSheet
        ? MediaQuery.of(context).padding.bottom + 14
        : 14.0;

    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, bottomPad),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(top: BorderSide(color: borderCol, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Total row
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                'Total:',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: mutedCol,
                ),
              ),
              const SizedBox(width: 8),
              if (!isNc &&
                  (state.discountAmount > 0 ||
                      state.gstAmount > 0 ||
                      state.tipAmount > 0))
                Expanded(
                  child: Text(
                    _buildCompactBreakdown(state),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      color: mutedCol,
                    ),
                  ),
                )
              else
                const Spacer(),
              if (isNc) ...[
                Text(
                  _formatMoney(state.grandTotal),
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    color: mutedCol,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '₹0 · NC',
                  style: GoogleFonts.poppins(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFD97706),
                  ),
                ),
              ] else
                Text(
                  _formatMoney(effectiveTotal),
                  style: GoogleFonts.poppins(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: textCol,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Row 1: Send to Kitchen (orange gradient) | Hold Order (amber outline)
          Row(
            children: [
              Expanded(
                child: _buildGradientButton(
                  colors: const [Color(0xFFF97316), Color(0xFFEA580C)],
                  onTap: (_isSendingToKitchen || state.items.isEmpty)
                      ? null
                      : () => _sendToKitchen(context, state),
                  icon: _isSendingToKitchen
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          LucideIcons.flame,
                          size: 16,
                          color: Colors.white,
                        ),
                  label: _isSendingToKitchen
                      ? 'Sending...'
                      : 'Send to Kitchen',
                  verticalPadding: 12,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: state.items.isEmpty
                      ? null
                      : () {
                          bloc.holdOrder();
                          _clearActiveOrderIds();
                          if (widget.isBottomSheet) {
                            Navigator.of(context).pop();
                          }
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content:
                                  Text('Order parked in Held Orders tab!'),
                              backgroundColor: AppColors.occupied,
                            ),
                          );
                        },
                  icon: const Icon(LucideIcons.pauseCircle, size: 15.5),
                  label: Text(
                    'Hold Order',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD97706),
                    side: const BorderSide(
                      color: Color(0xFFF59E0B),
                      width: 1.5,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),

          // Row 2: Full-width emerald Proceed to Payment -> opens QsrBillPreviewDialog FIRST
          SizedBox(
            width: double.infinity,
            child: _buildGradientButton(
              colors: const [Color(0xFF10B981), Color(0xFF059669)],
              onTap: state.items.isEmpty
                  ? null
                  : () => _openBillPreviewThenPayment(context, state, bloc),
              icon: const Icon(
                LucideIcons.creditCard,
                size: 17,
                color: Colors.white,
              ),
              label: 'Proceed to Payment',
              verticalPadding: 14,
              fontSize: 14.5,
            ),
          ),
        ],
      ),
    );
  }

  String _buildCompactBreakdown(CartState state) {
    final parts = <String>[];
    if (state.discountAmount > 0) {
      parts.add('Disc -${_formatMoney(state.discountAmount)}');
    }
    if (state.gstRegistrationType == 'regular' && state.gstAmount > 0) {
      parts.add('GST ${_formatMoney(state.gstAmount)}');
    }
    if (state.tipAmount > 0) {
      parts.add('Tip +${_formatMoney(state.tipAmount)}');
    }
    return parts.join(' · ');
  }

  Widget _buildGradientButton({
    required List<Color> colors,
    required VoidCallback? onTap,
    required Widget icon,
    required String label,
    required double verticalPadding,
    required double fontSize,
  }) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(11),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: colors.last.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: verticalPadding,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: fontSize,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _clearActiveOrderIds() {
    _activeOrderId = null;
    _activeKitchenOrderId = null;
    CartDrawer.lastCreatedOrderId = null;
    CartDrawer.lastCreatedKitchenOrderId = null;
  }

  Future<void> _openCustomItemDialog(
    BuildContext context,
    CartBloc bloc,
  ) async {
    await QsrCustomItemDialog.show(
      context,
      onAddItem: (data) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        bloc.addItem(
          CartItem(
            id: 'custom_${ts}_${data.name.hashCode}',
            menuItemId: 'custom_$ts',
            name: data.name,
            price: data.price,
            quantity: data.quantity,
            notes: data.note,
            isCustom: true,
          ),
        );
      },
    );
  }

  Future<void> _sendToKitchen(BuildContext context, CartState state) async {
    if (state.items.isEmpty || _isSendingToKitchen) return;

    final messenger = ScaffoldMessenger.of(context);
    final access = AccessController();
    final rid = access.restaurantId;
    if (rid == null || rid.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No active restaurant selected'),
          backgroundColor: AppColors.destructive,
        ),
      );
      return;
    }

    setState(() => _isSendingToKitchen = true);
    try {
      final result = await _checkoutService.sendToKitchen(
        restaurantId: rid,
        items: state.items,
        orderMode: _orderMode,
        tableId: widget.tableId ?? state.tableId,
        tableName: state.customerOrTable,
        customerName: state.customerName,
        customerPhone: state.customerPhone,
        serverName: access.serverName,
        ncReason: _orderMode == 'nc' ? state.ncReason : null,
        existingOrderId: _activeOrderId,
        existingKitchenOrderId: _activeKitchenOrderId,
        subtotal: state.subtotal,
        discountAmount: state.discountAmount,
        taxAmount: state.gstAmount,
        total: _orderMode == 'nc' ? 0.0 : state.grandTotal,
        printKot: true,
        onKotPrintResult: (ok) {
          if (!mounted || ok) return;
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Order sent to Kitchen — KOT printer offline'),
                backgroundColor: Color(0xFFEAB308),
                duration: Duration(seconds: 2),
              ),
            );
        },
      );

      if (!mounted) return;

      if (result.orderId != null && result.orderId!.isNotEmpty) {
        _activeOrderId = result.orderId;
        CartDrawer.lastCreatedOrderId = result.orderId;
      }
      if (result.kitchenOrderId != null && result.kitchenOrderId!.isNotEmpty) {
        _activeKitchenOrderId = result.kitchenOrderId;
        CartDrawer.lastCreatedKitchenOrderId = result.kitchenOrderId;
      }

      if (result.nothingNew) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Nothing new to send to kitchen'),
            backgroundColor: AppColors.occupied,
            duration: Duration(seconds: 2),
          ),
        );
      } else if (!result.success) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(result.error ?? 'Failed to send order to kitchen'),
            backgroundColor: AppColors.destructive,
            duration: const Duration(seconds: 2),
          ),
        );
      } else if (result.queuedOffline) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.kotPrintQueued
                  ? 'Order queued offline — sending KOT to printer...'
                  : 'Order queued offline (will sync when online) ✓',
            ),
            backgroundColor: const Color(0xFFD97706),
            duration: const Duration(seconds: 2),
          ),
        );
      } else if (result.kotPrinted || result.kotPrintQueued) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.isAddition
                  ? 'Addition sent to Kitchen! (Round #${result.roundNumber}) ✓'
                  : (result.kotPrinted
                      ? 'Order sent to Kitchen! KOT printed ✓'
                      : 'Order sent to Kitchen! Printing KOT...'),
            ),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.isAddition
                  ? 'Addition sent to Kitchen (printer offline) ✓'
                  : 'Order sent to Kitchen (printer offline) ✓',
            ),
            backgroundColor: const Color(0xFFEAB308),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to send to kitchen: $e'),
          backgroundColor: AppColors.destructive,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSendingToKitchen = false);
      }
    }
  }

  Future<void> _openBillPreviewThenPayment(
    BuildContext context,
    CartState state,
    CartBloc bloc,
  ) async {
    final access = AccessController();
    final isNc = _orderMode == 'nc';
    final restaurantName = access.restaurantName ?? 'SwadeshiPOS';
    final snapshotAddress = access.restaurantAddress;
    final snapshotPhone = access.restaurantPhone;
    final snapshotServerName = access.serverName;
    final snapshotUpiVpa = access.restaurantUpiVpa;
    final snapshotRestaurantGstin = access.restaurantGstin;
    final snapshotGstRegistrationType = state.gstRegistrationType;
    final snapshotGstRate = state.gstRate;
    final snapshotIsTaxInclusive = state.isTaxInclusive;
    final tableLabel = state.customerOrTable.trim().isNotEmpty
        ? state.customerOrTable.trim()
        : _modeDisplayLabel(_orderMode);

    final previewItems = state.items.map((item) {
      final mods = item.selectedModifiers.isNotEmpty
          ? item.selectedModifiers.map((m) => m.name).join(', ')
          : null;
      return BillPreviewLineItem(
        name: item.name,
        quantity: item.quantity.toDouble(),
        unitPrice: item.unitPrice,
        lineTotalOverride: item.isComplimentary ? 0.0 : item.totalPrice,
        isComplimentary: item.isComplimentary,
        modifiersSummary: mods,
        note: item.notes.trim().isNotEmpty ? item.notes.trim() : null,
      );
    }).toList();

    final effectiveTotal = isNc ? 0.0 : state.grandTotal;
    final isRegularGst = snapshotGstRegistrationType == 'regular';
    final effectiveGstAmount = (!isNc && isRegularGst) ? state.gstAmount : 0.0;
    final gstLabel = isRegularGst
        ? (snapshotIsTaxInclusive
            ? 'GST (${snapshotGstRate.toStringAsFixed(snapshotGstRate == snapshotGstRate.roundToDouble() ? 0 : 1)}% incl.)'
            : 'GST (${snapshotGstRate.toStringAsFixed(snapshotGstRate == snapshotGstRate.roundToDouble() ? 0 : 1)}%)')
        : 'GST';

    var proceedToPayment = false;

    await QsrBillPreviewDialog.show<void>(
      context,
      items: previewItems,
      subtotal: state.subtotal,
      total: effectiveTotal,
      restaurantName: restaurantName,
      tableOrCustomer: tableLabel,
      promotionDiscountAmount: isNc ? 0.0 : state.promoDiscountAmount,
      promoLabel: state.promoCode,
      manualDiscountAmount: isNc ? 0.0 : state.manualDiscountAmount,
      manualDiscountPercent:
          state.manualDiscountPct > 0 ? state.manualDiscountPct : null,
      loyaltyDiscountAmount: isNc ? 0.0 : state.loyaltyDiscountAmount,
      gstAmount: effectiveGstAmount,
      gstLabel: gstLabel,
      tipAmount: isNc ? 0.0 : state.tipAmount,
      roundOffAmount: isNc ? 0.0 : state.roundOff,
      initialCustomerMobile: state.customerPhone,
      initialCustomerName: state.customerName,
      closeOnProceed: true,
      onCustomerChanged: (mobile, name) {
        bloc.updateCustomer(phone: mobile.trim(), name: name.trim());
      },
      onPrint: () => _printPreviewBill(
        state,
        tableLabel,
        effectiveTotal,
        restaurantName: restaurantName,
        restaurantAddress: snapshotAddress,
        restaurantPhone: snapshotPhone,
        restaurantGstin: snapshotRestaurantGstin,
        serverName: snapshotServerName,
        upiVpa: snapshotUpiVpa,
        gstRegistrationType: snapshotGstRegistrationType,
        gstRate: snapshotGstRate,
      ),
      onSendWhatsApp: (mobile, name) => _sendPreviewWhatsApp(
        mobile: mobile,
        name: name,
        total: effectiveTotal,
      ),
      onProceedToPayment: () {
        proceedToPayment = true;
      },
    );

    if (!proceedToPayment || !context.mounted) return;

    final latest = bloc.state;
    var paymentCompleted = false;
    await PaymentDialog.show(
      context,
      total: isNc ? 0.0 : latest.grandTotal,
      subtotal: latest.subtotal,
      tax: isNc ? 0.0 : latest.gstAmount,
      discount: isNc ? latest.subtotal : latest.discountAmount,
      items: latest.items,
      customerOrTable: tableLabel,
      restaurantId: access.restaurantId,
      orderMode: _orderMode,
      tableId: widget.tableId ?? latest.tableId,
      tableName: latest.customerOrTable,
      existingOrderId: _activeOrderId,
      existingKitchenOrderId: _activeKitchenOrderId,
      initialCustomerMobile: latest.customerPhone,
      initialCustomerName: latest.customerName,
      initialNcReason: latest.ncReason,
      initialPromoCode: latest.promoCode,
      initialPromoId: latest.promoId,
      initialPromoDiscount: latest.promoDiscount,
      initialManualDiscountPct: latest.manualDiscountPct,
      initialManualDiscountFlat: latest.manualDiscountFlat,
      initialLoyaltyPointsRedeemed: latest.loyaltyPointsRedeemed,
      initialLoyaltyDiscount: latest.loyaltyDiscountRupees,
      initialTipAmount: latest.tipAmount,
      initialNetTotalOverride: latest.netTotalOverride,
      gstPercent:
          latest.gstRegistrationType == 'regular' ? latest.gstRate : 0.0,
      isTaxInclusive: latest.isTaxInclusive,
      gstRegistrationType: latest.gstRegistrationType,
      isAutoRoundOff: latest.isAutoRoundOff,
      initialAutoSendWhatsApp: latest.autoSendWhatsApp,
      onPaymentSuccess: (method, details) async {
        // Avoid double-writing when PaymentDialog already settled via QsrOrderCheckoutService
        if (details['settledByService'] != true) {
          final rid = access.restaurantId;
          if (rid != null && rid.isNotEmpty) {
            await _checkoutService.settleOrder(
              restaurantId: rid,
              items: latest.items,
              paymentMethod: method.name,
              orderMode: _orderMode,
              subtotal: latest.subtotal,
              finalTotal: isNc ? 0.0 : latest.grandTotal,
              discountAmount: latest.discountAmount,
              promoDiscountAmount: latest.promoDiscountAmount,
              manualDiscountAmount: latest.manualDiscountAmount,
              loyaltyDiscountAmount: latest.loyaltyDiscountAmount,
              taxAmount: isNc ? 0.0 : latest.gstAmount,
              gstRate: (!isNc && latest.gstRegistrationType == 'regular')
                  ? latest.gstRate
                  : 0.0,
              gstRegistrationType: latest.gstRegistrationType,
              pricesIncludeTax: latest.isTaxInclusive,
              tipAmount: latest.tipAmount,
              roundOffAmount: latest.roundOff,
              customAdjustmentAmount: latest.customAdjustmentAmount,
              tableId: widget.tableId ?? latest.tableId,
              tableName: latest.customerOrTable,
              customerName: details['customerName']?.toString() ??
                  latest.customerName,
              customerPhone: details['customerMobile']?.toString() ??
                  latest.customerPhone,
              serverName: access.serverName,
              ncReason: latest.ncReason,
              existingOrderId: _activeOrderId,
              existingKitchenOrderId: _activeKitchenOrderId,
              billNumber: details['billNumber']?.toString(),
              splitPayments: details['splitDetails'] is List
                  ? List<Map<String, dynamic>>.from(
                      (details['splitDetails'] as List)
                          .whereType<Map>()
                          .map((e) => Map<String, dynamic>.from(e)),
                    )
                  : null,
              promoId: latest.promoId,
              promoCode: latest.promoCode,
              loyaltyPointsRedeemed: latest.loyaltyPointsRedeemed,
              autoSendWhatsApp: latest.autoSendWhatsApp,
            );
          }
        }

        paymentCompleted = true;
        _clearActiveOrderIds();
        bloc.clearCart();
      },
    );

    if (paymentCompleted && mounted && widget.isBottomSheet) {
      Navigator.of(this.context).maybePop();
    }
  }

  Future<void> _printPreviewBill(
    CartState state,
    String tableLabel,
    double effectiveTotal, {
    required String restaurantName,
    String? restaurantAddress,
    String? restaurantPhone,
    String? restaurantGstin,
    String? serverName,
    String? upiVpa,
    required String gstRegistrationType,
    required double gstRate,
  }) async {
    try {
      final printer = ThermalPrinterService();
      final gstMode = GstRegistrationMode.fromDb(
        gstRegistrationType,
        gstin: restaurantGstin,
      );
      final isRegularGst = gstMode == GstRegistrationMode.regular;
      final bytes = printer.buildReceiptBytes(
        restaurantName: restaurantName,
        restaurantAddress: restaurantAddress,
        restaurantPhone: restaurantPhone,
        restaurantGstin: gstMode != GstRegistrationMode.none &&
                isMeaningfulGstin(restaurantGstin)
            ? restaurantGstin
            : null,
        documentTitle: getDocumentTitle(gstMode),
        gstRegistrationType: gstMode.dbValue,
        gstRate: isRegularGst && gstRate > 0 ? gstRate : null,
        orderNumber: 'PREVIEW',
        tableName: tableLabel,
        customerName:
            state.customerName.isNotEmpty ? state.customerName : null,
        customerMobile:
            state.customerPhone.isNotEmpty ? state.customerPhone : null,
        serverName: serverName,
        upiId: upiVpa,
        items: state.items
            .map(
              (i) => {
                'name': i.name,
                'quantity': i.quantity,
                'price': i.unitPrice,
                'total': i.totalPrice,
                'is_complimentary': i.isComplimentary,
                'notes': i.notes,
              },
            )
            .toList(),
        subtotal: state.subtotal,
        discount: state.discountAmount,
        promoDiscount: state.promoDiscountAmount,
        manualDiscount: state.manualDiscountAmount,
        loyaltyDiscount: state.loyaltyDiscountAmount,
        tax: isRegularGst ? state.gstAmount : 0.0,
        cgst: isRegularGst ? state.cgst : 0.0,
        sgst: isRegularGst ? state.sgst : 0.0,
        tipAmount: state.tipAmount,
        roundOff: state.roundOff,
        customAdjustment: state.customAdjustmentAmount,
        total: effectiveTotal,
      );
      final ok = await printer.printBuffer(bytes: bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Bill sent to printer ✓' : 'Printer not connected',
          ),
          backgroundColor: ok ? const Color(0xFF16A34A) : AppColors.occupied,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Print failed: $e'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
  }

  Future<void> _sendPreviewWhatsApp({
    required String mobile,
    required String name,
    required double total,
  }) async {
    final ok = await WhatsAppBillService.sendOrderBill(
      phone: mobile,
      total: total,
      customerName: name.isNotEmpty ? name : null,
      orderId: _activeOrderId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Bill sent on WhatsApp ✓'
              : 'Could not send WhatsApp bill (check internet/number)',
        ),
        backgroundColor: ok ? const Color(0xFF16A34A) : AppColors.occupied,
      ),
    );
  }

  void _showEditCustomerDialog(
    BuildContext context,
    CartState state,
    CartBloc bloc,
  ) {
    final controller = TextEditingController(text: state.customerOrTable);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Assign Table or Customer',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. Table 5, Walk-in, Rahul Sharma',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final next = controller.text.trim();
              setState(() {
                _modeOverriddenByUser = false;
                _orderMode = _inferOrderMode(next);
              });
              bloc.setCustomerOrTable(next, tableId: state.tableId);
              Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  void _confirmClearCart(BuildContext context, CartBloc bloc) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Clear Order?'),
        content: const Text(
          'Are you sure you want to discard all items in this order?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              _clearActiveOrderIds();
              bloc.clearCart();
              Navigator.of(ctx).pop();
            },
            child: const Text('Clear Order'),
          ),
        ],
      ),
    );
  }
}

/// Lightweight dashed rounded rectangle border painter for the `+ Add More Items` bar.
class _DashedRoundedRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;

  const _DashedRoundedRectPainter({
    required this.color,
    this.radius = 12,
    this.strokeWidth = 1.2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        strokeWidth / 2,
        strokeWidth / 2,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(radius),
    );

    final path = Path()..addRRect(rrect);
    const dashLen = 6.0;
    const gapLen = 4.0;

    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashLen).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
