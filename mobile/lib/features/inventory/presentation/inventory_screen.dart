import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_theme.dart';
import '../data/bill_matching_utils.dart';
import '../data/inventory_service.dart';
import '../models/inventory_item_model.dart';
import 'barcode_scanner_dialog.dart';
import 'widgets/bill_extracted_data_dialog.dart';
import 'widgets/bill_upload_dialog.dart';
import 'widgets/inventory_alerts_tab.dart';
import 'widgets/inventory_extra_tabs.dart';
import 'widgets/inventory_item_detail_sheet.dart';
import 'widgets/inventory_item_form_dialog.dart';
import 'widgets/inventory_stocktake_tab.dart';
import 'widgets/purchase_orders_tab.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _searchCtrl = TextEditingController();
  String _activeTab = 'overview'; // overview, alerts, stocktake, po, suggest, lots, history, wastage
  String _categoryFilter = 'all';
  bool _showLowStockOnly = false;

  List<InventoryItem> _items = [];
  List<InventoryAlertModel> _alerts = [];
  List<PurchaseOrderModel> _purchaseOrders = [];
  List<SupplierModel> _suppliers = [];
  List<InventoryLotModel> _allLots = [];
  List<InventoryTransactionModel> _transactions = [];

  bool _loadingItems = true;
  bool _loadingAlerts = false;
  bool _loadingPo = false;
  bool _loadingLots = false;
  bool _loadingTx = false;

  RealtimeChannel? _channel;
  Timer? _debounce;
  Timer? _resubscribeTimer;
  bool _channelHealthy = false;
  int _resubscribeAttempt = 0;

  @override
  void initState() {
    super.initState();
    ConnectivityService().wakeRevision.addListener(_onWake);
    _loadCore();
    _setupRealtime();
  }

  @override
  void dispose() {
    ConnectivityService().wakeRevision.removeListener(_onWake);
    _searchCtrl.dispose();
    _debounce?.cancel();
    _resubscribeTimer?.cancel();
    _disposeChannel();
    super.dispose();
  }

  String? get _restaurantId => AccessController().restaurantId;

  String get _restaurantName {
    final name = AccessController().restaurantName?.trim() ?? '';
    return name.isNotEmpty ? name : 'SwadeshiPOS';
  }

  void _disposeChannel() {
    final ch = _channel;
    _channel = null;
    _channelHealthy = false;
    if (ch != null) {
      try {
        SupabaseConfig.client.removeChannel(ch);
      } catch (_) {
        try {
          ch.unsubscribe();
        } catch (_) {}
      }
    }
  }

  void _onWake() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (!_channelHealthy || _channel == null) {
      _resubscribeTimer?.cancel();
      _resubscribeAttempt = 0;
      _setupRealtime();
    }
    _loadCore(silent: true);
  }

  void _scheduleResubscribe() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (_resubscribeTimer?.isActive ?? false) return;
    const delays = [2, 5, 15];
    final sec = delays[_resubscribeAttempt.clamp(0, delays.length - 1)];
    _resubscribeAttempt++;
    _resubscribeTimer = Timer(Duration(seconds: sec), () {
      if (!mounted || !ConnectivityService().isOnline.value) return;
      _setupRealtime();
    });
  }

  void _setupRealtime() {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    _resubscribeTimer?.cancel();
    _disposeChannel();
    try {
      late final RealtimeChannel ch;
      final filter = PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'restaurant_id',
        value: rid,
      );
      ch = SupabaseConfig.client
          .channel('inventory:live:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'inventory_items',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload();
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'inventory_alerts',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload(alerts: true);
            },
          );
      _channel = ch;
      ch.subscribe((status, error) {
        if (!mounted || !identical(_channel, ch)) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          _channelHealthy = true;
          _resubscribeAttempt = 0;
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          _channelHealthy = false;
          _scheduleResubscribe();
        }
      });
    } catch (_) {
      _channelHealthy = false;
      _scheduleResubscribe();
    }
  }

  void _scheduleReload({bool alerts = false}) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      _loadItems(silent: true);
      if (alerts || _activeTab == 'alerts') _loadAlerts(silent: true);
    });
  }

  Future<void> _loadCore({bool silent = false}) async {
    await Future.wait([
      _loadItems(silent: silent),
      _loadAlerts(silent: silent),
      _loadSuppliers(),
    ]);
  }

  Future<void> _loadItems({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) {
      if (mounted) setState(() => _loadingItems = false);
      return;
    }
    if (!silent) setState(() => _loadingItems = true);
    final res = await InventoryService.fetchInventoryItems(rid);
    if (!mounted) return;
    setState(() {
      _items = res.items;
      _loadingItems = false;
    });
    if (_items.any((i) => i.isLowStock)) {
      InventoryService.triggerCheckLowStock(rid);
    }
  }

  Future<void> _loadAlerts({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent) setState(() => _loadingAlerts = true);
    try {
      final list = await InventoryService.fetchAlerts(rid);
      if (!mounted) return;
      setState(() {
        _alerts = list;
        _loadingAlerts = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingAlerts = false);
    }
  }

  Future<void> _loadSuppliers() async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      final list = await InventoryService.fetchSuppliers(rid);
      if (mounted) setState(() => _suppliers = list);
    } catch (_) {}
  }

  Future<void> _loadPurchaseOrders({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent) setState(() => _loadingPo = true);
    try {
      final list = await InventoryService.fetchPurchaseOrders(rid);
      if (!mounted) return;
      setState(() {
        _purchaseOrders = list;
        _loadingPo = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPo = false);
    }
  }

  Future<void> _loadAllLots({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent) setState(() => _loadingLots = true);
    try {
      final list = await InventoryService.fetchAllLots(rid);
      if (!mounted) return;
      setState(() {
        _allLots = list;
        _loadingLots = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingLots = false);
    }
  }

  Future<void> _loadTransactions({bool silent = false, String? type}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent) setState(() => _loadingTx = true);
    try {
      final list = await InventoryService.fetchTransactions(
        rid,
        typeFilter: type,
      );
      if (!mounted) return;
      setState(() {
        _transactions = list;
        _loadingTx = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingTx = false);
    }
  }

  void _selectTab(String tab) {
    setState(() => _activeTab = tab);
    if (tab == 'alerts') _loadAlerts();
    if (tab == 'po') {
      _loadPurchaseOrders();
      _loadSuppliers();
    }
    if (tab == 'lots') _loadAllLots();
    if (tab == 'history') _loadTransactions();
    if (tab == 'wastage') _loadTransactions(type: 'waste');
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : const Color(0xFF0F172A),
      ),
    );
  }

  Future<void> _openBillUpload() async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    await BillUploadDialog.show(
      context,
      onDataExtracted: (data) {
        BillExtractedDataDialog.show(
          context,
          extractedData: data,
          restaurantId: rid,
          existingItems: _items,
          existingSuppliers: _suppliers,
          onSaved: () {
            _loadCore(silent: true);
            if (_activeTab == 'po') _loadPurchaseOrders(silent: true);
            if (_activeTab == 'lots') _loadAllLots(silent: true);
            if (_activeTab == 'history') _loadTransactions(silent: true);
          },
        );
      },
    );
  }

  Future<void> _scanBarcode({InventoryItem? bindToItem}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const BarcodeScannerDialog(),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;

    if (bindToItem != null) {
      await InventoryService.bindBarcode(
        restaurantId: rid,
        barcode: code.trim(),
        itemId: bindToItem.id,
      );
      _toast('Barcode linked to ${bindToItem.name}');
      await _loadItems(silent: true);
      return;
    }

    InventoryItem? matched;
    for (final it in _items) {
      if (it.barcode == code.trim() ||
          it.name.toLowerCase() == code.trim().toLowerCase() ||
          it.id == code.trim()) {
        matched = it;
        break;
      }
    }
    if (matched != null) {
      _openItemDetail(matched);
    } else {
      setState(() {
        _activeTab = 'overview';
        _searchCtrl.text = code.trim();
      });
      _toast('No item linked to "$code". Use item menu -> Link Barcode.');
    }
  }

  Future<void> _openItemForm({
    required InventoryFormMode mode,
    InventoryItem? item,
  }) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;

    await InventoryItemFormDialog.show(
      context,
      mode: mode,
      existingItem: item,
      allItems: _items,
      onSubmit: ({
        required name,
        required category,
        required quantity,
        required unit,
        reorderLevel,
        required costPerUnit,
        expiryDate,
        isHomemade = false,
        rawMaterials = const [],
      }) async {
        if (mode == InventoryFormMode.edit && item != null) {
          await InventoryService.updateItem(
            itemId: item.id,
            name: name,
            category: category,
            quantity: quantity,
            unit: unit,
            reorderLevel: reorderLevel,
            costPerUnit: costPerUnit,
          );
          _toast('Updated "$name".');
        } else if (mode == InventoryFormMode.addStock && item != null) {
          await InventoryService.addStockBatch(
            restaurantId: rid,
            item: item,
            addQty: quantity,
            unitCost: costPerUnit,
            expiryDate: expiryDate,
          );
          _toast('New batch added to "${item.name}".');
        } else if (isHomemade && rawMaterials.isNotEmpty) {
          final res = await InventoryService.createHomemadeItem(
            restaurantId: rid,
            name: name,
            category: category,
            outputQty: quantity,
            outputUnit: unit,
            reorderLevel: reorderLevel,
            overrideCostPerUnit: costPerUnit > 0 ? costPerUnit : null,
            materials: rawMaterials,
          );
          _toast(
            res.wastageQty > 0
                ? 'Produced "$name" (wastage: ${BillMatchingUtils.formatQty(res.wastageQty)} $unit).'
                : 'Produced "$name" & deducted raw materials.',
          );
        } else {
          final dup = _items.where(
            (i) => i.name.toLowerCase().trim() == name.toLowerCase().trim(),
          );
          if (dup.isNotEmpty) {
            await InventoryService.addStockBatch(
              restaurantId: rid,
              item: dup.first,
              addQty: quantity,
              unitCost: costPerUnit,
              expiryDate: expiryDate,
            );
            _toast('Added batch to existing "${dup.first.name}".');
          } else {
            await InventoryService.createItem(
              restaurantId: rid,
              name: name,
              category: category,
              quantity: quantity,
              unit: unit,
              reorderLevel: reorderLevel,
              costPerUnit: costPerUnit,
              expiryDate: expiryDate,
            );
            _toast('Added "$name" to inventory.');
          }
        }
        await _loadItems(silent: true);
      },
    );
  }

  void _openItemDetail(InventoryItem item) {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    InventoryItemDetailSheet.show(
      context,
      item: item,
      restaurantId: rid,
      onAddStock: () => _openItemForm(
        mode: InventoryFormMode.addStock,
        item: item,
      ),
      onEdit: () => _openItemForm(
        mode: InventoryFormMode.edit,
        item: item,
      ),
      onDelete: () => _confirmDeleteItem(item),
      onChanged: () => _loadItems(silent: true),
    );
  }

  Future<void> _confirmDeleteItem(InventoryItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Item'),
        content: Text(
          'Delete "${item.name}" and its linked batches/transactions?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await InventoryService.deleteItem(item.id);
      _toast('Deleted "${item.name}".');
      await _loadItems(silent: true);
    } catch (e) {
      _toast('Delete failed: $e', isError: true);
    }
  }

  Future<void> _exportCsv(String label) async {
    final csv = BillMatchingUtils.buildInventoryCsv(_filteredItems);
    await Clipboard.setData(ClipboardData(text: csv));
    _toast('$label copied to clipboard (${_filteredItems.length} items).');
  }

  Map<String, List<InventoryItem>> get _groupedByCategory {
    final map = <String, List<InventoryItem>>{};
    for (final it in _items) {
      final cat = it.category.isNotEmpty ? it.category : 'Other';
      map.putIfAbsent(cat, () => []).add(it);
    }
    return map;
  }

  List<InventoryItem> get _filteredItems {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _items.where((it) {
      final matchSearch = q.isEmpty ||
          it.name.toLowerCase().contains(q) ||
          it.category.toLowerCase().contains(q) ||
          (it.barcode?.toLowerCase().contains(q) ?? false);
      final matchCat =
          _categoryFilter == 'all' || it.category == _categoryFilter;
      final matchLow = !_showLowStockOnly || it.isLowStock;
      return matchSearch && matchCat && matchLow;
    }).toList();
  }

  IconData _categoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'vegetables':
        return LucideIcons.carrot;
      case 'fruits':
        return LucideIcons.apple;
      case 'groceries':
        return LucideIcons.shoppingBag;
      case 'dairy':
        return LucideIcons.milk;
      case 'beverages':
        return LucideIcons.coffee;
      default:
        return LucideIcons.box;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.bgDark : const Color(0xFFF5FAF8);
    final grouped = _groupedByCategory;
    final lowCount = _items.where((i) => i.isLowStock).length;
    final totalValue = _items.fold<double>(0, (s, i) => s + i.totalValuation);
    final valueLabel = totalValue >= 100000
        ? '₹${(totalValue / 1000).toStringAsFixed(1)}k'
        : '₹${totalValue.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _loadCore(silent: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                sliver: SliverList.list(
                  children: [
                    _buildHeaderCard(
                      totalItems: _items.length,
                      lowCount: lowCount,
                      typesCount: grouped.length,
                      valueLabel: valueLabel,
                    ),
                    const SizedBox(height: 12),
                    _buildIconTabBar(),
                    const SizedBox(height: 14),
                    _buildTabBody(grouped, lowCount),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard({
    required int totalItems,
    required int lowCount,
    required int typesCount,
    required String valueLabel,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark
              ? const Color(0xFF065F46)
              : const Color(0xFFA7F3D0),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.14 : 0.10),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                  ),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(LucideIcons.package,
                    color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Inventory',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      _restaurantName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _openBillUpload,
                icon: const Icon(LucideIcons.upload,
                    size: 18, color: Color(0xFF6D28D9)),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFEDE9FE),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                tooltip: 'Upload / Scan Bill (AI)',
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                onPressed: () => _openItemForm(mode: InventoryFormMode.add),
                icon: const Icon(LucideIcons.plus, size: 15),
                label: const Text('Item'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(LucideIcons.moreVertical,
                    size: 19, color: context.mutedTextColor),
                onSelected: (v) {
                  if (v == 'excel') _exportCsv('Inventory CSV (Excel)');
                  if (v == 'pdf') _exportCsv('Inventory Summary Report');
                  if (v == 'barcode') _scanBarcode();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'excel',
                    child: Row(
                      children: [
                        Icon(LucideIcons.fileSpreadsheet,
                            size: 16, color: Color(0xFF16A34A)),
                        SizedBox(width: 8),
                        Text('Export Excel'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'pdf',
                    child: Row(
                      children: [
                        Icon(LucideIcons.fileText,
                            size: 16, color: Color(0xFFDC2626)),
                        SizedBox(width: 8),
                        Text('Export PDF'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'barcode',
                    child: Row(
                      children: [
                        Icon(LucideIcons.scanLine,
                            size: 16, color: Color(0xFF4F46E5)),
                        SizedBox(width: 8),
                        Text('Scan Barcode'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 4-stat micro bar
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.surfaceMutedDark
                  : const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark
                    ? AppColors.borderDark
                    : const Color(0xFFD1FAE5),
              ),
            ),
            child: Row(
              children: [
                _microStat('TOTAL', '$totalItems', const Color(0xFF059669)),
                const SizedBox(width: 6),
                _microStat(
                  'LOW',
                  '$lowCount',
                  _showLowStockOnly
                      ? Colors.white
                      : (lowCount > 0
                          ? const Color(0xFFDC2626)
                          : context.mutedTextColor),
                  bg: _showLowStockOnly ? const Color(0xFFEF4444) : null,
                  onTap: () => setState(() {
                    _showLowStockOnly = !_showLowStockOnly;
                    _activeTab = 'overview';
                  }),
                ),
                const SizedBox(width: 6),
                _microStat('TYPES', '$typesCount', const Color(0xFF2563EB)),
                const SizedBox(width: 6),
                _microStat('VALUE', valueLabel, const Color(0xFF6D28D9)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _microStat(
    String label,
    String value,
    Color labelColor, {
    Color? bg,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            color: bg ?? (isDark ? AppColors.cardDark : Colors.white),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: labelColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: bg != null ? Colors.white : context.textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIconTabBar() {
    const tabs = [
      (id: 'overview', icon: LucideIcons.package, label: 'Stock'),
      (id: 'alerts', icon: LucideIcons.bell, label: 'Alerts'),
      (id: 'stocktake', icon: LucideIcons.fileText, label: 'Audit'),
      (id: 'po', icon: LucideIcons.shoppingCart, label: 'POs'),
      (id: 'suggest', icon: LucideIcons.barChart3, label: 'Suggest'),
      (id: 'lots', icon: LucideIcons.layers, label: 'Lots'),
      (id: 'history', icon: LucideIcons.history, label: 'History'),
      (id: 'wastage', icon: LucideIcons.trendingDown, label: 'Waste'),
    ];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: tabs.map((t) {
            final active = _activeTab == t.id;
            return Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: () => _selectTab(t.id),
                borderRadius: BorderRadius.circular(12),
                child: Ink(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    gradient: active
                        ? const LinearGradient(
                            colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    t.icon,
                    size: 18,
                    color: active ? Colors.white : context.mutedTextColor,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTabBody(
    Map<String, List<InventoryItem>> grouped,
    int lowCount,
  ) {
    switch (_activeTab) {
      case 'alerts':
        return InventoryAlertsTab(
          alerts: _alerts,
          isLoading: _loadingAlerts,
          onDismissOne: (id) async {
            await InventoryService.dismissAlert(id);
            await _loadAlerts(silent: true);
          },
          onDismissAll: () async {
            final rid = _restaurantId;
            if (rid == null) return;
            await InventoryService.dismissAllAlerts(rid);
            await _loadAlerts(silent: true);
          },
        );
      case 'stocktake':
        return InventoryStocktakeTab(
          items: _items,
          onProcessAdjustments: (actuals) async {
            final rid = _restaurantId;
            if (rid == null) return;
            await InventoryService.processStocktakeAdjustments(
              restaurantId: rid,
              items: _items,
              actualCounts: actuals,
            );
            _toast('Stocktake adjustments applied!');
            await _loadItems(silent: true);
          },
        );
      case 'po':
        return PurchaseOrdersTab(
          purchaseOrders: _purchaseOrders,
          suppliers: _suppliers,
          inventoryItems: _items,
          restaurantId: _restaurantId ?? '',
          isLoading: _loadingPo,
          onUploadBillAi: _openBillUpload,
          onChanged: () {
            _loadPurchaseOrders(silent: true);
            _loadItems(silent: true);
          },
        );
      case 'suggest':
        return InventorySuggestionsTab(
          items: _items,
          onAddStock: (it) =>
              _openItemForm(mode: InventoryFormMode.addStock, item: it),
        );
      case 'lots':
        return InventoryLotsTab(
          lots: _allLots,
          isLoading: _loadingLots,
        );
      case 'history':
        return InventoryTransactionsTab(
          transactions: _transactions,
          isLoading: _loadingTx,
          title: 'Transaction History',
        );
      case 'wastage':
        return InventoryTransactionsTab(
          transactions: _transactions,
          isLoading: _loadingTx,
          title: 'Wastage Report',
        );
      default:
        return _buildOverviewTab(grouped, lowCount);
    }
  }

  Widget _buildOverviewTab(
    Map<String, List<InventoryItem>> grouped,
    int lowCount,
  ) {
    final filtered = _filteredItems;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search row + barcode + upload + menu
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 17),
                  hintText: 'Search items...',
                  suffixIcon: IconButton(
                    icon: const Icon(LucideIcons.scanLine, size: 18),
                    tooltip: 'Scan Barcode',
                    onPressed: () => _scanBarcode(),
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: context.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: border),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: _openBillUpload,
              borderRadius: BorderRadius.circular(13),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF141B41),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(LucideIcons.upload,
                    color: Colors.white, size: 18),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Category dropdown | Low Stock toggle
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: grouped.containsKey(_categoryFilter)
                    ? _categoryFilter
                    : 'all',
                isExpanded: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(
                    LucideIcons.filter,
                    size: 15,
                    color: Color(0xFF10B981),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  filled: true,
                  fillColor: context.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'all',
                    child: Text('All Categories'),
                  ),
                  ...grouped.keys.map(
                    (c) => DropdownMenuItem(value: c, child: Text(c)),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _categoryFilter = v);
                },
              ),
            ),
            const SizedBox(width: 10),
            InkWell(
              onTap: () =>
                  setState(() => _showLowStockOnly = !_showLowStockOnly),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: _showLowStockOnly
                      ? const Color(0xFFEF4444)
                      : context.cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _showLowStockOnly ? const Color(0xFFEF4444) : border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.alertTriangle,
                      size: 15,
                      color: _showLowStockOnly
                          ? Colors.white
                          : const Color(0xFFEF4444),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Low Stock',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _showLowStockOnly
                            ? Colors.white
                            : context.textColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _showLowStockOnly
                            ? Colors.white.withValues(alpha: 0.25)
                            : const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$lowCount',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Category pills
        if (grouped.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: grouped.entries.map((entry) {
                final active = _categoryFilter == entry.key;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => setState(() {
                      _categoryFilter = active ? 'all' : entry.key;
                    }),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFFECFDF5)
                            : context.cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: active
                              ? const Color(0xFF6EE7B7)
                              : border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _categoryIcon(entry.key),
                            size: 14,
                            color: active
                                ? const Color(0xFF059669)
                                : const Color(0xFF4F46E5),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            entry.key,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? const Color(0xFF059669)
                                  : context.textColor,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${entry.value.length}',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        const SizedBox(height: 12),

        if (_loadingItems)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(36),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Center(
              child: Text(
                'No inventory items found.',
                style: GoogleFonts.inter(color: context.mutedTextColor),
              ),
            ),
          )
        else
          ...filtered.map((item) => _buildItemRow(item, border)),
      ],
    );
  }

  Widget _buildItemRow(InventoryItem item, Color border) {
    final isLow = item.isLowStock;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _openItemDetail(item),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isLow
                  ? const Color(0xFFFCA5A5)
                  : border,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isLow
                        ? const [Color(0xFFEF4444), Color(0xFFE11D48)]
                        : const [Color(0xFF10B981), Color(0xFF0D9488)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _categoryIcon(item.category),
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
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD1FAE5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            item.category,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF047857),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '₹${BillMatchingUtils.formatQty(item.costPerUnit)}/${item.unit}',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    BillMatchingUtils.formatQty(item.quantity),
                    style: GoogleFonts.poppins(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: isLow
                          ? const Color(0xFFDC2626)
                          : context.textColor,
                    ),
                  ),
                  Text(
                    item.unit.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
              PopupMenuButton<String>(
                icon: Icon(LucideIcons.moreVertical,
                    size: 18, color: context.mutedTextColor),
                onSelected: (v) {
                  if (v == 'detail') _openItemDetail(item);
                  if (v == 'add_stock') {
                    _openItemForm(
                      mode: InventoryFormMode.addStock,
                      item: item,
                    );
                  }
                  if (v == 'edit') {
                    _openItemForm(mode: InventoryFormMode.edit, item: item);
                  }
                  if (v == 'barcode') _scanBarcode(bindToItem: item);
                  if (v == 'delete') _confirmDeleteItem(item);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'detail',
                    child: Text('View Lots & Details'),
                  ),
                  PopupMenuItem(
                    value: 'add_stock',
                    child: Text('Add Stock / Batch'),
                  ),
                  PopupMenuItem(value: 'edit', child: Text('Edit Item')),
                  PopupMenuItem(
                    value: 'barcode',
                    child: Text('Link Barcode'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Delete',
                      style: TextStyle(color: AppColors.destructive),
                    ),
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
