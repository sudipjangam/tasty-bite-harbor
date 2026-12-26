import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../pos/bloc/cart_bloc.dart';
import '../../pos/data/pos_catalog_repository.dart';
import '../../pos/data/qsr_order_checkout_service.dart';
import '../../pos/models/pos_models.dart';
import '../../pos/presentation/payment_dialog.dart';
import '../../pos/presentation/widgets/modifier_dialog.dart';
import '../../pos/presentation/widgets/qsr_custom_item_dialog.dart';
import '../../pos/presentation/widgets/size_variant_picker_sheet.dart';
import 'daily_summary_sheet.dart';
import 'widgets/qs_active_history_sheets.dart';
import 'widgets/qs_held_orders_sheet.dart';
import 'widgets/qs_order_sheet.dart';
import 'widgets/qs_printer_setup_dialog.dart';

/// Matches web `src/pages/QuickServePOS.tsx` & all 15 mobile screenshots.
/// Reuses `QsrOrderCheckoutService` for inventory deduction, CRM loyalty earn/redeem,
/// promo code validation/usage logging, WhatsApp bill & dual-write to `orders` + `kitchen_orders`.
class QuickServeCounterScreen extends StatefulWidget {
  final List<MenuItem>? initialCatalog;

  const QuickServeCounterScreen({super.key, this.initialCatalog});

  @override
  State<QuickServeCounterScreen> createState() =>
      _QuickServeCounterScreenState();
}

class _QuickServeCounterScreenState extends State<QuickServeCounterScreen> {
  static const _uuid = Uuid();
  final _checkout = QsrOrderCheckoutService();
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  List<MenuItem> _catalog = [];
  bool _loadingCatalog = false;
  String _selectedCategory = 'All';
  bool _showSoldOutOnly = false;

  // Header stats
  int _todayCount = 0;
  double _todayRevenue = 0;

  // Active/History lists
  List<Map<String, dynamic>> _activeOrders = [];
  List<Map<String, dynamic>> _todayHistory = [];

  // Discounts, Loyalty & Coupon
  CustomerLoyaltyProfile? _loyaltyCustomer;
  LoyaltyProgramConfig? _loyaltyProgram;
  int _loyaltyPointsUsed = 0;
  double _loyaltyDiscountAmount = 0;
  double _discountFlat = 0;
  double _discountPct = 0;
  PromoValidationResult? _appliedCoupon;
  bool _couponLoading = false;
  String? _couponError;
  bool _sendingToKitchen = false;
  CartBloc? _localCartBloc;

  CartBloc _resolveCartBloc(BuildContext context) {
    try {
      return BlocProvider.of<CartBloc>(context, listen: false);
    } on FlutterError {
      return _localCartBloc ??= CartBloc();
    } on ProviderNotFoundException {
      return _localCartBloc ??= CartBloc();
    }
  }

  @override
  void initState() {
    super.initState();
    ConnectivityService().wakeRevision.addListener(_onWake);
    if (widget.initialCatalog != null) {
      _catalog = widget.initialCatalog!;
    } else {
      _loadCatalog();
    }
    _refreshStatsAndOrders();
  }

  @override
  void dispose() {
    ConnectivityService().wakeRevision.removeListener(_onWake);
    _localCartBloc?.close();
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  String? get _restaurantId => AccessController().restaurantId;

  String get _restaurantName {
    final n = AccessController().restaurantName?.trim() ?? '';
    return n.isNotEmpty ? n : 'SwadeshiPOS';
  }

  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  bool get _canViewRevenue {
    final a = AccessController();
    return a.isAdmin || a.isSuperAdmin || a.hasPermission('revenue.view');
  }

  void _onWake() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    _refreshStatsAndOrders();
  }

  Future<void> _loadCatalog() async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loadingCatalog = true);
    final items = await PosCatalogRepository.loadCatalog(rid);
    if (!mounted) return;
    setState(() {
      _catalog = items;
      _loadingCatalog = false;
    });
  }

  Future<void> _refreshStatsAndOrders() async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      final results = await Future.wait([
        _checkout.fetchTodayRevenue(rid),
        _checkout.fetchActiveOrders(rid),
        _checkout.fetchPastOrders(rid, dateFilter: 'today'),
      ]);
      if (!mounted) return;
      final rev = results[0] as double;
      final active = results[1] as List<Map<String, dynamic>>;
      final past = results[2] as List<Map<String, dynamic>>;
      setState(() {
        _todayRevenue = rev;
        _activeOrders = active;
        _todayHistory = past;
        _todayCount = past.length;
      });
    } catch (_) {}
  }

  Future<void> _toggleAvailability(MenuItem item, bool available) async {
    setState(() {
      _catalog = _catalog
          .map((m) => m.id == item.id ? m.copyWith(isAvailable: available) : m)
          .toList();
    });
    try {
      await SupabaseConfig.client
          .from('menu_items')
          .update({'is_available': available}).eq('id', item.id);
    } catch (e) {
      _toast('Could not update availability: $e', isError: true);
    }
  }

  Future<void> _restoreAllSoldOut() async {
    final soldOut = _catalog.where((m) => !m.isAvailable).toList();
    if (soldOut.isEmpty) return;
    setState(() {
      _catalog = _catalog.map((m) => m.copyWith(isAvailable: true)).toList();
      _showSoldOutOnly = false;
    });
    try {
      final ids = soldOut.map((m) => m.id).toList();
      await SupabaseConfig.client
          .from('menu_items')
          .update({'is_available': true}).inFilter('id', ids);
      _toast('All ${ids.length} items restored to menu.');
    } catch (e) {
      _toast('Restore failed: $e', isError: true);
    }
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : const Color(0xFF0F172A),
      ),
    );
  }

  void _addItemTap(BuildContext ctx, MenuItem item) {
    if (!item.isAvailable) return;
    if (item.hasVariants) {
      SizeVariantPickerSheet.show(
        ctx,
        item: item,
        currencyFormatter: _currency,
        onSelected: (resolved) => _addResolved(ctx, resolved),
      );
      return;
    }
    _addResolved(ctx, item);
  }

  void _addResolved(BuildContext ctx, MenuItem item) {
    final bloc = _resolveCartBloc(ctx);
    if (item.modifiers.isNotEmpty) {
      ModifierDialog.show(
        ctx,
        item: item,
        onAddToCart: (c) => bloc.add(CartItemAdded(c)),
      );
      return;
    }
    bloc.add(
      CartItemAdded(
        CartItem(
          id: _uuid.v4(),
          menuItemId: item.id,
          name: item.name,
          price: item.price,
          quantity: 1,
        ),
      ),
    );
  }

  void _clearDiscountsAndCustomer(CartBloc bloc) {
    bloc.add(const CartCleared());
    _nameCtrl.clear();
    _phoneCtrl.clear();
    setState(() {
      _loyaltyCustomer = null;
      _loyaltyProgram = null;
      _loyaltyPointsUsed = 0;
      _loyaltyDiscountAmount = 0;
      _discountFlat = 0;
      _discountPct = 0;
      _appliedCoupon = null;
      _couponError = null;
    });
  }

  double _computeSubtotal(List<CartItem> items) =>
      items.fold<double>(0, (s, i) => s + (i.effectiveUnitPrice * i.quantity));

  double _computeManualDiscount(double subtotal) =>
      _discountPct > 0 ? (subtotal * _discountPct) / 100 : _discountFlat;

  double _computeFinalTotal(List<CartItem> items) {
    final sub = _computeSubtotal(items);
    final manual = _computeManualDiscount(sub);
    final promo = _appliedCoupon?.calculatedDiscount ?? 0;
    final after = math.max(0.0, sub - manual - promo);
    return math.max(0.0, after - _loyaltyDiscountAmount);
  }

  Future<void> _applyCoupon(String code, double subtotal) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (code.trim().isEmpty) return;
    setState(() {
      _couponLoading = true;
      _couponError = null;
    });
    final res = await _checkout.validatePromoCode(
      restaurantId: rid,
      code: code.trim(),
      subtotal: subtotal,
    );
    if (!mounted) return;
    setState(() {
      _couponLoading = false;
      if (res.valid) {
        _appliedCoupon = res;
        _couponError = null;
      } else {
        _appliedCoupon = null;
        _couponError = res.error ?? 'Invalid promo code';
      }
    });
  }

  Future<void> _sendToKitchen(BuildContext ctx, CartBloc bloc,
      {bool closeSheet = true}) async {
    final rid = _restaurantId;
    final items = bloc.state.items;
    if (rid == null || rid.isEmpty || items.isEmpty || _sendingToKitchen) return;
    setState(() => _sendingToKitchen = true);
    final navigator = Navigator.of(ctx);
    try {
      final sub = _computeSubtotal(items);
      final total = _computeFinalTotal(items);
      final manual = _computeManualDiscount(sub);
      final promo = _appliedCoupon?.calculatedDiscount ?? 0;
      final res = await _checkout.sendToKitchen(
        restaurantId: rid,
        items: items,
        orderMode: 'takeaway',
        customerName: _nameCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim(),
        subtotal: sub,
        discountAmount: manual + promo + _loyaltyDiscountAmount,
        total: total,
      );
      if (!mounted) return;
      if (res.success) {
        if (closeSheet) navigator.maybePop();
        _clearDiscountsAndCustomer(bloc);
        _toast(
          'Token #${res.orderNumber} sent to kitchen!',
        );
        unawaited(_refreshStatsAndOrders());
      } else {
        _toast(res.error ?? 'Failed to send to kitchen', isError: true);
      }
    } finally {
      if (mounted) setState(() => _sendingToKitchen = false);
    }
  }

  void _openPayment(BuildContext sheetCtx, CartBloc bloc) {
    final rid = _restaurantId;
    final items = bloc.state.items;
    if (rid == null || rid.isEmpty || items.isEmpty) return;

    final sub = _computeSubtotal(items);
    final manual = _computeManualDiscount(sub);
    final promo = _appliedCoupon?.calculatedDiscount ?? 0;
    final total = _computeFinalTotal(items);

    Navigator.of(sheetCtx).pop();
    PaymentDialog.show(
      context,
      total: total,
      subtotal: sub,
      tax: 0,
      discount: manual + promo + _loyaltyDiscountAmount,
      items: items,
      customerOrTable:
          _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Walk-in',
      restaurantId: rid,
      orderMode: 'takeaway',
      initialCustomerName:
          _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : null,
      initialCustomerMobile:
          _phoneCtrl.text.trim().isNotEmpty ? _phoneCtrl.text.trim() : null,
      initialPromoDiscount: promo,
      initialPromoId: _appliedCoupon?.campaignId,
      initialPromoCode: _appliedCoupon?.code,
      initialManualDiscountFlat: _discountPct > 0 ? 0 : _discountFlat,
      initialManualDiscountPct: _discountPct,
      initialLoyaltyPointsRedeemed: _loyaltyPointsUsed,
      initialLoyaltyDiscount: _loyaltyDiscountAmount,
      useCheckoutService: true,
      onPaymentSuccess: (method, details) async {
        _clearDiscountsAndCustomer(bloc);
        _toast('Order settled via ${method.name.toUpperCase()}!');
        unawaited(_refreshStatsAndOrders());
      },
    );
  }

  void _onCustomerResolved(CustomerLoyaltyLookupResult? res) {
    setState(() {
      _loyaltyCustomer = res?.customer;
      _loyaltyProgram = res?.program;
      _loyaltyPointsUsed = 0;
      _loyaltyDiscountAmount = 0;
    });
  }

  void _onRepeatLastOrder(
    CartBloc bloc,
    List<({int quantity, String name, double price})> prevItems,
  ) {
    for (final p in prevItems) {
      bloc.add(
        CartItemAdded(
          CartItem(
            id: _uuid.v4(),
            menuItemId: p.name.toLowerCase(),
            name: p.name,
            price: p.price,
            quantity: p.quantity,
          ),
        ),
      );
    }
    _toast('Repeated ${prevItems.length} item(s) from last order.');
  }

  void _openOrderSheet(BuildContext ctx) {
    final rid = _restaurantId ?? '';
    final bloc = _resolveCartBloc(ctx);
    showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, _) => BlocBuilder<CartBloc, CartState>(
          bloc: bloc,
          builder: (sheetCtx, cartState) => QsOrderSheet(
            restaurantId: rid,
            items: cartState.items,
            nameController: _nameCtrl,
            phoneController: _phoneCtrl,
            checkoutService: _checkout,
            loyaltyCustomer: _loyaltyCustomer,
            loyaltyProgram: _loyaltyProgram,
            loyaltyPointsUsed: _loyaltyPointsUsed,
            loyaltyDiscountAmount: _loyaltyDiscountAmount,
            discountAmount: _discountFlat,
            discountPercentage: _discountPct,
            appliedCoupon: _appliedCoupon,
            couponLoading: _couponLoading,
            couponError: _couponError,
            sendingToKitchen: _sendingToKitchen,
            onCustomerResolved: _onCustomerResolved,
            onRepeatLastOrder: (prevItems) =>
                _onRepeatLastOrder(bloc, prevItems),
            onIncrement: (id) {
              final cur = cartState.items.firstWhere((e) => e.id == id);
              bloc.add(CartItemQuantityUpdated(id, cur.quantity + 1));
            },
            onDecrement: (id) {
              final cur = cartState.items.firstWhere((e) => e.id == id);
              bloc.add(CartItemQuantityUpdated(id, cur.quantity - 1));
            },
            onRemove: (id) => bloc.add(CartItemRemoved(id)),
            onSaveNote: (id, note) => bloc.add(CartItemNotesUpdated(id, note)),
            onCyclePriority: (id, prio) => bloc.add(CartItemPriorityCycled(id)),
            onAddCustom: () {
              QsrCustomItemDialog.show(
                sheetCtx,
                onAddItem: (custom) {
                  bloc.add(
                    CartItemAdded(
                      CartItem(
                        id: _uuid.v4(),
                        menuItemId: 'custom_${_uuid.v4()}',
                        name: custom.name,
                        price: custom.price,
                        quantity: custom.quantity,
                        notes: custom.note,
                        isCustom: true,
                      ),
                    ),
                  );
                },
              );
            },
            onClear: () {
              _clearDiscountsAndCustomer(bloc);
              Navigator.of(sheetCtx).pop();
            },
            onDiscountChange: (flat, pct) => setState(() {
              _discountFlat = flat;
              _discountPct = pct;
            }),
            onLoyaltyChange: (pts, disc) => setState(() {
              _loyaltyPointsUsed = pts;
              _loyaltyDiscountAmount = disc;
            }),
            onApplyCoupon: (code) =>
                _applyCoupon(code, _computeSubtotal(cartState.items)),
            onRemoveCoupon: () => setState(() {
              _appliedCoupon = null;
              _couponError = null;
            }),
            onHold: () {
              bloc.add(
                CartOrderHeld(
                  customerOrTable: _nameCtrl.text.trim().isNotEmpty
                      ? _nameCtrl.text.trim()
                      : 'Walk-in Customer',
                ),
              );
              _clearDiscountsAndCustomer(bloc);
              Navigator.of(sheetCtx).pop();
              _toast('Order Held — tap Held to resume.');
            },
            onSendToKitchen: () => _sendToKitchen(sheetCtx, bloc),
            onPay: () => _openPayment(sheetCtx, bloc),
          ),
        ),
      ),
    );
  }

  List<String> get _categories {
    final set = <String>{'All'};
    for (final it in _catalog) {
      if (it.category.trim().isNotEmpty) set.add(it.category.trim());
    }
    return set.toList();
  }

  String _catEmoji(String cat) {
    final c = cat.toLowerCase();
    if (c == 'all') return '🍽️';
    if (c.contains('appet') || c.contains('starter')) return '🥗';
    if (c.contains('bever') || c.contains('drink')) return '🥤';
    if (c.contains('dessert') || c.contains('cake') || c.contains('sweet')) {
      return '🍰';
    }
    if (c.contains('pizza') || c.contains('fast')) return '🍕';
    if (c.contains('rice') || c.contains('biryani') || c.contains('chinese')) {
      return '🍜';
    }
    return '🍴';
  }

  @override
  Widget build(BuildContext context) {
    final bloc = _resolveCartBloc(context);
    final isWide = MediaQuery.sizeOf(context).width >= 768;
    final content = BlocBuilder<CartBloc, CartState>(
      bloc: bloc,
      builder: (context, cartState) {
        final soldOutCount = _catalog.where((m) => !m.isAvailable).length;
        final q = _searchCtrl.text.trim().toLowerCase();
        final filtered = _catalog.where((m) {
          if (_showSoldOutOnly && m.isAvailable) return false;
          if (_selectedCategory != 'All' && m.category != _selectedCategory) {
            return false;
          }
          if (q.isNotEmpty) {
            return m.name.toLowerCase().contains(q) ||
                m.category.toLowerCase().contains(q);
          }
          return true;
        }).toList();

        final countsByMenuId = <String, int>{};
        for (final ci in cartState.items) {
          countsByMenuId[ci.menuItemId] =
              (countsByMenuId[ci.menuItemId] ?? 0) + ci.quantity;
        }
        final itemCount =
            cartState.items.fold<int>(0, (s, i) => s + i.quantity);
        final finalTotal = _computeFinalTotal(cartState.items);

        final menuColumn = Column(
          children: [
            // Vibrant orange -> pink top bar (Images 1, 7, 9)
            _buildTopHeader(context, cartState.heldOrders),

            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  await Future.wait([
                    _loadCatalog(),
                    _refreshStatsAndOrders(),
                  ]);
                },
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      sliver: SliverList.list(
                        children: [
                          // Search + Sold Out + Restore All (Images 1 & 7)
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    prefixIcon: const Icon(
                                      LucideIcons.search,
                                      size: 16,
                                    ),
                                    hintText: 'Search menu...',
                                    isDense: true,
                                    filled: true,
                                    fillColor: context.cardColor,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      borderSide: BorderSide(
                                        color: context.borderColor,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      borderSide: BorderSide(
                                        color: context.borderColor,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (soldOutCount > 0) ...[
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => setState(() =>
                                      _showSoldOutOnly = !_showSoldOutOnly),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEF4444),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      'Sold ($soldOutCount)',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: _restoreAllSoldOut,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: const Text(
                                      'Restore',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Category pills
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _categories.map((cat) {
                                final active = _selectedCategory == cat;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: InkWell(
                                    onTap: () => setState(
                                      () => _selectedCategory = cat,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                    child: Ink(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: active
                                            ? const LinearGradient(
                                                colors: [
                                                  Color(0xFFF97316),
                                                  Color(0xFFEC4899),
                                                ],
                                              )
                                            : null,
                                        color: active ? null : context.cardColor,
                                        borderRadius: BorderRadius.circular(999),
                                        border: active
                                            ? null
                                            : Border.all(
                                                color: context.borderColor,
                                              ),
                                      ),
                                      child: Text(
                                        '${_catEmoji(cat)} $cat',
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: active
                                              ? Colors.white
                                              : context.textColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                    if (_loadingCatalog)
                      const SliverFillRemaining(
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          !isWide && itemCount > 0 ? 88 : 24,
                        ),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: isWide ? 3 : 2,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            mainAxisExtent: 124,
                          ),
                          itemCount: filtered.length,
                          itemBuilder: (_, idx) {
                            final m = filtered[idx];
                            final qty = countsByMenuId[m.id] ?? 0;
                            return _MenuCardTile(
                              item: m,
                              cartQty: qty,
                              onTap: () => _addItemTap(context, m),
                              onMarkAvailable: () =>
                                  _toggleAvailability(m, true),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );

        return Scaffold(
          backgroundColor: context.bgColor,
          body: isWide
              ? Row(
                  children: [
                    Expanded(child: menuColumn),
                    VerticalDivider(width: 1, color: context.borderColor),
                    SizedBox(
                      width: 340,
                      child: _buildSideCounterBill(context, bloc, cartState),
                    ),
                  ],
                )
              : menuColumn,
          // Sticky floating View Order bar on phones (Image 7)
          bottomSheet: !isWide && itemCount > 0
              ? SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: InkWell(
                      onTap: () => _openOrderSheet(context),
                      borderRadius: BorderRadius.circular(18),
                      child: Ink(
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFF97316), Color(0xFFEC4899)],
                          ),
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  const Color(0xFFEC4899).withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              LucideIcons.shoppingBag,
                              color: Colors.white,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'View Order • $itemCount items • ₹${finalTotal.toStringAsFixed(2)}',
                              style: GoogleFonts.poppins(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : null,
        );
      },
    );

    if (_localCartBloc != null) {
      return BlocProvider<CartBloc>.value(
        value: _localCartBloc!,
        child: content,
      );
    }
    return content;
  }

  Widget _buildSideCounterBill(
    BuildContext context,
    CartBloc bloc,
    CartState cartState,
  ) {
    final rid = _restaurantId ?? '';
    return SafeArea(
      left: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: context.cardColor,
              border: Border(bottom: BorderSide(color: context.borderColor)),
            ),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.receipt,
                  size: 16,
                  color: Color(0xFFEC4899),
                ),
                const SizedBox(width: 8),
                Text(
                  'Counter Bill',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: QsOrderSheet(
              restaurantId: rid,
              items: cartState.items,
              nameController: _nameCtrl,
              phoneController: _phoneCtrl,
              checkoutService: _checkout,
              loyaltyCustomer: _loyaltyCustomer,
              loyaltyProgram: _loyaltyProgram,
              loyaltyPointsUsed: _loyaltyPointsUsed,
              loyaltyDiscountAmount: _loyaltyDiscountAmount,
              discountAmount: _discountFlat,
              discountPercentage: _discountPct,
              appliedCoupon: _appliedCoupon,
              couponLoading: _couponLoading,
              couponError: _couponError,
              sendingToKitchen: _sendingToKitchen,
              onCustomerResolved: _onCustomerResolved,
              onRepeatLastOrder: (items) => _onRepeatLastOrder(bloc, items),
              onIncrement: (id) {
                final cur = cartState.items.firstWhere((e) => e.id == id);
                bloc.add(CartItemQuantityUpdated(id, cur.quantity + 1));
              },
              onDecrement: (id) {
                final cur = cartState.items.firstWhere((e) => e.id == id);
                bloc.add(CartItemQuantityUpdated(id, cur.quantity - 1));
              },
              onRemove: (id) => bloc.add(CartItemRemoved(id)),
              onSaveNote: (id, note) =>
                  bloc.add(CartItemNotesUpdated(id, note)),
              onCyclePriority: (id, prio) =>
                  bloc.add(CartItemPriorityCycled(id)),
              onAddCustom: () {
                QsrCustomItemDialog.show(
                  context,
                  onAddItem: (custom) {
                    bloc.add(
                      CartItemAdded(
                        CartItem(
                          id: _uuid.v4(),
                          menuItemId: 'custom_${_uuid.v4()}',
                          name: custom.name,
                          price: custom.price,
                          quantity: custom.quantity,
                          notes: custom.note,
                          isCustom: true,
                        ),
                      ),
                    );
                  },
                );
              },
              onClear: () => _clearDiscountsAndCustomer(bloc),
              onDiscountChange: (flat, pct) => setState(() {
                _discountFlat = flat;
                _discountPct = pct;
              }),
              onLoyaltyChange: (pts, disc) => setState(() {
                _loyaltyPointsUsed = pts;
                _loyaltyDiscountAmount = disc;
              }),
              onApplyCoupon: (code) =>
                  _applyCoupon(code, _computeSubtotal(cartState.items)),
              onRemoveCoupon: () => setState(() {
                _appliedCoupon = null;
                _couponError = null;
              }),
              onHold: () {
                bloc.add(
                  CartOrderHeld(
                    customerOrTable: _nameCtrl.text.trim().isNotEmpty
                        ? _nameCtrl.text.trim()
                        : 'Walk-in Customer',
                  ),
                );
                _clearDiscountsAndCustomer(bloc);
                _toast('Order Held — tap Held to resume.');
              },
              onSendToKitchen: () =>
                  _sendToKitchen(context, bloc, closeSheet: false),
              onPay: () => _openPayment(context, bloc),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeader(BuildContext context, List<HeldOrder> heldOrders) {
    final bloc = _resolveCartBloc(context);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF97316), Color(0xFFEC4899), Color(0xFFE11D48)],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.zap,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _restaurantName.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        Text(
                          'QuickServe',
                          style: GoogleFonts.poppins(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _headerChip('# $_todayCount'),
                  if (_canViewRevenue) ...[
                    const SizedBox(width: 6),
                    _headerChip('₹${_todayRevenue.toStringAsFixed(0)}'),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _headerBtn(
                      icon: LucideIcons.chefHat,
                      label: 'Active',
                      onTap: () => QsActiveOrdersSheet.show(
                        context,
                        orders: _activeOrders,
                        onRefresh: _refreshStatsAndOrders,
                      ),
                    ),
                    if (heldOrders.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      _headerBtn(
                        icon: LucideIcons.pauseCircle,
                        label: 'Held (${heldOrders.length})',
                        onTap: () => QsHeldOrdersSheet.show(
                          context,
                          orders: heldOrders,
                          onResume: (id) {
                            bloc.add(CartHeldOrderRestored(id));
                            _toast('Held order resumed.');
                          },
                          onDelete: (id) => bloc.add(CartHeldOrderDeleted(id)),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    _headerBtn(
                      icon: LucideIcons.history,
                      label: 'History',
                      onTap: () => QsHistorySheet.show(
                        context,
                        orders: _todayHistory,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _headerBtn(
                      icon: LucideIcons.printer,
                      label: 'Printer',
                      onTap: () => QsPrinterSetupDialog.show(
                        context,
                        restaurantName: _restaurantName,
                      ),
                    ),
                    if (_canViewRevenue) ...[
                      const SizedBox(width: 6),
                      _headerBtn(
                        icon: LucideIcons.fileText,
                        label: 'End Day',
                        onTap: () => DailySummarySheet.show(
                          context,
                          initialDate: DateTime.now(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _headerBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuCardTile extends StatelessWidget {
  final MenuItem item;
  final int cartQty;
  final VoidCallback onTap;
  final VoidCallback onMarkAvailable;

  const _MenuCardTile({
    required this.item,
    required this.cartQty,
    required this.onTap,
    required this.onMarkAvailable,
  });

  @override
  Widget build(BuildContext context) {
    final soldOut = !item.isAvailable;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: soldOut ? null : onTap,
            borderRadius: BorderRadius.circular(16),
            child: Ink(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: soldOut
                    ? context.surfaceMutedColor
                    : context.cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: cartQty > 0
                      ? const Color(0xFFF97316)
                      : context.borderColor,
                  width: cartQty > 0 ? 1.5 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Opacity(
                          opacity: soldOut ? 0.45 : 1,
                          child: Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 15,
                        height: 15,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: item.isVeg
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFDC2626),
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: item.isVeg
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFDC2626),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Opacity(
                    opacity: soldOut ? 0.45 : 1,
                    child: Text(
                      '₹${item.price.toStringAsFixed(0)}',
                      style: GoogleFonts.poppins(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFEA580C),
                      ),
                    ),
                  ),
                  if (soldOut) ...[
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      height: 26,
                      child: OutlinedButton(
                        onPressed: onMarkAvailable,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          foregroundColor: const Color(0xFF059669),
                          side: const BorderSide(color: Color(0xFF86EFAC)),
                          textStyle: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: const Text('Mark Available'),
                      ),
                    ),
                  ] else if (item.hasVariants)
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFEDD5),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '${item.variants.length} Sizes',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              color: const Color(0xFFEA580C),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            item.variants.map((v) => v.name).take(2).join('/'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              color: context.mutedTextColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        if (soldOut)
          Positioned(
            top: 8,
            left: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFFCA5A5),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'SOLD OUT',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF991B1B),
                ),
              ),
            ),
          ),
        if (cartQty > 0)
          Positioned(
            top: -5,
            right: -5,
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xFFE11D48),
                shape: BoxShape.circle,
              ),
              child: Text(
                '$cartQty',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
