import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/offline/offline_sync_manager.dart';
import '../../../../core/offline/order_payload_helper.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../pos/data/pos_catalog_repository.dart';
import '../../../pos/models/pos_models.dart';

/// Full-height modal for editing an existing order (1:1 web Image 4 parity).
///
/// Updates safe `orders` columns (never `table_number`/`notes`) plus linked
/// `kitchen_orders` (`order_id`), with offline write queue fallback.
/// If the user changes status to `cancelled` (when not previously cancelled),
/// invokes [onRequestCancelOrder] instead of directly cancelling so the
/// Manager PIN flow runs.
class EditOrderModal extends StatefulWidget {
  const EditOrderModal({
    super.key,
    required this.order,
    required this.restaurantId,
    this.currencySymbol = '₹',
    this.onRequestCancelOrder,
    this.onSaved,
  });

  final Map<String, dynamic> order;
  final String restaurantId;
  final String currencySymbol;
  final VoidCallback? onRequestCancelOrder;
  final VoidCallback? onSaved;

  static Future<bool?> show(
    BuildContext context, {
    required Map<String, dynamic> order,
    required String restaurantId,
    String currencySymbol = '₹',
    VoidCallback? onRequestCancelOrder,
    VoidCallback? onSaved,
  }) {
    final isWide = MediaQuery.of(context).size.width >= 600;
    if (isWide) {
      return showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580, maxHeight: 780),
            child: EditOrderModal(
              order: order,
              restaurantId: restaurantId,
              currencySymbol: currencySymbol,
              onRequestCancelOrder: onRequestCancelOrder,
              onSaved: onSaved,
            ),
          ),
        ),
      );
    }

    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.94,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: EditOrderModal(
            order: order,
            restaurantId: restaurantId,
            currencySymbol: currencySymbol,
            onRequestCancelOrder: onRequestCancelOrder,
            onSaved: onSaved,
          ),
        ),
      ),
    );
  }

  @override
  State<EditOrderModal> createState() => _EditOrderModalState();
}

class _EditableLineItem {
  _EditableLineItem({
    required this.menuItemId,
    required this.name,
    required this.unitPrice,
    required this.quantity,
    this.notes = '',
  });

  final String menuItemId;
  final String name;
  final double unitPrice;
  int quantity;
  String notes;

  double get lineTotal => unitPrice * quantity;

  CartItem toCartItem() => CartItem(
        id: '${menuItemId}_${name}_$unitPrice',
        menuItemId: menuItemId,
        name: name,
        price: unitPrice,
        quantity: quantity,
        notes: notes,
      );
}

class _TableOption {
  const _TableOption({required this.id, required this.name});

  final String id;
  final String name;
}

class _EditOrderModalState extends State<EditOrderModal> {
  late bool _isDineIn;
  late bool _isNc;
  late String _initialStatus;
  late String _status;
  late String _priority;
  late String _ncReason;
  late String _discountType; // 'amount' | 'percentage'

  late final TextEditingController _phoneCtrl;
  late final TextEditingController _customerNameCtrl;
  late final TextEditingController _discountValueCtrl;

  List<_EditableLineItem> _items = [];
  List<_TableOption> _tables = [];
  String? _selectedTableId;
  String? _selectedTableName;
  bool _loadingTables = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final o = widget.order;
    final rawType = (o['order_type'] ?? '').toString().toLowerCase().trim();
    final rawPayMethod =
        (o['payment_method'] ?? '').toString().toLowerCase().trim();
    final rawPayStatus =
        (o['payment_status'] ?? '').toString().toLowerCase().trim();

    _isNc = rawType == 'nc' ||
        rawType == 'non-chargeable' ||
        rawPayMethod == 'nc' ||
        rawPayStatus == 'nc';

    final entityName = (o['entity_name'] ?? '').toString().trim();
    final custName = (o['customer_name'] ?? o['Customer_Name'] ?? '')
        .toString()
        .trim();
    final existingTableId = o['table_id']?.toString().trim();

    _isDineIn = rawType == 'dine_in' ||
        rawType == 'dine-in' ||
        (existingTableId != null && existingTableId.isNotEmpty) ||
        entityName.toLowerCase().startsWith('table') ||
        custName.toLowerCase().startsWith('table');

    _selectedTableId = (existingTableId != null && existingTableId.isNotEmpty)
        ? existingTableId
        : null;
    _selectedTableName = _extractInitialTableName(o);

    _initialStatus = (o['status'] ?? 'pending').toString().toLowerCase().trim();
    _status = _initialStatus;

    final rawPriority =
        (o['priority'] ?? 'normal').toString().toLowerCase().trim();
    _priority =
        (rawPriority == 'rush' || rawPriority == 'vip') ? rawPriority : 'normal';

    _ncReason = (o['nc_reason'] ?? '').toString().trim();
    if (_isNc && _ncReason.isEmpty) {
      _ncReason = ncReasons.first.value;
    }

    _phoneCtrl = TextEditingController(
      text: (o['customer_phone'] ?? o['Customer_MobileNumber'] ?? '')
          .toString()
          .trim(),
    );
    _customerNameCtrl = TextEditingController(
      text: _isDineIn && custName.toLowerCase().startsWith('table ')
          ? ''
          : custName,
    );

    final discPct = _toDouble(o['discount_percentage']);
    final discAmt = _toDouble(o['discount_amount']);
    if (discPct > 0) {
      _discountType = 'percentage';
      _discountValueCtrl = TextEditingController(
        text: _fmtNumInput(discPct),
      );
    } else if (discAmt > 0) {
      _discountType = 'amount';
      _discountValueCtrl = TextEditingController(
        text: _fmtNumInput(discAmt),
      );
    } else {
      _discountType = 'amount';
      _discountValueCtrl = TextEditingController(text: '');
    }

    final parsed = OrderPayloadHelper.parseOrderItems(o);
    _items = parsed
        .map(
          (entry) => _EditableLineItem(
            menuItemId: (entry['id'] ?? '').toString(),
            name: (entry['name'] ?? 'Item').toString(),
            unitPrice: _toDouble(entry['price']),
            quantity: ((entry['quantity'] as num?)?.toInt() ?? 1).clamp(1, 999),
            notes: (entry['notes'] ?? '').toString(),
          ),
        )
        .toList();

    _loadTables();
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _customerNameCtrl.dispose();
    _discountValueCtrl.dispose();
    super.dispose();
  }

  static String? _extractInitialTableName(Map<String, dynamic> o) {
    final entity = (o['entity_name'] ?? '').toString().trim();
    if (entity.isNotEmpty) {
      return entity.toLowerCase().startsWith('table ')
          ? entity.substring(6).trim()
          : entity;
    }
    final tbl = (o['table_name'] ?? o['table_number'] ?? '').toString().trim();
    if (tbl.isNotEmpty) {
      return tbl.toLowerCase().startsWith('table ')
          ? tbl.substring(6).trim()
          : tbl;
    }
    final cust = (o['customer_name'] ?? '').toString().trim();
    if (cust.toLowerCase().startsWith('table ')) {
      return cust.substring(6).trim();
    }
    return null;
  }

  Future<void> _loadTables() async {
    List<Map<String, dynamic>> rows = [];
    if (widget.restaurantId.isNotEmpty) {
      if (ConnectivityService().isOnline.value) {
        try {
          final res = await SupabaseConfig.client
              .from('restaurant_tables')
              .select('id, name, status')
              .eq('restaurant_id', widget.restaurantId)
              .order('name');
          rows = List<Map<String, dynamic>>.from(res);
          await OfflineSyncManager().saveSnapshot(
            'restaurant_tables',
            widget.restaurantId,
            rows,
          );
        } catch (e) {
          debugPrint('[EditOrderModal] load tables error: $e');
        }
      }
      if (rows.isEmpty) {
        rows = await OfflineSyncManager().loadSnapshot(
          'restaurant_tables',
          widget.restaurantId,
        );
      }
    }

    final options = <_TableOption>[];
    for (final r in rows) {
      final id = r['id']?.toString().trim() ?? '';
      final name = r['name']?.toString().trim() ?? '';
      if (id.isNotEmpty && name.isNotEmpty) {
        options.add(_TableOption(id: id, name: name));
      }
    }

    // Match current table selection by ID or normalized name
    String? matchedId = _selectedTableId;
    String? matchedName = _selectedTableName;
    if (matchedId != null) {
      final found = options.where((t) => t.id == matchedId).firstOrNull;
      if (found != null) {
        matchedName = found.name;
      }
    } else if (matchedName != null && matchedName.isNotEmpty) {
      final lower = matchedName.toLowerCase();
      final found = options
          .where((t) => t.name.toLowerCase() == lower)
          .firstOrNull;
      if (found != null) {
        matchedId = found.id;
        matchedName = found.name;
      }
    }

    // Ensure currently assigned table stays selectable even if absent in list
    if (matchedId != null &&
        matchedName != null &&
        matchedName.isNotEmpty &&
        !options.any((t) => t.id == matchedId)) {
      options.insert(0, _TableOption(id: matchedId, name: matchedName));
    }

    if (!mounted) return;
    setState(() {
      _tables = options;
      _selectedTableId = matchedId;
      _selectedTableName = matchedName;
      _loadingTables = false;
    });
  }

  double get _subtotal =>
      _items.fold<double>(0.0, (sum, i) => sum + i.lineTotal);

  double get _discountInput =>
      (double.tryParse(_discountValueCtrl.text.trim()) ?? 0.0).clamp(0.0, 999999.0);

  double get _discountAmount {
    if (_isNc) return _subtotal;
    if (_discountType == 'percentage') {
      final pct = _discountInput.clamp(0.0, 100.0);
      return (_subtotal * pct / 100.0);
    }
    return _discountInput.clamp(0.0, _subtotal);
  }

  double get _discountPercentage {
    if (_isNc) return 100.0;
    if (_discountType == 'percentage') return _discountInput.clamp(0.0, 100.0);
    if (_subtotal <= 0) return 0.0;
    return ((_discountAmount / _subtotal) * 100.0).clamp(0.0, 100.0);
  }

  double get _totalPayable =>
      _isNc ? 0.0 : (_subtotal - _discountAmount).clamp(0.0, double.infinity);

  String get _shortId {
    final numVal = widget.order['order_number']?.toString().trim();
    if (numVal != null && numVal.isNotEmpty && numVal != 'null') return numVal;
    final raw = widget.order['id']?.toString() ?? '';
    return raw.length > 6 ? raw.substring(0, 6).toUpperCase() : raw.toUpperCase();
  }

  String get _targetLabel {
    if (_isDineIn && _selectedTableName != null && _selectedTableName!.isNotEmpty) {
      return _selectedTableName!.toLowerCase().startsWith('table')
          ? _selectedTableName!
          : 'Table $_selectedTableName';
    }
    final name = _customerNameCtrl.text.trim();
    if (name.isNotEmpty) return name;
    final existing = (widget.order['entity_name'] ??
            widget.order['customer_name'] ??
            'Order')
        .toString()
        .trim();
    return existing.isEmpty ? 'Order' : existing;
  }

  Future<void> _openAddItemPicker() async {
    final picked = await showModalBottomSheet<List<CartItem>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CatalogPickerSheet(
        restaurantId: widget.restaurantId,
        currencySymbol: widget.currencySymbol,
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      for (final ci in picked) {
        final idx = _items.indexWhere(
          (existing) =>
              existing.name.toLowerCase() == ci.name.toLowerCase() &&
              (existing.unitPrice - ci.unitPrice).abs() < 0.01 &&
              existing.notes == ci.notes,
        );
        if (idx >= 0) {
          _items[idx].quantity += ci.quantity;
        } else {
          _items.add(
            _EditableLineItem(
              menuItemId: ci.menuItemId,
              name: ci.name,
              unitPrice: ci.unitPrice,
              quantity: ci.quantity,
              notes: ci.notes,
            ),
          );
        }
      }
    });
  }

  Future<void> _saveChanges() async {
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Order must contain at least one item.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    // Intercept cancel -> hand off to Manager PIN flow
    if (_status == 'cancelled' && _initialStatus != 'cancelled') {
      if (widget.onRequestCancelOrder != null) {
        Navigator.of(context).pop(false);
        widget.onRequestCancelOrder!();
        return;
      }
    }

    final orderId = widget.order['id']?.toString() ?? '';
    if (orderId.isEmpty) return;

    setState(() => _isSaving = true);

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final phone = _phoneCtrl.text.trim();
    final tableNameClean = _isDineIn ? (_selectedTableName?.trim() ?? '') : '';
    final entityName = _isDineIn && tableNameClean.isNotEmpty
        ? (tableNameClean.toLowerCase().startsWith('table')
            ? tableNameClean
            : 'Table $tableNameClean')
        : null;
    final customerName = _isDineIn
        ? (entityName ?? 'Dine-In Guest')
        : (_customerNameCtrl.text.trim().isNotEmpty
            ? _customerNameCtrl.text.trim()
            : 'Takeaway Guest');

    final normalizedOrderType = _isNc
        ? 'nc'
        : (_isDineIn ? 'dine_in' : 'takeaway');

    final cartItems = _items.map((e) => e.toCartItem()).toList();
    final orderItemStrings = OrderPayloadHelper.formatOrderItemStrings(cartItems);
    final kitchenItemsJson = OrderPayloadHelper.buildKitchenItemsJson(cartItems);

    final roundedSubtotal = _round2(_subtotal);
    final roundedDiscount = _round2(_discountAmount);
    final roundedDiscountPct = _round2(_discountPercentage);
    final roundedTotal = _round2(_totalPayable);

    // Safe valid columns ONLY for `orders` (no table_number / notes)
    final orderPayload = <String, dynamic>{
      'customer_name': customerName,
      'Customer_Name': customerName,
      'customer_phone': phone.isEmpty ? null : phone,
      'Customer_MobileNumber': phone.isEmpty ? null : phone,
      'entity_name': entityName,
      'table_id': _isDineIn ? _selectedTableId : null,
      'order_type': normalizedOrderType,
      'items': orderItemStrings,
      'kitchen_items': kitchenItemsJson,
      'original_subtotal': roundedSubtotal,
      'discount_amount': roundedDiscount,
      'discount_percentage': roundedDiscountPct,
      'total': roundedTotal,
      'status': _status,
      'priority': _priority,
      if (_isNc) 'nc_reason': _ncReason.isEmpty ? 'other' : _ncReason,
      'updated_at': nowIso,
      if (_status == 'completed' && _initialStatus != 'completed') ...{
        'completed_at': nowIso,
        'bumped_at': nowIso,
      },
    };

    final isQrOrder = widget.order['is_qr_order'] == true ||
        (widget.order['source'] ?? '').toString().toLowerCase() == 'qr';
    final existingSource = (widget.order['source'] ?? '').toString().trim();
    final kitchenSource = isQrOrder
        ? 'qr'
        : (existingSource.isNotEmpty ? existingSource : 'pos');

    final kitchenPayload = <String, dynamic>{
      'items': kitchenItemsJson,
      'table_number': _isDineIn && tableNameClean.isNotEmpty
          ? (tableNameClean.toLowerCase().startsWith('table ')
              ? tableNameClean.substring(6).trim()
              : tableNameClean)
          : null,
      'source': kitchenSource,
      'customer_name': customerName,
      'customer_phone': phone.isEmpty ? null : phone,
      'order_type': normalizedOrderType,
      'status': _status,
      'priority': _priority,
      if (_isNc) 'nc_reason': _ncReason.isEmpty ? 'other' : _ncReason,
      'updated_at': nowIso,
      if (_status == 'completed')
        'bumped_at': nowIso
      else if (_status == 'pending' ||
          _status == 'preparing' ||
          _status == 'ready')
        'bumped_at': null,
    };

    var savedOnline = false;
    if (ConnectivityService().isOnline.value) {
      try {
        // Parallelize orders + kitchen_orders updates (kitchen error stays non-fatal)
        Future<void> syncKitchen() async {
          try {
            await SupabaseConfig.client
                .from('kitchen_orders')
                .update(kitchenPayload)
                .eq('order_id', orderId);
          } catch (ke) {
            debugPrint('[EditOrderModal] kitchen_orders sync note: $ke');
          }
        }

        await Future.wait<void>([
          SupabaseConfig.client
              .from('orders')
              .update(orderPayload)
              .eq('id', orderId),
          syncKitchen(),
        ]);
        ConnectivityService().reportNetworkSuccess();
        savedOnline = true;
      } catch (e) {
        debugPrint('[EditOrderModal] online update failed, queueing offline: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!savedOnline) {
      await Future.wait<void>([
        OfflineSyncManager().enqueueWrite(
          type: 'order',
          operation: 'update',
          payload: {'id': orderId, ...orderPayload},
        ),
        OfflineSyncManager().enqueueWrite(
          type: 'kitchen_order',
          operation: 'update',
          payload: {'_updateByOrderId': orderId, ...kitchenPayload},
        ),
        if (widget.restaurantId.isNotEmpty)
          OfflineSyncManager().upsertLocalMirror(
            'orders',
            widget.restaurantId,
            {'id': orderId, ...orderPayload},
          ),
      ]);
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    widget.onSaved?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          savedOnline
              ? 'Order #$_shortId updated successfully'
              : 'Order #$_shortId changes queued offline',
        ),
        backgroundColor: AppColors.available,
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final created = DateTime.tryParse(widget.order['created_at']?.toString() ?? '');
    final orderedDate = created != null
        ? DateFormat('MM/dd/yyyy').format(created.toLocal())
        : '';

    final statusItems = <String>{
      'pending',
      'preparing',
      'ready',
      'completed',
      'held',
      'cancelled',
      if (_initialStatus == 'pending_approval') 'pending_approval',
    }.toList();

    return Scaffold(
      backgroundColor: context.bgColor,
      body: Column(
        children: [
          // Gradient header (blue-indigo -> orange)
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xFF2563EB),
                  Color(0xFF4F46E5),
                  Color(0xFFF97316),
                ],
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Edit Order #$_shortId',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        orderedDate.isNotEmpty
                            ? '$_targetLabel · Ordered $orderedDate'
                            : _targetLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
                  icon: const Icon(LucideIcons.x, color: Colors.white, size: 20),
                  tooltip: 'Close',
                ),
              ],
            ),
          ),

          // Scrollable form body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Dine In | Take Away segmented toggle
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _SegmentButton(
                            label: 'Dine In',
                            icon: LucideIcons.utensils,
                            selected: _isDineIn,
                            onTap: () => setState(() => _isDineIn = true),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: _SegmentButton(
                            label: 'Take Away',
                            icon: LucideIcons.shoppingBag,
                            selected: !_isDineIn,
                            onTap: () => setState(() => _isDineIn = false),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // TABLE / CUSTOMER NAME | PHONE NUMBER
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _isDineIn
                            ? _buildTableDropdown(context)
                            : _buildLabeledInput(
                                context,
                                label: 'CUSTOMER NAME',
                                controller: _customerNameCtrl,
                                hint: 'Guest name',
                                icon: LucideIcons.user,
                              ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildLabeledInput(
                          context,
                          label: 'PHONE NUMBER',
                          controller: _phoneCtrl,
                          hint: '10-digit mobile',
                          icon: LucideIcons.phone,
                          keyboardType: TextInputType.phone,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // ITEMS (N) + orange Add Item button
                  Row(
                    children: [
                      Text(
                        'ITEMS (${_items.length})',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                      const Spacer(),
                      ElevatedButton.icon(
                        onPressed: _openAddItemPicker,
                        icon: const Icon(LucideIcons.plus, size: 15),
                        label: const Text('Add Item'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF97316),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          minimumSize: const Size(0, 34),
                          textStyle: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  if (_items.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            LucideIcons.utensilsCrossed,
                            color: context.mutedTextColor,
                            size: 24,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'No items yet. Tap + Add Item to build order.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...List.generate(_items.length, (index) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildItemRow(context, index, _items[index]),
                      );
                    }),

                  const SizedBox(height: 16),

                  // DISCOUNT section
                  Text(
                    'DISCOUNT',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _microLabel(context, 'DISCOUNT TYPE'),
                            const SizedBox(height: 5),
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: context.cardColor,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(color: context.borderColor),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _discountType,
                                  isExpanded: true,
                                  dropdownColor: context.cardColor,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: context.textColor,
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: 'amount',
                                      child: Text('Amount (${widget.currencySymbol})'),
                                    ),
                                    const DropdownMenuItem(
                                      value: 'percentage',
                                      child: Text('Percentage (%)'),
                                    ),
                                  ],
                                  onChanged: _isNc
                                      ? null
                                      : (val) {
                                          if (val != null) {
                                            setState(() => _discountType = val);
                                          }
                                        },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildLabeledInput(
                          context,
                          label: 'DISCOUNT VALUE',
                          controller: _discountValueCtrl,
                          hint: _discountType == 'percentage' ? '0 - 100' : '0',
                          enabled: !_isNc,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Compact edit-only controls: Status & Priority
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _microLabel(context, 'ORDER STATUS'),
                            const SizedBox(height: 5),
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: context.cardColor,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: _status == 'cancelled' &&
                                          _initialStatus != 'cancelled'
                                      ? AppColors.destructive
                                      : context.borderColor,
                                ),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: statusItems.contains(_status)
                                      ? _status
                                      : statusItems.first,
                                  isExpanded: true,
                                  dropdownColor: context.cardColor,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: _status == 'cancelled'
                                        ? AppColors.destructive
                                        : context.textColor,
                                  ),
                                  items: statusItems
                                      .map(
                                        (s) => DropdownMenuItem(
                                          value: s,
                                          child: Text(_statusDisplay(s)),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (val) {
                                    if (val != null) setState(() => _status = val);
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _microLabel(context, 'PRIORITY'),
                            const SizedBox(height: 5),
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: context.cardColor,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(color: context.borderColor),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _priority,
                                  isExpanded: true,
                                  dropdownColor: context.cardColor,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: context.textColor,
                                  ),
                                  items: const [
                                    DropdownMenuItem(value: 'normal', child: Text('Normal')),
                                    DropdownMenuItem(value: 'rush', child: Text('Rush')),
                                    DropdownMenuItem(value: 'vip', child: Text('VIP')),
                                  ],
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _priority = val);
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  if (_status == 'cancelled' && _initialStatus != 'cancelled') ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.destructive.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.destructive.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.shieldAlert,
                            size: 16,
                            color: AppColors.destructive,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Saving will open Manager PIN verification before cancelling.',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.destructive,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (_isNc) ...[
                    const SizedBox(height: 12),
                    _microLabel(context, 'NC REASON'),
                    const SizedBox(height: 5),
                    Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: ncReasons.any((r) => r.value == _ncReason)
                              ? _ncReason
                              : ncReasons.first.value,
                          isExpanded: true,
                          dropdownColor: context.cardColor,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.textColor,
                          ),
                          items: ncReasons
                              .map(
                                (r) => DropdownMenuItem(
                                  value: r.value,
                                  child: Text(r.label),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) setState(() => _ncReason = val);
                          },
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // Summary box
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      children: [
                        _summaryRow(
                          context,
                          'Subtotal',
                          _fmtMoney(_subtotal),
                        ),
                        const SizedBox(height: 6),
                        _summaryRow(
                          context,
                          _isNc ? 'Discount (Non-Chargeable)' : 'Discount',
                          _isNc
                              ? '100% off'
                              : '-${_fmtMoney(_discountAmount)}',
                          valueColor: _discountAmount > 0 || _isNc
                              ? AppColors.available
                              : context.mutedTextColor,
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: Divider(height: 1),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Total payable',
                              style: GoogleFonts.poppins(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                            Text(
                              _fmtMoney(_totalPayable),
                              style: GoogleFonts.poppins(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF2563EB),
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
          ),

          // Sticky footer
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            decoration: BoxDecoration(
              color: context.cardColor,
              border: Border(top: BorderSide(color: context.borderColor)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        side: BorderSide(color: context.borderColor),
                        foregroundColor: context.textColor,
                        textStyle: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: (_isSaving || _items.isEmpty)
                            ? null
                            : const LinearGradient(
                                colors: [Color(0xFF2563EB), Color(0xFFF97316)],
                              ),
                        color: (_isSaving || _items.isEmpty)
                            ? context.surfaceMutedColor
                            : null,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ElevatedButton(
                        onPressed:
                            (_isSaving || _items.isEmpty) ? null : _saveChanges,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          disabledBackgroundColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Save Changes'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableDropdown(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _microLabel(context, 'TABLE'),
        const SizedBox(height: 5),
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: context.borderColor),
          ),
          child: _loadingTables
              ? Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Loading...',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                )
              : DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _tables.any((t) => t.id == _selectedTableId)
                        ? _selectedTableId
                        : null,
                    hint: Text(
                      'Select table',
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                    isExpanded: true,
                    dropdownColor: context.cardColor,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                    items: _tables
                        .map(
                          (t) => DropdownMenuItem<String>(
                            value: t.id,
                            child: Text(
                              t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      final matched =
                          _tables.where((t) => t.id == val).firstOrNull;
                      setState(() {
                        _selectedTableId = matched?.id;
                        _selectedTableName = matched?.name;
                      });
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildLabeledInput(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    required String hint,
    IconData? icon,
    bool enabled = true,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _microLabel(context, label),
        const SizedBox(height: 5),
        SizedBox(
          height: 44,
          child: TextField(
            controller: controller,
            enabled: enabled,
            keyboardType: keyboardType,
            onChanged: onChanged,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.textColor,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: GoogleFonts.inter(
                fontSize: 12.5,
                color: context.mutedTextColor,
              ),
              prefixIcon: icon != null
                  ? Icon(icon, size: 15, color: context.mutedTextColor)
                  : null,
              filled: true,
              fillColor: context.cardColor,
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: context.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: context.borderColor),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildItemRow(
    BuildContext context,
    int index,
    _EditableLineItem item,
  ) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Numbered gradient circle
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2563EB), Color(0xFFF97316)],
              ),
            ),
            child: Text(
              '${index + 1}',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Item name + @price ea + qty stepper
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
                    height: 1.2,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '@${_fmtMoney(item.unitPrice)} ea${item.notes.isNotEmpty ? ' · ${item.notes}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    // - qty + stepper
                    Container(
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: item.quantity <= 1
                                ? null
                                : () => setState(() => item.quantity--),
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Icon(
                                LucideIcons.minus,
                                size: 13,
                                color: item.quantity <= 1
                                    ? context.mutedTextColor.withValues(alpha: 0.4)
                                    : context.textColor,
                              ),
                            ),
                          ),
                          Container(
                            constraints: const BoxConstraints(minWidth: 26),
                            alignment: Alignment.center,
                            child: Text(
                              '${item.quantity}',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(() => item.quantity++),
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Icon(
                                LucideIcons.plus,
                                size: 13,
                                color: context.textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    // Blue line total
                    Text(
                      _fmtMoney(item.lineTotal),
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF2563EB),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Remove X button
          IconButton(
            onPressed: () => setState(() => _items.removeAt(index)),
            icon: Icon(
              LucideIcons.x,
              size: 16,
              color: context.mutedTextColor,
            ),
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            padding: EdgeInsets.zero,
            tooltip: 'Remove item',
          ),
        ],
      ),
    );
  }

  Widget _microLabel(BuildContext context, String text) {
    return Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.45,
        color: context.mutedTextColor,
      ),
    );
  }

  Widget _summaryRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            color: context.mutedTextColor,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueColor ?? context.textColor,
          ),
        ),
      ],
    );
  }

  String _fmtMoney(double amount) {
    final decimals = amount % 1 == 0 ? 0 : 2;
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: widget.currencySymbol,
      decimalDigits: decimals,
    ).format(amount);
  }

  static String _fmtNumInput(double value) {
    return value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(2);
  }

  static double _round2(double value) => (value * 100).roundToDouble() / 100;

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '0') ?? 0.0;
  }

  static String _statusDisplay(String status) {
    switch (status) {
      case 'pending_approval':
        return 'QR Pending';
      case 'pending':
        return 'Pending';
      case 'preparing':
        return 'Preparing';
      case 'ready':
        return 'Ready';
      case 'completed':
        return 'Completed';
      case 'held':
        return 'Held';
      case 'cancelled':
        return 'Cancelled';
      default:
        return status.toUpperCase();
    }
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? context.cardColor : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? const Color(0xFF2563EB) : context.mutedTextColor,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? context.textColor : context.mutedTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Searchable menu catalog picker powered by `PosCatalogRepository.loadCatalog`.
class _CatalogPickerSheet extends StatefulWidget {
  const _CatalogPickerSheet({
    required this.restaurantId,
    required this.currencySymbol,
  });

  final String restaurantId;
  final String currencySymbol;

  @override
  State<_CatalogPickerSheet> createState() => _CatalogPickerSheetState();
}

class _CatalogPickerSheetState extends State<_CatalogPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<MenuItem> _catalog = [];
  bool _loading = true;
  String _selectedCategory = 'All';
  final Map<String, CartItem> _picked = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final items = await PosCatalogRepository.loadCatalog(widget.restaurantId);
    if (!mounted) return;
    setState(() {
      _catalog = items.where((m) => m.isAvailable).toList();
      _loading = false;
    });
  }

  List<String> get _categories {
    final cats = <String>{'All'};
    for (final m in _catalog) {
      if (m.category.trim().isNotEmpty) cats.add(m.category.trim());
    }
    return cats.toList();
  }

  List<MenuItem> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _catalog.where((m) {
      if (_selectedCategory != 'All' && m.category.trim() != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        return m.name.toLowerCase().contains(q) ||
            m.category.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  int get _pickedTotalQty =>
      _picked.values.fold(0, (sum, item) => sum + item.quantity);

  void _addItem(MenuItem item, {MenuItemSizeVariant? variant}) {
    final label = variant != null ? '${item.name} (${variant.name})' : item.name;
    final price = variant != null ? variant.price : item.price;
    final lineMenuItemId =
        variant != null ? '${item.id}__${variant.id}' : item.id;
    final key = '${item.id}_${variant?.id ?? 'base'}';
    setState(() {
      if (_picked.containsKey(key)) {
        final cur = _picked[key]!;
        _picked[key] = cur.copyWith(quantity: cur.quantity + 1);
      } else {
        _picked[key] = CartItem(
          id: key,
          menuItemId: lineMenuItemId,
          name: label,
          price: price,
          quantity: 1,
        );
      }
    });
  }

  Future<void> _onTapItem(MenuItem item) async {
    if (item.variants.isNotEmpty) {
      final chosen = await showDialog<MenuItemSizeVariant>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(
            'Select size · ${item.name}',
            style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          children: item.variants
              .map(
                (v) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, v),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(v.name, style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
                      Text(
                        '${widget.currencySymbol}${v.price.toStringAsFixed(v.price % 1 == 0 ? 0 : 2)}',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF2563EB),
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      );
      if (chosen != null) _addItem(item, variant: chosen);
      return;
    }
    _addItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Container(
        decoration: BoxDecoration(
          color: context.bgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            // Handle & header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Add Menu Items',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, size: 19),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search menu items...',
                  prefixIcon: const Icon(LucideIcons.search, size: 17),
                  isDense: true,
                  filled: true,
                  fillColor: context.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            if (!_loading && _categories.length > 1)
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _categories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (ctx, i) {
                    final cat = _categories[i];
                    final active = cat == _selectedCategory;
                    return ChoiceChip(
                      label: Text(cat),
                      selected: active,
                      onSelected: (_) => setState(() => _selectedCategory = cat),
                      selectedColor: const Color(0xFF0F172A),
                      labelStyle: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: active ? Colors.white : context.textColor,
                      ),
                      visualDensity: VisualDensity.compact,
                    );
                  },
                ),
              ),

            const SizedBox(height: 8),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                      ? Center(
                          child: Text(
                            'No matching menu items found.',
                            style: GoogleFonts.inter(color: context.mutedTextColor),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 7),
                          itemBuilder: (ctx, i) {
                            final item = items[i];
                            final pickedCount = _picked.entries
                                .where((e) => e.value.menuItemIdBase == item.id)
                                .fold(0, (s, e) => s + e.value.quantity);

                            return InkWell(
                              onTap: () => _onTapItem(item),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: context.cardColor,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: pickedCount > 0
                                        ? const Color(0xFFF97316)
                                        : context.borderColor,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: item.isVeg
                                              ? AppColors.vegGreen
                                              : AppColors.nonVegRed,
                                          width: 1.5,
                                        ),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      alignment: Alignment.center,
                                      child: Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: item.isVeg
                                              ? AppColors.vegGreen
                                              : AppColors.nonVegRed,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.poppins(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: context.textColor,
                                            ),
                                          ),
                                          Text(
                                            item.variants.isNotEmpty
                                                ? '${item.category} · ${item.variants.length} sizes'
                                                : item.category,
                                            style: GoogleFonts.inter(
                                              fontSize: 11,
                                              color: context.mutedTextColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${widget.currencySymbol}${item.price.toStringAsFixed(item.price % 1 == 0 ? 0 : 2)}',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF2563EB),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: pickedCount > 0
                                            ? const Color(0xFFF97316)
                                            : context.surfaceMutedColor,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        pickedCount > 0 ? '+$pickedCount' : 'Add',
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: pickedCount > 0
                                              ? Colors.white
                                              : context.textColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),

            // Confirm selection button
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: context.cardColor,
                border: Border(top: BorderSide(color: context.borderColor)),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _picked.isEmpty
                        ? null
                        : () => Navigator.pop(context, _picked.values.toList()),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF97316),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(
                      _picked.isEmpty
                          ? 'Select items to add'
                          : 'Add $_pickedTotalQty ${_pickedTotalQty == 1 ? 'Item' : 'Items'} to Order',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
