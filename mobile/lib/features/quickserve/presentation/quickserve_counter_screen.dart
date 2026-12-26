import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/whatsapp_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../pos/bloc/cart_bloc.dart';
import '../../pos/data/pos_catalog_repository.dart';
import '../../pos/models/pos_models.dart';
import '../../pos/presentation/payment_dialog.dart';
import '../../pos/presentation/widgets/held_orders_sheet.dart';
import '../../pos/presentation/widgets/modifier_dialog.dart';
import '../../pos/presentation/widgets/size_variant_picker_sheet.dart';
import 'daily_summary_sheet.dart';

class QuickServeCounterScreen extends StatefulWidget {
  final List<MenuItem>? initialCatalog;

  const QuickServeCounterScreen({super.key, this.initialCatalog});

  @override
  State<QuickServeCounterScreen> createState() =>
      _QuickServeCounterScreenState();
}

class _QuickServeCounterScreenState extends State<QuickServeCounterScreen> {
  static const _uuid = Uuid();
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerPhoneController =
      TextEditingController();

  String _selectedCategory = 'All';
  String _searchQuery = '';
  bool _vegOnly = false;
  String _orderType = 'counter'; // counter, takeaway, delivery, non-chargeable
  bool _loadingCatalog = false;
  int _nextTokenNumber = 1;
  bool _autoPrintKot = false;
  List<MenuItem> _catalog = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialCatalog != null) {
      _catalog = widget.initialCatalog!;
    } else {
      _loadCatalog();
    }
    _refreshNextTokenNumber();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loadingCatalog = true);

    final items = await PosCatalogRepository.loadCatalog(rid);

    if (!mounted) return;
    setState(() {
      _catalog = items;
      _loadingCatalog = false;
    });
  }

  Future<void> _refreshNextTokenNumber() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    int maxToken = 0;

    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.client
            .from('orders')
            .select('order_number')
            .eq('restaurant_id', rid)
            .gte('created_at', dayStart.toUtc().toIso8601String())
            .lt('created_at', dayEnd.toUtc().toIso8601String())
            .order('order_number', ascending: false)
            .limit(1);
        final list = List<Map<String, dynamic>>.from(res);
        if (list.isNotEmpty) {
          maxToken = (list.first['order_number'] as num?)?.toInt() ?? 0;
        }
      } catch (e) {
        debugPrint('[QuickServeCounter] token lookup note: $e');
      }
    }

    final mirrors = await OfflineSyncManager().loadLocalMirrors('orders', rid);
    for (final m in mirrors) {
      final dt = DateTime.tryParse(m['created_at']?.toString() ?? '')?.toLocal();
      if (dt != null && !dt.isBefore(dayStart) && dt.isBefore(dayEnd)) {
        final n = (m['order_number'] as num?)?.toInt() ?? 0;
        if (n > maxToken) maxToken = n;
      }
    }

    if (mounted) {
      setState(() => _nextTokenNumber = maxToken + 1);
    }
  }

  List<String> get _categories {
    final set = <String>{'All'};
    for (final item in _catalog) {
      if (item.category.trim().isNotEmpty) {
        set.add(item.category.trim());
      }
    }
    return set.toList();
  }

  List<MenuItem> get _filteredCatalog {
    return _catalog.where((item) {
      if (!item.isAvailable) return false;
      if (_vegOnly && !item.isVeg) return false;
      if (_selectedCategory != 'All' && item.category != _selectedCategory) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        return item.name.toLowerCase().contains(q) ||
            item.category.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  void _quickAddItem(BuildContext ctx, MenuItem item) {
    if (item.hasVariants) {
      SizeVariantPickerSheet.show(
        ctx,
        item: item,
        currencyFormatter: _currency,
        onSelected: (resolved) => _addResolvedCounterItem(ctx, resolved),
      );
      return;
    }
    _addResolvedCounterItem(ctx, item);
  }

  void _addResolvedCounterItem(BuildContext ctx, MenuItem item) {
    final bloc = ctx.read<CartBloc>();
    if (item.modifiers.isNotEmpty) {
      ModifierDialog.show(
        ctx,
        item: item,
        onAddToCart: (cartItem) => bloc.add(CartItemAdded(cartItem)),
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

  Future<void> _submitQuickServeOrder(
    BuildContext ctx, {
    required CartState cartState,
    required PaymentMethod method,
    required Map<String, dynamic> paymentDetails,
    String? ncReason,
  }) async {
    final access = AccessController();
    final rid = access.restaurantId;
    if (rid == null || rid.isEmpty) {
      throw Exception('Restaurant session not loaded');
    }

    final isNc = _orderType == 'non-chargeable';
    final custName = _customerNameController.text.trim().isNotEmpty
        ? _customerNameController.text.trim()
        : (isNc ? 'NC Counter' : 'Walk-in');
    final custPhone = _customerPhoneController.text.trim().isNotEmpty
        ? _customerPhoneController.text.trim()
        : paymentDetails['customerMobile']?.toString();

    final orderId = _uuid.v4();
    final kitchenId = _uuid.v4();
    final txId = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();

    int tokenNumber = _nextTokenNumber;
    if (!ConnectivityService().isOnline.value) {
      tokenNumber = await OfflineSyncManager().nextOfflineOrderNumber(rid);
    } else {
      await _refreshNextTokenNumber();
      tokenNumber = _nextTokenNumber;
    }

    final itemStrings = OrderPayloadHelper.formatOrderItemStrings(cartState.items);
    final kitchenItems = OrderPayloadHelper.buildKitchenItemsJson(cartState.items);

    final orderRow = <String, dynamic>{
      'id': orderId,
      'restaurant_id': rid,
      'order_number': tokenNumber,
      'customer_name': custName,
      if (custPhone != null && custPhone.isNotEmpty) 'customer_phone': custPhone,
      'items': itemStrings,
      'kitchen_items': kitchenItems,
      'total': isNc ? 0.0 : cartState.grandTotal,
      'discount_amount': cartState.discountAmount,
      'order_type': _orderType,
      'source': 'quickserve',
      'status': 'completed',
      'payment_status': isNc ? 'nc' : 'paid',
      'payment_method': isNc ? 'nc' : method.name,
      if (method == PaymentMethod.split && paymentDetails['splitDetails'] != null)
        'split_payments': paymentDetails['splitDetails'],
      if (isNc && ncReason != null && ncReason.isNotEmpty) 'nc_reason': ncReason,
      if (access.serverName != null) 'server_name': access.serverName,
      'created_at': nowIso,
      'updated_at': nowIso,
      'completed_at': nowIso,
    };

    final kitchenRow = <String, dynamic>{
      'id': kitchenId,
      'restaurant_id': rid,
      'order_id': orderId,
      'source': 'QuickServe',
      'order_type': isNc
          ? 'nc'
          : (_orderType == 'delivery' ? 'delivery' : 'takeaway'),
      'status': 'preparing',
      'customer_name': '$custName (#$tokenNumber)',
      'items': kitchenItems,
      'round_number': 1,
      if (access.serverName != null) 'server_name': access.serverName,
      'created_at': nowIso,
    };

    final txRow = <String, dynamic>{
      'id': txId,
      'restaurant_id': rid,
      'order_id': orderId,
      'kitchen_order_id': kitchenId,
      'amount': cartState.grandTotal,
      'payment_method': method.name,
      if (method == PaymentMethod.split && paymentDetails['splitDetails'] != null)
        'split_payments': paymentDetails['splitDetails'],
      'discount_amount': cartState.discountAmount,
      'customer_name': custName,
      if (custPhone != null && custPhone.isNotEmpty) 'customer_phone': custPhone,
      'status': 'completed',
      'created_at': nowIso,
    };

    var savedOffline = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client.from('orders').insert(orderRow);
        await SupabaseConfig.client.from('kitchen_orders').insert(kitchenRow);
        if (!isNc) {
          await SupabaseConfig.client.from('pos_transactions').insert(txRow);
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[QuickServeCounter] online insert failed -> queuing: $e');
        ConnectivityService().reportNetworkFailure();
        savedOffline = true;
      }
    } else {
      savedOffline = true;
    }

    await OfflineSyncManager().upsertLocalMirror('orders', rid, orderRow);
    await OfflineSyncManager().upsertLocalMirror('kitchen_orders', rid, kitchenRow);
    if (!isNc) {
      await OfflineSyncManager().upsertLocalMirror('pos_transactions', rid, txRow);
    }

    if (savedOffline) {
      await OfflineSyncManager().enqueueWrite(
        type: 'order',
        operation: 'upsert',
        payload: orderRow,
      );
      await OfflineSyncManager().enqueueWrite(
        type: 'kitchen_order',
        operation: 'upsert',
        payload: kitchenRow,
      );
      if (!isNc) {
        await OfflineSyncManager().enqueueWrite(
          type: 'pos_transaction',
          operation: 'upsert',
          payload: txRow,
        );
      }
      paymentDetails['offlineQueued'] = true;
    }

    if (_autoPrintKot) {
      final kotBytes = ThermalPrinterService().buildKOTBytes(
        tableName: 'Token #$tokenNumber',
        serverName: access.serverName ?? 'Counter',
        orderType: _orderType,
        roundNumber: 1,
        items: kitchenItems,
      );
      await ThermalPrinterService().printBuffer(bytes: kotBytes);
    }

    if (!isNc && custPhone != null && custPhone.trim().isNotEmpty) {
      WhatsAppBillService.sendOrderBill(
        phone: custPhone.trim(),
        total: cartState.grandTotal,
        customerName: custName,
        orderId: orderId,
      );
    }

    if (!ctx.mounted) return;
    ctx.read<CartBloc>().add(const CartCleared());
    _customerNameController.clear();
    _customerPhoneController.clear();
    setState(() => _nextTokenNumber = tokenNumber + 1);
  }

  Future<void> _openCheckout(BuildContext ctx, CartState state) async {
    if (state.items.isEmpty) return;

    if (_orderType == 'non-chargeable') {
      final reasonCtrl = TextEditingController();
      final confirmed = await showDialog<bool>(
        context: ctx,
        builder: (dCtx) => AlertDialog(
          title: const Text('Complimentary / NC Order'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Order Token #$_nextTokenNumber (${state.items.length} items) will be marked Non-Chargeable.',
                style: GoogleFonts.inter(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'NC Reason',
                  hintText: 'e.g. Owner meal, Guest recovery',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Confirm NC'),
            ),
          ],
        ),
      );
      final reason = reasonCtrl.text.trim();
      reasonCtrl.dispose();
      if (confirmed != true || !ctx.mounted) return;
      await _submitQuickServeOrder(
        ctx,
        cartState: state,
        method: PaymentMethod.cash,
        paymentDetails: {'nc': true},
        ncReason: reason.isEmpty ? 'Counter NC' : reason,
      );
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(
            content: Text('NC order placed and sent to Kitchen'),
            backgroundColor: AppColors.success,
          ),
        );
      }
      return;
    }

    await PaymentDialog.show(
      ctx,
      total: state.grandTotal,
      subtotal: state.subtotal,
      tax: state.gstAmount,
      discount: state.discountAmount,
      items: state.items,
      customerOrTable: 'Token #$_nextTokenNumber (${_orderType.toUpperCase()})',
      onPaymentSuccess: (method, details) async {
        await _submitQuickServeOrder(
          ctx,
          cartState: state,
          method: method,
          paymentDetails: details,
        );
      },
    );
  }

  Future<void> _showDiscountDialog(BuildContext ctx, CartState state) async {
    final ctrl = TextEditingController(
      text: state.discountValue > 0 ? state.discountValue.toStringAsFixed(0) : '',
    );
    var type = state.discountType;
    await showDialog<void>(
      context: ctx,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: const Text('Apply Discount'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<DiscountType>(
                segments: const [
                  ButtonSegment(value: DiscountType.percentage, label: Text('% Percent')),
                  ButtonSegment(value: DiscountType.fixed, label: Text('₹ Fixed')),
                ],
                selected: {type},
                onSelectionChanged: (sel) => setModalState(() => type = sel.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: type == DiscountType.percentage ? 'Discount %' : 'Amount (₹)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                ctx.read<CartBloc>().add(const CartDiscountRemoved());
                Navigator.pop(dCtx);
              },
              child: const Text('Clear'),
            ),
            ElevatedButton(
              onPressed: () {
                final val = double.tryParse(ctrl.text.trim()) ?? 0.0;
                ctx.read<CartBloc>().add(CartDiscountApplied(type: type, value: val));
                Navigator.pop(dCtx);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  void _openMobileOrderSheet(BuildContext parentCtx) {
    final bloc = parentCtx.read<CartBloc>();
    showModalBottomSheet(
      context: parentCtx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider.value(
        value: bloc,
        child: FractionallySizedBox(
          heightFactor: 0.85,
          child: Container(
            decoration: BoxDecoration(
              color: parentCtx.cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: _CounterCartPanel(
              currency: _currency,
              nextTokenNumber: _nextTokenNumber,
              orderType: _orderType,
              customerNameController: _customerNameController,
              customerPhoneController: _customerPhoneController,
              autoPrintKot: _autoPrintKot,
              onAutoPrintChanged: (v) => setState(() => _autoPrintKot = v),
              onOrderTypeChanged: (v) => setState(() => _orderType = v),
              onDiscountPressed: (s) => _showDiscountDialog(parentCtx, s),
              onCheckoutPressed: (s) {
                Navigator.pop(parentCtx);
                _openCheckout(parentCtx, s);
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<CartBloc>(
      create: (_) => CartBloc()..add(const CartCustomerOrTableUpdated('Counter')),
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final isWide = ResponsiveBreakpoints.isWidePos(constraints.maxWidth);

          return Scaffold(
            backgroundColor: ctx.bgColor,
            appBar: AppBar(
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      'QuickServe',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: ctx.textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '#$_nextTokenNumber',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF059669),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                BlocBuilder<CartBloc, CartState>(
                  builder: (bCtx, state) => Stack(
                    alignment: Alignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Held Orders',
                        icon: const Icon(LucideIcons.pauseCircle, size: 20),
                        onPressed: () {
                          HeldOrdersSheet.show(
                            bCtx,
                            heldOrders: state.heldOrders,
                            onRestoreOrder: (id) =>
                                bCtx.read<CartBloc>().add(CartHeldOrderRestored(id)),
                            onDeleteOrder: (id) =>
                                bCtx.read<CartBloc>().add(CartHeldOrderDeleted(id)),
                          );
                        },
                      ),
                      if (state.heldOrders.isNotEmpty)
                        Positioned(
                          right: 6,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.warning,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              '${state.heldOrders.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Daily Summary',
                  icon: const Icon(LucideIcons.barChart2, size: 20),
                  onPressed: () => DailySummarySheet.show(ctx),
                ),
                IconButton(
                  tooltip: 'Refresh Catalog',
                  icon: const Icon(LucideIcons.refreshCw, size: 18),
                  onPressed: _loadCatalog,
                ),
              ],
            ),
            body: Column(
              children: [
                const OfflineStatusBanner(),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          children: [
                            _buildFiltersBar(ctx),
                            Expanded(child: _buildCatalogGrid(ctx)),
                          ],
                        ),
                      ),
                      if (isWide)
                        SizedBox(
                          width: 370,
                          child: Container(
                            decoration: BoxDecoration(
                              color: ctx.cardColor,
                              border: Border(
                                left: BorderSide(color: ctx.borderColor),
                              ),
                            ),
                            child: _CounterCartPanel(
                              currency: _currency,
                              nextTokenNumber: _nextTokenNumber,
                              orderType: _orderType,
                              customerNameController: _customerNameController,
                              customerPhoneController: _customerPhoneController,
                              autoPrintKot: _autoPrintKot,
                              onAutoPrintChanged: (v) =>
                                  setState(() => _autoPrintKot = v),
                              onOrderTypeChanged: (v) =>
                                  setState(() => _orderType = v),
                              onDiscountPressed: (s) =>
                                  _showDiscountDialog(ctx, s),
                              onCheckoutPressed: (s) => _openCheckout(ctx, s),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!isWide)
                  BlocBuilder<CartBloc, CartState>(
                    builder: (bCtx, state) {
                      if (state.items.isEmpty) return const SizedBox.shrink();
                      return _buildMobileCheckoutBar(bCtx, state);
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFiltersBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: context.cardColor,
        border: Border(bottom: BorderSide(color: context.borderColor)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search fast menu items...',
                    prefixIcon: const Icon(LucideIcons.search, size: 17),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: _vegOnly,
                onSelected: (v) => setState(() => _vegOnly = v),
                avatar: Icon(
                  LucideIcons.leaf,
                  size: 14,
                  color: _vegOnly ? Colors.white : AppColors.vegGreen,
                ),
                label: const Text('Veg'),
                selectedColor: AppColors.vegGreen,
                labelStyle: TextStyle(
                  color: _vegOnly ? Colors.white : context.textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final cat = _categories[idx];
                final selected = cat == _selectedCategory;
                return ChoiceChip(
                  label: Text(cat),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                  selectedColor: AppColors.primary,
                  labelStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : context.textColor,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogGrid(BuildContext context) {
    final items = _filteredCatalog;
    if (_loadingCatalog) {
      return const Center(child: CircularProgressIndicator());
    }
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No matching menu items.',
          style: GoogleFonts.inter(
            fontSize: 14,
            color: context.mutedTextColor,
          ),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.96,
      ),
      itemCount: items.length,
      itemBuilder: (_, idx) {
        final item = items[idx];
        return _MenuQuickTile(
          item: item,
          currency: _currency,
          onTap: () => _quickAddItem(context, item),
          onLongPress: () {
            if (item.hasVariants) {
              _quickAddItem(context, item);
            } else {
              ModifierDialog.show(
                context,
                item: item,
                onAddToCart: (cartItem) =>
                    context.read<CartBloc>().add(CartItemAdded(cartItem)),
              );
            }
          },
        );
      },
    );
  }

  Widget _buildMobileCheckoutBar(BuildContext context, CartState state) {
    final qtyCount = state.items.fold<int>(0, (s, i) => s + i.quantity);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: context.cardColor,
          border: Border(top: BorderSide(color: context.borderColor)),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => _openMobileOrderSheet(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$qtyCount item${qtyCount == 1 ? '' : 's'} • ${_orderType.toUpperCase()}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.mutedTextColor,
                      ),
                    ),
                    Text(
                      _currency.format(state.grandTotal),
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            OutlinedButton(
              onPressed: () {
                context.read<CartBloc>().add(
                      CartOrderHeld(
                        customerOrTable: _customerNameController.text.trim().isNotEmpty
                            ? _customerNameController.text.trim()
                            : 'Token #$_nextTokenNumber',
                      ),
                    );
              },
              child: const Text('Hold'),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: () => _openCheckout(context, state),
              icon: const Icon(LucideIcons.zap, size: 16),
              label: Text(
                _orderType == 'non-chargeable' ? 'Place NC' : 'Charge',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuQuickTile extends StatelessWidget {
  final MenuItem item;
  final NumberFormat currency;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _MenuQuickTile({
    required this.item,
    required this.currency,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.cardColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: item.isVeg ? AppColors.vegGreen : AppColors.nonVegRed,
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Center(
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: item.isVeg ? AppColors.vegGreen : AppColors.nonVegRed,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    currency.format(item.price),
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                        height: 1.25,
                      ),
                    ),
                    if (item.hasVariants) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${item.variants.length} Sizes',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.plusCircle,
                    size: 18,
                    color: AppColors.primary.withValues(alpha: 0.85),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CounterCartPanel extends StatelessWidget {
  final NumberFormat currency;
  final int nextTokenNumber;
  final String orderType;
  final TextEditingController customerNameController;
  final TextEditingController customerPhoneController;
  final bool autoPrintKot;
  final ValueChanged<bool> onAutoPrintChanged;
  final ValueChanged<String> onOrderTypeChanged;
  final ValueChanged<CartState> onDiscountPressed;
  final ValueChanged<CartState> onCheckoutPressed;

  const _CounterCartPanel({
    required this.currency,
    required this.nextTokenNumber,
    required this.orderType,
    required this.customerNameController,
    required this.customerPhoneController,
    required this.autoPrintKot,
    required this.onAutoPrintChanged,
    required this.onOrderTypeChanged,
    required this.onDiscountPressed,
    required this.onCheckoutPressed,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CartBloc, CartState>(
      builder: (ctx, state) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Counter Bill • #$nextTokenNumber',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: ctx.textColor,
                          ),
                        ),
                      ),
                      if (state.items.isNotEmpty)
                        TextButton(
                          onPressed: () => ctx.read<CartBloc>().add(const CartCleared()),
                          child: const Text('Clear'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final entry in const [
                        ('counter', 'Counter'),
                        ('takeaway', 'Takeaway'),
                        ('delivery', 'Delivery'),
                        ('non-chargeable', 'NC'),
                      ])
                        ChoiceChip(
                          label: Text(entry.$2),
                          selected: orderType == entry.$1,
                          onSelected: (_) => onOrderTypeChanged(entry.$1),
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: orderType == entry.$1
                                ? Colors.white
                                : ctx.textColor,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: customerNameController,
                          decoration: const InputDecoration(
                            hintText: 'Guest name',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: customerPhoneController,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            hintText: 'Phone',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: ctx.borderColor),
            Expanded(
              child: state.items.isEmpty
                  ? Center(
                      child: Text(
                        'Tap menu items to add to counter bill',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: ctx.mutedTextColor,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: state.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final item = state.items[idx];
                        return Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: ctx.textColor,
                                    ),
                                  ),
                                  Text(
                                    currency.format(item.unitPrice),
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      color: ctx.mutedTextColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(LucideIcons.minusCircle, size: 18),
                              onPressed: () => ctx.read<CartBloc>().add(
                                    CartItemQuantityUpdated(
                                      item.id,
                                      item.quantity - 1,
                                    ),
                                  ),
                            ),
                            Text(
                              '${item.quantity}',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: ctx.textColor,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(LucideIcons.plusCircle, size: 18),
                              onPressed: () => ctx.read<CartBloc>().add(
                                    CartItemQuantityUpdated(
                                      item.id,
                                      item.quantity + 1,
                                    ),
                                  ),
                            ),
                            SizedBox(
                              width: 58,
                              child: Text(
                                currency.format(item.totalPrice),
                                textAlign: TextAlign.right,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: ctx.textColor,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                color: ctx.surfaceMutedColor,
                border: Border(top: BorderSide(color: ctx.borderColor)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Subtotal', style: GoogleFonts.inter(fontSize: 12, color: ctx.mutedTextColor)),
                        Text(currency.format(state.subtotal), style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    if (state.discountAmount > 0)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Discount', style: GoogleFonts.inter(fontSize: 12, color: AppColors.success)),
                          Text('-${currency.format(state.discountAmount)}', style: GoogleFonts.inter(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('GST (${state.gstRate.toStringAsFixed(0)}%)', style: GoogleFonts.inter(fontSize: 12, color: ctx.mutedTextColor)),
                        Text(currency.format(state.gstAmount), style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: CheckboxListTile(
                            value: autoPrintKot,
                            onChanged: (v) => onAutoPrintChanged(v ?? false),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text('Auto-print KOT', style: GoogleFonts.inter(fontSize: 11)),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: state.items.isEmpty ? null : () => onDiscountPressed(state),
                          icon: const Icon(LucideIcons.percent, size: 14),
                          label: const Text('Discount'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: state.items.isEmpty
                              ? null
                              : () {
                                  ctx.read<CartBloc>().add(
                                        CartOrderHeld(
                                          customerOrTable: customerNameController.text
                                                  .trim()
                                                  .isNotEmpty
                                              ? customerNameController.text.trim()
                                              : 'Token #$nextTokenNumber',
                                        ),
                                      );
                                },
                          child: const Text('Hold'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: state.items.isEmpty
                                ? null
                                : () => onCheckoutPressed(state),
                            icon: const Icon(LucideIcons.zap, size: 17),
                            label: Text(
                              orderType == 'non-chargeable'
                                  ? 'Place NC Order'
                                  : 'Pay ${currency.format(state.grandTotal)}',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
