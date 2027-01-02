import 'dart:async';
import 'package:flutter/foundation.dart';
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
import '../../../core/offline/order_payload_helper.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/table_shift_service.dart';
import '../../../core/services/whatsapp_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart'
    show GstRegistrationMode, getDocumentTitle, isMeaningfulGstin;
import '../bloc/cart_bloc.dart';
import '../data/pos_catalog_repository.dart';
import '../data/qsr_order_checkout_service.dart';
import '../models/pos_models.dart';
import 'cart_drawer.dart';
import 'payment_dialog.dart';
import 'widgets/held_orders_sheet.dart';
import 'widgets/modifier_dialog.dart';
import 'widgets/qsr_active_orders_sheet.dart';
import 'widgets/qsr_custom_item_dialog.dart';
import 'widgets/qsr_menu_grid_view.dart';
import 'widgets/qsr_mode_selector.dart';
import 'widgets/qsr_past_orders_sheet.dart';
import 'widgets/qsr_quick_menu_popover.dart';
import 'widgets/qsr_table_card.dart';
import 'widgets/size_variant_picker_sheet.dart';

enum OrderMode { dineIn, takeaway, delivery, nc }

class QuickServePosScreen extends StatefulWidget {
  const QuickServePosScreen({super.key});

  @override
  State<QuickServePosScreen> createState() => _QuickServePosScreenState();
}

class _QuickServePosScreenState extends State<QuickServePosScreen> {
  static const _uuid = Uuid();
  final QsrOrderCheckoutService _checkoutService = QsrOrderCheckoutService();
  final currencyFormatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  OrderMode _selectedMode = OrderMode.dineIn;
  String? _activeTableName;
  String? _activeTableId;
  String? get activeTableId => _activeTableId;

  // Tables state
  List<Map<String, dynamic>> _tables = [];
  bool _isLoadingTables = false;
  String? _recallingTableId;

  // Live revenue & order counts
  double _todaysRevenue = 0.0;
  int _activeOrdersCount = 0;
  int _pastOrdersCount = 0;
  Map<String, int> _activeModeCounts = const {};
  bool _soundEnabled = true;

  // Catalog state
  String _selectedCategory = 'All';
  String _searchQuery = '';
  List<MenuItem> _catalog = [];
  bool _isLoadingCatalog = false;
  String? _catalogError;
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
    _cartBloc = context.read<CartBloc>();
    _syncGstConfigFromAccess();
    AccessController().addListener(_syncGstConfigFromAccess);
    ConnectivityService().wakeRevision.addListener(_onWake);
    _loadTablesFromDb();
    _loadCatalogFromDb();
    _refreshRevenueAndCounts();
  }

  @override
  void dispose() {
    AccessController().removeListener(_syncGstConfigFromAccess);
    ConnectivityService().wakeRevision.removeListener(_onWake);
    super.dispose();
  }

  void _onWake() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    _loadTablesFromDb(silent: true);
    _refreshRevenueAndCounts();
  }

  String _modeKey(OrderMode mode) {
    switch (mode) {
      case OrderMode.dineIn:
        return 'dine_in';
      case OrderMode.takeaway:
        return 'takeaway';
      case OrderMode.delivery:
        return 'delivery';
      case OrderMode.nc:
        return 'nc';
    }
  }

  OrderMode _modeFromKey(String raw) {
    switch (QsrModeSelector.normalizeMode(raw)) {
      case 'takeaway':
        return OrderMode.takeaway;
      case 'delivery':
        return OrderMode.delivery;
      case 'nc':
        return OrderMode.nc;
      case 'dine_in':
      default:
        return OrderMode.dineIn;
    }
  }

  String get _restaurantLabel {
    final name = AccessController().restaurantName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'SwadeshiPOS';
  }

  /// Checks whether a kitchen_order matches a table by BOTH `table_number` AND
  /// `source` (case-insensitive trimmed with bare `Table X` fallback).
  bool _kotMatchesTable(Map<String, dynamic> kot, String tableName) {
    final norm = tableName.trim().toLowerCase();
    if (norm.isEmpty) return false;
    final bare = norm.replaceFirst(RegExp(r'^table\s+'), '').trim();
    final tn = (kot['table_number'] ?? '').toString().trim().toLowerCase();
    final tnBare = tn.replaceFirst(RegExp(r'^table\s+'), '').trim();
    final src = (kot['source'] ?? '').toString().trim().toLowerCase();

    final tableNumberMatch = tn.isNotEmpty &&
        (tn == norm || tn == 'table $bare' || tn == bare || tnBare == bare);
    final sourceMatch = src.isNotEmpty &&
        (src == norm ||
            src == 'table $bare' ||
            src == 'qsr-$norm' ||
            src == 'qsr-table $bare' ||
            src == 'qsr-$bare' ||
            src == 'pos-$norm' ||
            src == 'pos-table $bare' ||
            src == 'pos-$bare' ||
            src == 'dine_in-$norm' ||
            src == 'dine_in-$bare' ||
            src == 'dine-in-$norm' ||
            src == 'dine-in-$bare');
    return tableNumberMatch || sourceMatch;
  }

  bool _isParentOrderClosed(Map<String, dynamic> po) {
    final st = (po['status'] ?? '').toString().trim().toLowerCase();
    final ps = (po['payment_status'] ?? '').toString().trim().toLowerCase();
    final hasPm = (po['payment_method'] ?? '').toString().trim().isNotEmpty;
    return st == 'completed' ||
        st == 'cancelled' ||
        st == 'nc' ||
        (st == 'pending' &&
            (ps == 'paid' || ps == 'completed' || ps == 'refunded') &&
            hasPm);
  }

  Future<Set<String>> _fetchClosedParentOrderIds(
    List<Map<String, dynamic>> tickets,
  ) async {
    final linkedIds = tickets
        .map((o) => o['order_id']?.toString().trim() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (linkedIds.isEmpty || !ConnectivityService().isOnline.value) {
      return const <String>{};
    }

    try {
      final parentRows = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('orders')
            .select('id, status, payment_status, payment_method')
            .inFilter('id', linkedIds),
      );
      final closed = <String>{};
      for (final raw in parentRows) {
        final po = Map<String, dynamic>.from(raw);
        if (_isParentOrderClosed(po)) {
          final id = po['id']?.toString().trim() ?? '';
          if (id.isNotEmpty) closed.add(id);
        }
      }
      return closed;
    } catch (e) {
      debugPrint('[QuickServePosScreen] Parent orders check note: $e');
      return const <String>{};
    }
  }

  Future<void> _refreshRevenueAndCounts() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    try {
      final results = await Future.wait<dynamic>([
        _checkoutService.fetchTodayRevenue(rid),
        _checkoutService.fetchActiveOrders(rid, dateFilter: 'today'),
        _checkoutService.fetchPastOrders(rid, dateFilter: 'today'),
      ]);
      if (!mounted) return;
      final revenue = results[0] as double;
      final activeRows = results[1] as List<Map<String, dynamic>>;
      final pastRows = results[2] as List<Map<String, dynamic>>;

      final modeCounts = <String, int>{};
      for (final row in activeRows) {
        final mode = QsrModeSelector.normalizeMode(
          (row['order_type'] ?? row['orderType'] ?? 'dine_in').toString(),
        );
        modeCounts[mode] = (modeCounts[mode] ?? 0) + 1;
      }

      setState(() {
        _todaysRevenue = revenue;
        _activeOrdersCount = activeRows.length;
        _pastOrdersCount = pastRows.length;
        _activeModeCounts = modeCounts;
      });
    } catch (e) {
      debugPrint('[QuickServePosScreen] Revenue/count refresh note: $e');
    }
  }

  Future<void> _loadTablesFromDb({bool silent = false}) async {
    if (!silent) {
      setState(() => _isLoadingTables = true);
    }
    final rid = AccessController().restaurantId;

    if (rid != null && rid.isNotEmpty) {
      List<Map<String, dynamic>> tableRows = [];
      List<Map<String, dynamic>> activeTickets = [];
      Object? loadError;
      var serverKoFetchSucceeded = false;

      if (ConnectivityService().isOnline.value) {
        // Fetch restaurant_tables and kitchen_orders in parallel, preserving each result independently
        Object? tableError;
        Object? koError;
        var tableFetchSucceeded = false;
        List<Map<String, dynamic>> rawTickets = [];

        await Future.wait<void>([
          () async {
            try {
              final res = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('restaurant_tables')
                    .select()
                    .eq('restaurant_id', rid)
                    .order('name'),
              );
              tableRows = List<Map<String, dynamic>>.from(res);
              tableFetchSucceeded = true;
              await OfflineSyncManager().saveSnapshot(
                'restaurant_tables',
                rid,
                tableRows,
              );
            } catch (e) {
              tableError = e;
            }
          }(),
          () async {
            try {
              final koRes = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('kitchen_orders')
                    .select(
                      'id, order_id, source, table_number, customer_name, customer_phone, status, priority, created_at, items, nc_reason',
                    )
                    .eq('restaurant_id', rid)
                    .inFilter(
                      'status',
                      ['new', 'pending', 'preparing', 'cooking', 'ready', 'held'],
                    )
                    .order('created_at', ascending: false),
              );
              rawTickets = List<Map<String, dynamic>>.from(koRes);
              final closedOrderIds = await _fetchClosedParentOrderIds(rawTickets);
              activeTickets = rawTickets.where((ko) {
                final oid = ko['order_id']?.toString().trim() ?? '';
                return oid.isEmpty || !closedOrderIds.contains(oid);
              }).toList();
              serverKoFetchSucceeded = true;
              await OfflineSyncManager().saveSnapshot(
                'kitchen_orders',
                rid,
                activeTickets,
              );
            } catch (e) {
              koError = e;
            }
          }(),
        ]);

        if (tableFetchSucceeded || serverKoFetchSucceeded) {
          ConnectivityService().reportNetworkSuccess();
        }
        loadError = tableError ?? koError;
        if (loadError != null) {
          debugPrint('[QuickServePosScreen] Tables DB query note: $loadError');
          if (!tableFetchSucceeded &&
              !serverKoFetchSucceeded &&
              SupabaseConfig.isTransientNetworkError(loadError)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      if (tableRows.isEmpty) {
        tableRows = await OfflineSyncManager().loadSnapshot(
          'restaurant_tables',
          rid,
        );
      }
      if (!serverKoFetchSucceeded && activeTickets.isEmpty) {
        activeTickets = await OfflineSyncManager().loadSnapshot(
          'kitchen_orders',
          rid,
        );
      }
      activeTickets = await OfflineSyncManager().mergeWithMirrors(
        'kitchen_orders',
        rid,
        activeTickets,
      );

      // Also cross-filter cached/mirrored KOTs against cached orders if offline
      if (!serverKoFetchSucceeded && activeTickets.isNotEmpty) {
        final cachedOrders = await OfflineSyncManager().loadSnapshot(
          'orders',
          rid,
        );
        final closedLocal = cachedOrders
            .where(_isParentOrderClosed)
            .map((o) => o['id']?.toString().trim() ?? '')
            .where((id) => id.isNotEmpty)
            .toSet();
        if (closedLocal.isNotEmpty) {
          activeTickets = activeTickets.where((ko) {
            final oid = ko['order_id']?.toString().trim() ?? '';
            return oid.isEmpty || !closedLocal.contains(oid);
          }).toList();
        }
      }

      if (loadError != null && !silent && mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tableRows.isNotEmpty
                  ? 'Showing cached tables (sync failed)'
                  : 'Could not load tables. Check connection.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.destructive,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () => _loadTablesFromDb(),
            ),
          ),
        );
      }

      if (tableRows.isNotEmpty && mounted) {
        final mapped = tableRows.map((tbl) {
          final tName = (tbl['name']?.toString() ?? '').trim();
          final tId = tbl['id']?.toString() ?? '';

          final matchingTickets = activeTickets.where((o) {
            final st = (o['status'] ?? '').toString().trim().toLowerCase();
            if (st == 'completed' || st == 'cancelled') return false;
            return _kotMatchesTable(o, tName);
          }).toList();

          matchingTickets.sort(
            (a, b) => (b['created_at'] ?? '')
                .toString()
                .compareTo((a['created_at'] ?? '').toString()),
          );

          final matchOrder =
              matchingTickets.isNotEmpty ? matchingTickets.first : <String, dynamic>{};

          final hasReadyOrder = matchingTickets.any(
            (o) => (o['status'] ?? '').toString().trim().toLowerCase() == 'ready',
          );

          final rawTableStatus =
              tbl['status']?.toString().trim().toLowerCase() ?? 'available';
          final isOccupied =
              rawTableStatus == 'occupied' || matchingTickets.isNotEmpty;

          int pendingCount = 0;
          double computedTotal = 0.0;
          for (final ticket in matchingTickets) {
            final items = (ticket['items'] is List) ? ticket['items'] as List : [];
            final compMap = ticket['item_completion_status'] is Map
                ? ticket['item_completion_status'] as Map
                : const {};
            for (var idx = 0; idx < items.length; idx++) {
              final it = items[idx];
              if (it is Map) {
                final isComp = it['is_complimentary'] == true;
                final p = isComp
                    ? 0.0
                    : ((it['price'] is num)
                        ? (it['price'] as num).toDouble()
                        : double.tryParse(it['price']?.toString() ?? '0') ?? 0.0);
                final q = (it['quantity'] is num)
                    ? (it['quantity'] as num).toDouble()
                    : double.tryParse(it['quantity']?.toString() ?? '1') ?? 1.0;
                computedTotal += p * q;
                final itemKey = (it['id'] ?? idx.toString()).toString();
                final done =
                    compMap[itemKey] == true || compMap[idx.toString()] == true;
                if (!done) pendingCount++;
              } else {
                pendingCount++;
              }
            }
          }

          // Pick oldest active ticket `created_at` for real elapsedMinutes
          DateTime? occupiedTime;
          if (matchingTickets.isNotEmpty) {
            for (final ticket in matchingTickets) {
              final parsed = ticket['created_at'] != null
                  ? DateTime.tryParse(ticket['created_at'].toString())
                  : null;
              if (parsed != null &&
                  (occupiedTime == null || parsed.isBefore(occupiedTime))) {
                occupiedTime = parsed;
              }
            }
          } else if (tbl['updated_at'] != null && isOccupied) {
            occupiedTime = DateTime.tryParse(tbl['updated_at'].toString());
          }

          final elapsedMinutes = occupiedTime != null
              ? DateTime.now().difference(occupiedTime.toLocal()).inMinutes
              : null;

          final resolvedStatus = QsrTableCard.resolveStatus(
            rawStatus: isOccupied ? 'occupied' : 'available',
            elapsedMinutes: elapsedMinutes,
            pendingCount: pendingCount,
            hasReadyOrder: hasReadyOrder,
          );

          return {
            'id': tId,
            'name': tName,
            'capacity': (tbl['capacity'] as num?)?.toInt() ?? 4,
            'status': isOccupied ? 'occupied' : 'available',
            'cardStatus': resolvedStatus,
            'hasReadyOrder': hasReadyOrder,
            'pendingCount': pendingCount,
            'total': computedTotal,
            'occupiedSince': occupiedTime,
            'elapsedMinutes': elapsedMinutes,
            'activeOrder': matchOrder,
          };
        }).toList();

        setState(() {
          _tables = mapped;
          _isLoadingTables = false;
        });
        return;
      }
    }

    if (mounted) {
      setState(() {
        _tables = kDebugMode ? _buildDefaultTables() : [];
        _isLoadingTables = false;
      });
    }
  }

  List<Map<String, dynamic>> _buildDefaultTables() {
    final now = DateTime.now();
    final t2Since = now.subtract(const Duration(minutes: 42));
    final t1Since = now.subtract(const Duration(minutes: 14));
    return [
      {
        'id': 't_d1',
        'name': 'D1',
        'capacity': 2,
        'status': 'available',
        'cardStatus': QsrTableCardStatus.available,
        'pendingCount': 0,
        'total': 0.0,
      },
      {
        'id': 't_stone1',
        'name': 'Stone1',
        'capacity': 6,
        'status': 'available',
        'cardStatus': QsrTableCardStatus.available,
        'pendingCount': 0,
        'total': 0.0,
      },
      {
        'id': 't_stone2',
        'name': 'Stone 2',
        'capacity': 4,
        'status': 'occupied',
        'cardStatus': QsrTableCardStatus.late,
        'pendingCount': 2,
        'total': 460.0,
        'occupiedSince': t2Since,
        'elapsedMinutes': 42,
        'activeOrder': {
          'id': 'demo_ko_1',
          'items': [
            {
              'id': '1',
              'name': 'Paneer Kathi Roll',
              'quantity': 1,
              'price': 140.0,
            },
            {
              'id': '5',
              'name': 'Butter Chicken Masala',
              'quantity': 1,
              'price': 320.0,
            },
          ],
        },
      },
      {
        'id': 't_table1',
        'name': 'Table1',
        'capacity': 4,
        'status': 'occupied',
        'cardStatus': QsrTableCardStatus.occupied,
        'pendingCount': 1,
        'total': 280.0,
        'occupiedSince': t1Since,
        'elapsedMinutes': 14,
        'activeOrder': {
          'id': 'demo_ko_2',
          'items': [
            {
              'id': '3',
              'name': 'Hyderabadi Chicken Biryani',
              'quantity': 1,
              'price': 280.0,
            },
          ],
        },
      },
    ];
  }

  Future<void> _loadCatalogFromDb() async {
    setState(() {
      _isLoadingCatalog = true;
      _catalogError = null;
    });
    final rid = AccessController().restaurantId;

    if (rid != null && rid.isNotEmpty) {
      try {
        final items = await PosCatalogRepository.loadCatalog(rid);
        if (items.isNotEmpty && mounted) {
          setState(() {
            _catalog = items;
            _isLoadingCatalog = false;
          });
          return;
        }
      } catch (e) {
        debugPrint('[QuickServePosScreen] Catalog load note: $e');
        if (mounted) {
          setState(() => _catalogError = 'Could not load menu items.');
        }
      }
    }

    if (mounted) {
      setState(() {
        _catalog = kDebugMode ? _buildSampleCatalog() : [];
        _isLoadingCatalog = false;
      });
    }
  }

  List<CartItem> _parseCartItemsFromRaw(dynamic rawOrder) {
    final parsed = rawOrder is Map<String, dynamic>
        ? OrderPayloadHelper.parseOrderItems(rawOrder)
        : <Map<String, dynamic>>[];

    final items = <CartItem>[];
    for (final it in parsed) {
      final name = it['name']?.toString() ?? 'Item';
      final qty = (it['quantity'] as num?)?.toInt() ??
          int.tryParse(it['quantity']?.toString() ?? '1') ??
          1;
      var price = (it['price'] is num)
          ? (it['price'] as num).toDouble()
          : double.tryParse(it['price']?.toString() ?? '0') ?? 0.0;
      final isComp = it['is_complimentary'] == true;
      final isHalf = it['is_half'] == true;
      final priority = (it['priority'] ?? 'normal').toString();
      final itemId = it['id']?.toString() ?? '';

      if (price == 0.0 && !isComp) {
        final catalogMatch = _catalog.firstWhere(
          (c) =>
              (itemId.isNotEmpty && c.matchesCartMenuItemId(itemId)) ||
              c.name.toLowerCase() == name.toLowerCase(),
          orElse: () => const MenuItem(id: '', name: '', price: 0, category: ''),
        );
        if (catalogMatch.price > 0) {
          price = catalogMatch.price;
        }
      }

      items.add(
        CartItem(
          id: itemId.isNotEmpty ? '${itemId}_${_uuid.v4()}' : _uuid.v4(),
          menuItemId: itemId.isNotEmpty ? itemId : name,
          name: name,
          price: price,
          quantity: qty > 0 ? qty : 1,
          notes: it['notes']?.toString() ?? '',
          isComplimentary: isComp,
          isHalf: isHalf,
          priority: priority,
        ),
      );
    }
    return items;
  }

  Future<Map<String, dynamic>?> _fetchLatestActiveOrderForTable(
    String tableName, {
    Map<String, dynamic>? cachedOrder,
  }) async {
    final rid = AccessController().restaurantId;
    if (rid != null && rid.isNotEmpty) {
      List<Map<String, dynamic>> tickets = [];
      if (ConnectivityService().isOnline.value) {
        try {
          final res = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('kitchen_orders')
                .select('*')
                .eq('restaurant_id', rid)
                .inFilter(
                  'status',
                  ['new', 'pending', 'preparing', 'cooking', 'ready', 'held'],
                )
                .order('created_at', ascending: false),
          );
          final raw = List<Map<String, dynamic>>.from(res);
          final closedIds = await _fetchClosedParentOrderIds(raw);
          tickets = raw.where((o) {
            final oid = o['order_id']?.toString().trim() ?? '';
            if (oid.isNotEmpty && closedIds.contains(oid)) return false;
            return _kotMatchesTable(o, tableName);
          }).toList();
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[QSR POS] _fetchLatestActiveOrderForTable note: $e');
          if (SupabaseConfig.isTransientNetworkError(e)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      if (tickets.isNotEmpty) return tickets.first;
      if (cachedOrder != null && cachedOrder.isNotEmpty) return cachedOrder;

      final snap = await OfflineSyncManager().loadSnapshot('kitchen_orders', rid);
      final merged = await OfflineSyncManager().mergeWithMirrors(
        'kitchen_orders',
        rid,
        snap,
      );
      final matched = merged.where((o) {
        final st = (o['status'] ?? '').toString().trim().toLowerCase();
        if (st == 'completed' || st == 'cancelled') return false;
        return _kotMatchesTable(o, tableName);
      }).toList()
        ..sort(
          (a, b) => (b['created_at'] ?? '')
              .toString()
              .compareTo((a['created_at'] ?? '').toString()),
        );
      if (matched.isNotEmpty) return matched.first;
    } else if (cachedOrder != null && cachedOrder.isNotEmpty) {
      return cachedOrder;
    }
    return null;
  }

  void _handleItemTap(BuildContext context, MenuItem item) {
    if (!item.isAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item.name} is currently out of stock (86)'),
          backgroundColor: AppColors.destructive,
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (item.hasVariants) {
      SizeVariantPickerSheet.show(
        context,
        item: item,
        currencyFormatter: currencyFormatter,
        onSelected: (resolvedItem) => _addResolvedItem(context, resolvedItem),
      );
      return;
    }

    _addResolvedItem(context, item);
  }

  void _addResolvedItem(BuildContext context, MenuItem item) {
    final bloc = context.read<CartBloc>();

    if (item.modifiers.isNotEmpty) {
      ModifierDialog.show(
        context,
        item: item,
        onAddToCart: (cartItem) => bloc.addItem(cartItem),
      );
    } else {
      final cartItem = CartItem(
        id: _uuid.v4(),
        menuItemId: item.id,
        name: item.name,
        price: item.price,
        quantity: 1,
      );
      bloc.addItem(cartItem);

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added ${item.name} to order'),
          duration: const Duration(milliseconds: 600),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  void _openCustomItemDialog(BuildContext context) {
    final bloc = context.read<CartBloc>();
    QsrCustomItemDialog.show(
      context,
      onAddItem: (data) {
        final item = CartItem(
          id: _uuid.v4(),
          menuItemId: 'custom_${_uuid.v4()}',
          name: data.name,
          price: data.price,
          quantity: data.quantity,
          notes: data.note,
          isCustom: true,
        );
        bloc.addItem(item);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Added custom item: ${data.name}'),
            duration: const Duration(milliseconds: 900),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.primary,
          ),
        );
      },
    );
  }

  void _selectTable(Map<String, dynamic> table) {
    final status = table['status']?.toString().toLowerCase() ?? 'available';
    final name = table['name']?.toString() ?? 'Table';
    final id = table['id']?.toString() ?? '';

    if (status == 'available') {
      setState(() {
        _activeTableName = name;
        _activeTableId = id;
      });
      context.read<CartBloc>().setCustomerOrTable('Table $name', tableId: id);
    } else {
      _showOccupiedTableActions(table);
    }
  }

  void _showOccupiedTableActions(Map<String, dynamic> table) {
    final name = table['name']?.toString() ?? 'Table';
    final id = table['id']?.toString() ?? '';
    final total =
        (table['total'] is num) ? (table['total'] as num).toDouble() : 0.0;
    final pendingCount = table['pendingCount'] ?? 0;
    final elapsedMinutes = table['elapsedMinutes'] as int?;
    final elapsedText = QsrTableCard.formatElapsed(elapsedMinutes);
    final cachedOrder = table['activeOrder'] is Map
        ? Map<String, dynamic>.from(table['activeOrder'] as Map)
        : null;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Table $name',
                          style: GoogleFonts.poppins(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          'OCCUPIED • $pendingCount pending${elapsedText != null ? ' • $elapsedText' : ''}',
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      currencyFormatter.format(total),
                      style: GoogleFonts.poppins(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.plusCircle,
                      color: AppColors.primary,
                    ),
                  ),
                  title: const Text(
                    'Add More Items / Punch KOT',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'Add items to current running table bill',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _recallTableItems(name, id, cachedOrder: cachedOrder);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.arrowRightLeft,
                      color: Color(0xFF3B82F6),
                    ),
                  ),
                  title: const Text(
                    'Transfer / Merge / Swap Table',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text('Move or combine order with another table'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showTransferTableDialog(table);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.available.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.creditCard,
                      color: AppColors.available,
                    ),
                  ),
                  title: const Text(
                    'Settle Bill & Pay',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'Dynamic UPI QR code, Cash, Card, or Split tender',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _settleOccupiedTable(
                      name,
                      id,
                      cachedOrder: cachedOrder,
                      fallbackTotal: total,
                    );
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.checkCheck,
                      color: Colors.grey,
                    ),
                  ),
                  title: const Text(
                    'Clear Table & Mark Available',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final nowIso = DateTime.now().toUtc().toIso8601String();
                    var updatedOnline = false;
                    if (ConnectivityService().isOnline.value) {
                      try {
                        await SupabaseConfig.client
                            .from('restaurant_tables')
                            .update({
                              'status': 'available',
                              'updated_at': nowIso,
                            })
                            .eq('id', id);
                        updatedOnline = true;
                      } catch (_) {
                        ConnectivityService().reportNetworkFailure();
                      }
                    }
                    if (!updatedOnline && id.isNotEmpty) {
                      await OfflineSyncManager().enqueueWrite(
                        type: 'restaurant_table',
                        operation: 'update',
                        payload: {
                          'id': id,
                          'status': 'available',
                          'updated_at': nowIso,
                        },
                      );
                    }
                    _loadTablesFromDb();
                    _refreshRevenueAndCounts();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Recalls the real table order items and opens PaymentDialog with real
  /// subtotal/tax/total and post-settlement refresh.
  Future<void> _settleOccupiedTable(
    String tableName,
    String tableId, {
    Map<String, dynamic>? cachedOrder,
    double fallbackTotal = 0.0,
  }) async {
    if (_recallingTableId == tableId) return;
    setState(() => _recallingTableId = tableId);

    Map<String, dynamic>? orderRecord;
    List<CartItem> items = const [];

    try {
      orderRecord = await _fetchLatestActiveOrderForTable(
        tableName,
        cachedOrder: cachedOrder,
      );
      if (orderRecord != null) {
        items = _parseCartItemsFromRaw(orderRecord);
      }
    } finally {
      if (mounted && _recallingTableId == tableId) {
        setState(() => _recallingTableId = null);
      }
    }

    if (!mounted) return;

    if (items.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No active items found for Table $tableName. Add items before settling.',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.destructive,
          action: SnackBarAction(
            label: 'Open Table',
            textColor: Colors.white,
            onPressed: () => _recallTableItems(
              tableName,
              tableId,
              cachedOrder: cachedOrder,
            ),
          ),
        ),
      );
      return;
    }

    final cartBloc = context.read<CartBloc>();
    final cartState = cartBloc.state;
    final access = AccessController();
    final subtotal = items.fold<double>(0.0, (sum, i) => sum + i.totalPrice);
    final totals = calculateOrderTotals(
      subtotal: subtotal,
      gstPercent: access.effectiveGstPercent,
      isTaxInclusive: access.pricesIncludeTax,
      registrationType: access.gstRegistrationType,
      isAutoRoundOff: cartState.isAutoRoundOff,
    );

    final customerName = orderRecord?['customer_name']?.toString().trim();
    final customerPhone = orderRecord?['customer_phone']?.toString().trim();
    final ncReason = orderRecord?['nc_reason']?.toString().trim();
    final existingOrderId = orderRecord?['order_id']?.toString().trim();
    final existingKoId = orderRecord?['id']?.toString().trim();
    final label = (customerName != null &&
            customerName.isNotEmpty &&
            !customerName.toLowerCase().contains(tableName.toLowerCase()))
        ? 'Table $tableName • $customerName'
        : 'Table $tableName';

    await PaymentDialog.show(
      context,
      total: totals.total > 0 ? totals.total : fallbackTotal,
      subtotal: totals.subtotal,
      tax: totals.taxAmount,
      discount: totals.totalDiscountAmount,
      items: items,
      customerOrTable: label,
      restaurantId: AccessController().restaurantId,
      orderMode: (ncReason != null && ncReason.isNotEmpty) ? 'nc' : 'dine_in',
      tableId: tableId.isNotEmpty ? tableId : null,
      tableName: tableName,
      existingOrderId:
          (existingOrderId != null && existingOrderId.isNotEmpty)
              ? existingOrderId
              : null,
      existingKitchenOrderId:
          (existingKoId != null && existingKoId.isNotEmpty)
              ? existingKoId
              : null,
      initialCustomerName: customerName,
      initialCustomerMobile: customerPhone,
      initialNcReason: ncReason,
      gstPercent: access.effectiveGstPercent,
      isTaxInclusive: access.pricesIncludeTax,
      gstRegistrationType: access.gstRegistrationType,
      isAutoRoundOff: cartState.isAutoRoundOff,
      onPaymentSuccess: (method, details) async {
        // Optimistic <50ms UI update: clear table immediately before background refresh
        final wasActiveTable = _activeTableId == tableId;
        if (mounted) {
          setState(() {
            _tables = _tables.map((t) {
              if (t['id']?.toString() != tableId) return t;
              final next = Map<String, dynamic>.from(t);
              next['status'] = 'available';
              next['cardStatus'] = QsrTableCardStatus.available;
              next['pendingCount'] = 0;
              next['hasReadyOrder'] = false;
              next['elapsedMinutes'] = null;
              next['activeOrder'] = null;
              next['total'] = 0.0;
              next['itemCount'] = 0;
              return next;
            }).toList();
            if (wasActiveTable) {
              _activeTableName = null;
              _activeTableId = null;
            }
          });
        }
        if (wasActiveTable) {
          cartBloc.clearCart();
        }
        unawaited(_loadTablesFromDb(silent: true));
        unawaited(_refreshRevenueAndCounts());
      },
    );
  }

  Future<void> _showTransferTableDialog(Map<String, dynamic> sourceTable) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    final activeOrder =
        sourceTable['activeOrder'] is Map ? sourceTable['activeOrder'] as Map : null;
    final srcInfo = ShiftableTableInfo(
      id: sourceTable['id']?.toString() ?? '',
      name: sourceTable['name']?.toString() ?? '',
      capacity: (sourceTable['capacity'] as num?)?.toInt() ?? 4,
      status: sourceTable['status']?.toString() ?? 'occupied',
      activeTotal: (sourceTable['total'] as num?)?.toDouble(),
      kitchenOrderId: activeOrder?['id']?.toString(),
      orderId: activeOrder?['order_id']?.toString(),
    );

    final allInfos = _tables.map((t) {
      final ao = t['activeOrder'] is Map ? t['activeOrder'] as Map : null;
      return ShiftableTableInfo(
        id: t['id']?.toString() ?? '',
        name: t['name']?.toString() ?? '',
        capacity: (t['capacity'] as num?)?.toInt() ?? 4,
        status: t['status']?.toString() ?? 'available',
        activeTotal: (t['total'] as num?)?.toDouble(),
        kitchenOrderId: ao?['id']?.toString(),
        orderId: ao?['order_id']?.toString(),
      );
    }).toList();

    final result = await TableShiftService.showShiftDialog(
      context,
      restaurantId: rid,
      sourceTable: srcInfo,
      allTables: allInfos,
    );

    if (result != null && mounted) {
      _loadTablesFromDb();
      _refreshRevenueAndCounts();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.offlineQueued
                ? '${result.fromTableName} → ${result.toTableName} queued offline ✓'
                : '${result.fromTableName} → ${result.toTableName} updated ✓',
          ),
          backgroundColor: AppColors.available,
        ),
      );
    }
  }

  Future<void> _recallTableItems(
    String tableName,
    String tableId, {
    Map<String, dynamic>? cachedOrder,
  }) async {
    if (_recallingTableId == tableId) return;
    try {
      final cartBloc = context.read<CartBloc>();
      if (cartBloc.state.items.isNotEmpty) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              'Replace Active Cart?',
              style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
            ),
            content: Text(
              'Your cart already has items. Do you want to replace it with items from Table $tableName?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                child: const Text(
                  'Replace Cart',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        );
        if (confirm != true) return;
      }

      if (!mounted) return;
      setState(() {
        _recallingTableId = tableId;
        _activeTableName = tableName;
        _activeTableId = tableId;
      });
      cartBloc.setCustomerOrTable('Table $tableName', tableId: tableId);

      var fetchFailed = false;
      Map<String, dynamic>? order;
      final rid = AccessController().restaurantId;
      if (rid != null && rid.isNotEmpty) {
        if (ConnectivityService().isOnline.value) {
          try {
            final res = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('kitchen_orders')
                  .select(
                    'id, order_id, source, table_number, customer_name, customer_phone, status, priority, created_at, items, item_completion_status, nc_reason',
                  )
                  .eq('restaurant_id', rid)
                  .inFilter(
                    'status',
                    ['new', 'pending', 'preparing', 'cooking', 'ready', 'held'],
                  )
                  .order('created_at', ascending: false),
            );
            final raw = List<Map<String, dynamic>>.from(res);
            final closedIds = await _fetchClosedParentOrderIds(raw);
            final matched = raw.where((o) {
              final oid = o['order_id']?.toString().trim() ?? '';
              if (oid.isNotEmpty && closedIds.contains(oid)) return false;
              return _kotMatchesTable(o, tableName);
            }).toList();
            if (matched.isNotEmpty) order = matched.first;
            ConnectivityService().reportNetworkSuccess();
          } catch (e) {
            fetchFailed = true;
            debugPrint('[QSR POS] _recallTableItems remote read error: $e');
            if (SupabaseConfig.isTransientNetworkError(e)) {
              ConnectivityService().reportNetworkFailure();
            }
          }
        }
        order ??= (cachedOrder != null && cachedOrder.isNotEmpty)
            ? cachedOrder
            : null;
        if (order == null) {
          final snap = await OfflineSyncManager().loadSnapshot(
            'kitchen_orders',
            rid,
          );
          final merged = await OfflineSyncManager().mergeWithMirrors(
            'kitchen_orders',
            rid,
            snap,
          );
          final matched = merged.where((o) {
            final st = (o['status'] ?? '').toString().trim().toLowerCase();
            if (st == 'completed' || st == 'cancelled') return false;
            return _kotMatchesTable(o, tableName);
          }).toList()
            ..sort(
              (a, b) => (b['created_at'] ?? '')
                  .toString()
                  .compareTo((a['created_at'] ?? '').toString()),
            );
          if (matched.isNotEmpty) order = matched.first;
        }
      }

      if (!mounted) return;
      if (order != null) {
        cartBloc.clearCart();
        cartBloc.setCustomerOrTable('Table $tableName', tableId: tableId);
        cartBloc.updateCustomer(
          name: order['customer_name']?.toString() ?? '',
          phone: order['customer_phone']?.toString() ?? '',
        );
        final ncReason = order['nc_reason']?.toString();
        if (ncReason != null && ncReason.isNotEmpty) {
          cartBloc.setNcReason(ncReason);
        }
        for (final ci in _parseCartItemsFromRaw(order)) {
          cartBloc.addItem(ci);
        }
      } else if (!fetchFailed) {
        cartBloc.clearCart();
        cartBloc.setCustomerOrTable('Table $tableName', tableId: tableId);
      }

      if (fetchFailed && mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              order != null
                  ? 'Loaded cached order for Table $tableName (sync delayed)'
                  : 'Could not load Table $tableName order. Check connection.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.destructive,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () => _recallTableItems(
                tableName,
                tableId,
                cachedOrder: cachedOrder,
              ),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('[QSR POS] _recallTableItems error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open Table $tableName order.'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.destructive,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () => _recallTableItems(
                tableName,
                tableId,
                cachedOrder: cachedOrder,
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted && _recallingTableId == tableId) {
        setState(() => _recallingTableId = null);
      }
    }
  }

  void _openHeldOrders() {
    final cartBloc = context.read<CartBloc>();
    HeldOrdersSheet.show(
      context,
      heldOrders: cartBloc.state.heldOrders,
      onRestoreOrder: (id) => cartBloc.restoreHeldOrder(id),
      onDeleteOrder: (id) => cartBloc.deleteHeldOrder(id),
    );
  }

  void _openActiveOrdersSheet() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) {
      _openHeldOrders();
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _LiveActiveOrdersModal(
        restaurantId: rid,
        checkoutService: _checkoutService,
        currencyFormatter: currencyFormatter,
        soundEnabled: _soundEnabled,
        onToggleSound: () => setState(() => _soundEnabled = !_soundEnabled),
        onCountsChanged: _refreshRevenueAndCounts,
        onRecall: (item, rawRow) {
          Navigator.pop(ctx);
          _recallFromActiveOrder(item, rawRow);
        },
        onPay: (item, rawRow) {
          Navigator.pop(ctx);
          _payFromActiveOrder(item, rawRow);
        },
        onOrderDeleted: () {
          _loadTablesFromDb();
          _refreshRevenueAndCounts();
        },
      ),
    );
  }

  void _recallFromActiveOrder(
    QsrActiveOrderItem item,
    Map<String, dynamic> rawRow,
  ) {
    final cartBloc = context.read<CartBloc>();
    final mode = _modeFromKey(item.orderType);
    final rawTable = (item.tableName ?? '').trim();
    final matchedTable = _tables.firstWhere(
      (t) =>
          rawTable.isNotEmpty &&
          (t['name']?.toString().trim().toLowerCase() ==
                  rawTable.toLowerCase() ||
              'table ${t['name']?.toString().trim().toLowerCase()}' ==
                  rawTable.toLowerCase()),
      orElse: () => {},
    );
    final tableId = matchedTable['id']?.toString();
    final tableName = matchedTable['name']?.toString() ??
        (rawTable.toLowerCase().startsWith('table ')
            ? rawTable.substring(6).trim()
            : rawTable);

    cartBloc.clearCart();
    cartBloc.updateCustomer(
      name: item.customerName ?? '',
      phone: item.customerPhone ?? '',
    );
    if (item.ncReason != null && item.ncReason!.isNotEmpty) {
      cartBloc.setNcReason(item.ncReason);
    }
    if (mode == OrderMode.dineIn && tableName.isNotEmpty) {
      cartBloc.setCustomerOrTable('Table $tableName', tableId: tableId);
    } else {
      cartBloc.setCustomerOrTable(
        (item.customerName != null && item.customerName!.isNotEmpty)
            ? item.customerName!
            : mode.name.toUpperCase(),
      );
    }
    final parsedItems = _parseCartItemsFromRaw(rawRow);
    for (final ci in parsedItems) {
      cartBloc.addItem(ci);
    }

    setState(() {
      _selectedMode = mode;
      _activeTableName =
          (mode == OrderMode.dineIn && tableName.isNotEmpty) ? tableName : null;
      _activeTableId =
          (mode == OrderMode.dineIn && tableId != null) ? tableId : null;
    });
  }

  Future<void> _payFromActiveOrder(
    QsrActiveOrderItem item,
    Map<String, dynamic> rawRow,
  ) async {
    final items = _parseCartItemsFromRaw(rawRow);
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No items found on this order to settle.'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final cartBloc = context.read<CartBloc>();
    final access = AccessController();
    final subtotal = items.fold<double>(0.0, (s, i) => s + i.totalPrice);
    final totals = calculateOrderTotals(
      subtotal: subtotal,
      gstPercent: access.effectiveGstPercent,
      isTaxInclusive: access.pricesIncludeTax,
      registrationType: access.gstRegistrationType,
      isAutoRoundOff: cartBloc.state.isAutoRoundOff,
    );
    final label = (item.tableName != null && item.tableName!.trim().isNotEmpty)
        ? (item.tableName!.toLowerCase().startsWith('table')
            ? item.tableName!
            : 'Table ${item.tableName}')
        : (item.customerName?.trim().isNotEmpty == true
            ? item.customerName!.trim()
            : item.orderType.toUpperCase());

    final rawTable = (item.tableName ?? '').trim();
    final cleanTableName = rawTable.toLowerCase().startsWith('table ')
        ? rawTable.substring(6).trim()
        : rawTable;
    final matchedTable = _tables.firstWhere(
      (t) =>
          cleanTableName.isNotEmpty &&
          t['name']?.toString().trim().toLowerCase() ==
              cleanTableName.toLowerCase(),
      orElse: () => {},
    );
    final tableId = matchedTable['id']?.toString();
    final resolvedOrderMode = QsrModeSelector.normalizeMode(item.orderType);
    final isKotOnly = rawRow['is_kot_only'] == true;
    final existingKoId = rawRow['kitchen_order_id']?.toString() ??
        (isKotOnly ? rawRow['id']?.toString() : null);

    await PaymentDialog.show(
      context,
      total: totals.total > 0 ? totals.total : item.totalAmount,
      subtotal: totals.subtotal,
      tax: totals.taxAmount,
      discount: totals.totalDiscountAmount,
      items: items,
      customerOrTable: label,
      restaurantId: AccessController().restaurantId,
      orderMode: resolvedOrderMode,
      tableId: (tableId != null && tableId.isNotEmpty) ? tableId : null,
      tableName: cleanTableName.isNotEmpty ? cleanTableName : null,
      existingOrderId: (item.orderId != null && item.orderId!.isNotEmpty)
          ? item.orderId
          : null,
      existingKitchenOrderId:
          (existingKoId != null && existingKoId.isNotEmpty)
              ? existingKoId
              : null,
      initialCustomerName: item.customerName,
      initialCustomerMobile: item.customerPhone,
      initialNcReason: item.ncReason,
      gstPercent: access.effectiveGstPercent,
      isTaxInclusive: access.pricesIncludeTax,
      gstRegistrationType: access.gstRegistrationType,
      isAutoRoundOff: cartBloc.state.isAutoRoundOff,
      onPaymentSuccess: (method, details) async {
        // Optimistic release on table card before silent background reconcile
        if (tableId != null && tableId.isNotEmpty && mounted) {
          setState(() {
            _tables = _tables.map((t) {
              if (t['id']?.toString() != tableId) return t;
              final next = Map<String, dynamic>.from(t);
              next['status'] = 'available';
              next['cardStatus'] = QsrTableCardStatus.available;
              next['pendingCount'] = 0;
              next['hasReadyOrder'] = false;
              next['elapsedMinutes'] = null;
              next['activeOrder'] = null;
              next['total'] = 0.0;
              next['itemCount'] = 0;
              return next;
            }).toList();
          });
        }
        unawaited(_loadTablesFromDb(silent: true));
        unawaited(_refreshRevenueAndCounts());
      },
    );
  }

  void _openPastOrdersSheet() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _LivePastOrdersModal(
        restaurantId: rid,
        checkoutService: _checkoutService,
        currencyFormatter: currencyFormatter,
        onReprint: _reprintPastOrder,
        onWhatsApp: _resendPastOrderWhatsApp,
      ),
    );
  }

  Future<void> _reprintPastOrder(
    QsrPastOrderItem order,
    Map<String, dynamic> rawRow,
  ) async {
    final access = AccessController();
    final rawTax = rawRow['tax_amount'] ?? rawRow['tax'] ?? rawRow['gst_amount'];
    final savedTax = rawTax is num
        ? rawTax.toDouble()
        : (double.tryParse(rawTax?.toString() ?? '') ?? 0.0);
    final rawSavedReg =
        (rawRow['gst_registration_type'] ?? '').toString().trim().toLowerCase();
    final hasSavedReg = rawSavedReg == 'none' ||
        rawSavedReg == 'composition' ||
        rawSavedReg == 'regular';
    final rawBuyerGstin = rawRow['buyer_gstin']?.toString().trim() ?? '';
    final GstRegistrationMode gstMode;
    if (hasSavedReg) {
      gstMode = GstRegistrationMode.fromDb(rawSavedReg);
    } else if (savedTax > 0 || rawBuyerGstin.isNotEmpty) {
      gstMode = GstRegistrationMode.regular;
    } else {
      gstMode = GstRegistrationMode.none;
    }
    final isRegularGst = gstMode == GstRegistrationMode.regular;
    final printTax = isRegularGst ? savedTax : 0.0;
    final buyerGstin =
        isRegularGst && rawBuyerGstin.isNotEmpty ? rawBuyerGstin : null;
    final savedRateRaw = rawRow['gst_rate'];
    final savedGstRate = savedRateRaw is num
        ? savedRateRaw.toDouble()
        : double.tryParse(savedRateRaw?.toString() ?? '');
    final printGstRate =
        isRegularGst && savedGstRate != null && savedGstRate > 0
            ? savedGstRate
            : null;
    final parsed = OrderPayloadHelper.parseOrderItems(rawRow);
    final subtotal = parsed.fold<double>(0.0, (s, it) {
      final p = (it['price'] is num) ? (it['price'] as num).toDouble() : 0.0;
      final q = (it['quantity'] is num) ? (it['quantity'] as num).toDouble() : 1.0;
      return s + p * q;
    });
    final bytes = ThermalPrinterService().buildReceiptBytes(
      restaurantName: _restaurantLabel,
      restaurantAddress: access.restaurantAddress,
      restaurantPhone: access.restaurantPhone,
      restaurantGstin: gstMode != GstRegistrationMode.none &&
              isMeaningfulGstin(access.restaurantGstin)
          ? access.restaurantGstin
          : null,
      documentTitle: getDocumentTitle(gstMode),
      gstRegistrationType: gstMode.dbValue,
      buyerGstin:
          (buyerGstin != null && buyerGstin.isNotEmpty) ? buyerGstin : null,
      gstRate: printGstRate,
      orderNumber: order.orderNumber ??
          (order.id.length > 8 ? order.id.substring(0, 8) : order.id),
      tableName: order.tableName,
      customerName: order.customerName,
      customerMobile: order.customerPhone,
      serverName: access.serverName,
      orderDate: order.createdAt,
      items: parsed,
      subtotal: subtotal > 0 ? subtotal : order.totalAmount,
      discount: order.discountAmount,
      tax: printTax,
      cgst: isRegularGst ? printTax / 2.0 : 0.0,
      sgst: isRegularGst ? printTax / 2.0 : 0.0,
      paymentMethod: order.paymentMethod,
      total: order.totalAmount,
      upiId: access.restaurantUpiVpa,
    );
    final ok = await ThermalPrinterService().printBuffer(bytes: bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Receipt reprinted for #${order.orderNumber ?? order.id.substring(0, 6)}'
              : 'Printer not connected — connect printer first.',
        ),
        backgroundColor: ok ? AppColors.available : AppColors.destructive,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _resendPastOrderWhatsApp(QsrPastOrderItem order) async {
    final phone = (order.customerPhone ?? '').trim();
    if (phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No valid customer phone number on this bill.'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final ok = await WhatsAppBillService.sendOrderBill(
      phone: phone,
      total: order.totalAmount,
      customerName: order.customerName,
      orderId: order.id,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'WhatsApp bill sent to $phone ✓'
              : 'Could not send WhatsApp bill. Check connection.',
        ),
        backgroundColor: ok ? AppColors.available : AppColors.destructive,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showPrinterStatusDialog() {
    final printer = ThermalPrinterService();
    final isConnected = printer.connectedBtAddress != null ||
        (printer.configuredLanIp?.isNotEmpty ?? false);
    final paperMm = printer.paperWidth == 48 ? 80 : 58;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Printer Status',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isConnected ? 'Configured & Ready' : 'Not Connected',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isConnected ? AppColors.available : AppColors.destructive,
              ),
            ),
            const SizedBox(height: 8),
            Text('Transport: ${printer.activeTransport.name.toUpperCase()}'),
            if (printer.connectedBtName != null)
              Text('Bluetooth: ${printer.connectedBtName}'),
            if (printer.configuredLanIp != null &&
                printer.configuredLanIp!.isNotEmpty)
              Text('LAN IP: ${printer.configuredLanIp}:9100'),
            Text('Paper Width: ${paperMm}mm'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final next = printer.paperWidth == 48 ? 32 : 48;
              await printer.setPaperWidth(next);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text('Switch to ${paperMm == 80 ? '58' : '80'}mm'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _showQuickActionsMenu() async {
    await _refreshRevenueAndCounts();
    if (!mounted) return;
    final printer = ThermalPrinterService();
    final isPrinterConnected = printer.connectedBtAddress != null ||
        (printer.configuredLanIp?.isNotEmpty ?? false);
    final heldCount = context.read<CartBloc>().state.heldOrders.length;

    await QsrQuickMenuPopover.show(
      context,
      todaysRevenue: _todaysRevenue,
      activeOrdersCount: _activeOrdersCount,
      pastOrdersCount: _pastOrdersCount,
      heldOrdersCount: heldCount,
      isPrinterConnected: isPrinterConnected,
      printerPaperSizeMm: printer.paperWidth == 48 ? 80 : 58,
      isRefreshing: _isLoadingTables,
      currencyFormatter: currencyFormatter,
      onActiveOrders: _openActiveOrdersSheet,
      onPastOrders: _openPastOrdersSheet,
      onHeldOrders: _openHeldOrders,
      onConnectPrinter: _showPrinterStatusDialog,
      onRefreshTables: () {
        _loadTablesFromDb();
        _loadCatalogFromDb();
        _refreshRevenueAndCounts();
      },
      onClearCart: () => context.read<CartBloc>().clearCart(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final access = AccessController();

    // Verify QSR POS Access (Supports pos, qsr-pos, quickserve)
    final hasQsrAccess = access.isAdmin ||
        access.hasPermission('pos.view') ||
        access.hasPermission('pos') ||
        access.hasPermission('qsr-pos.basic') ||
        access.hasPermission('qsr-pos') ||
        access.hasPermission('quickserve') ||
        access.hasSubscriptionAccess('qsr-pos') ||
        access.hasSubscriptionAccess('quickserve') ||
        access.hasSubscriptionAccess('pos');

    if (!hasQsrAccess) {
      return Scaffold(
        backgroundColor: context.bgColor,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  LucideIcons.shieldAlert,
                  size: 56,
                  color: AppColors.destructive,
                ),
                const SizedBox(height: 16),
                Text(
                  'Access Denied',
                  style: GoogleFonts.poppins(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'QSR POS is not enabled for your account.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.mutedTextColor),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.bgColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWidePos =
                ResponsiveBreakpoints.isWidePos(constraints.maxWidth);
            final posMainColumn = Column(
              children: [
                // ─── Header ────────────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Row(
                    children: [
                      if (_activeTableName != null) ...[
                        IconButton(
                          icon: Icon(
                            Icons.arrow_back,
                            color: context.isDark
                                ? const Color(0xFFA78BFA)
                                : const Color(0xFF6D28D9),
                          ),
                          onPressed: () {
                            setState(() => _activeTableName = null);
                          },
                        ),
                        const SizedBox(width: 4),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(4),
                          child: const Icon(
                            LucideIcons.zap,
                            color: Color(0xFF8B5CF6),
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _activeTableName != null
                                  ? 'TABLE PUNCH'
                                  : _restaurantLabel.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF8B5CF6),
                                letterSpacing: 1.2,
                              ),
                            ),
                            Text(
                              _activeTableName != null
                                  ? 'Table $_activeTableName'
                                  : 'QSR POS',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: context.isDark
                                    ? const Color(0xFFC4B5FD)
                                    : const Color(0xFF6D28D9),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Active Orders History Button with orange count badge
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: context.surfaceMutedColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: context.borderColor),
                            ),
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                LucideIcons.history,
                                color: context.textColor,
                                size: 19,
                              ),
                              tooltip: 'Active Orders',
                              onPressed: _openActiveOrdersSheet,
                            ),
                          ),
                          if (_activeOrdersCount > 0)
                            Positioned(
                              top: -3,
                              right: -3,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEA580C),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: context.bgColor,
                                    width: 1.5,
                                  ),
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                child: Center(
                                  child: Text(
                                    _activeOrdersCount > 99
                                        ? '99+'
                                        : '$_activeOrdersCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 8),

                      // Quick Actions Kebab Button
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: context.surfaceMutedColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: context.borderColor),
                        ),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            LucideIcons.moreVertical,
                            color: context.textColor,
                            size: 19,
                          ),
                          tooltip: 'Quick Actions',
                          onPressed: _showQuickActionsMenu,
                        ),
                      ),
                    ],
                  ),
                ),

                // ─── Sub-header: Order Mode Selector ──────────────────────
                QsrModeSelector(
                  selectedMode: _modeKey(_selectedMode),
                  modeCounts:
                      _activeModeCounts.isNotEmpty ? _activeModeCounts : null,
                  onModeChanged: (modeKey) {
                    final next = _modeFromKey(modeKey);
                    setState(() {
                      _selectedMode = next;
                      if (next != OrderMode.dineIn) {
                        _activeTableName = null;
                        _activeTableId = null;
                        context
                            .read<CartBloc>()
                            .setCustomerOrTable(next.name.toUpperCase());
                      }
                    });
                  },
                ),

                const SizedBox(height: 4),

                // ─── Content Body: Table Selection OR Menu Grid ────────────
                Expanded(
                  child: (_selectedMode == OrderMode.dineIn &&
                          _activeTableName == null)
                      ? _buildTableSelectionCard()
                      : _buildMenuGrid(),
                ),

                // ─── Bottom Floating Cart Bar (Phone/Narrow only) ──────────
                if (!isWidePos) _buildCartSummaryBar(),
              ],
            );

            if (!isWidePos) return posMainColumn;

            // Tablet / Desktop Split-Pane POS
            return Row(
              children: [
                Expanded(child: posMainColumn),
                const SizedBox(
                  width: 350,
                  child: CartDrawer(isBottomSheet: false),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ─── "Select Table" Card ───────────────────────────────────────────────────
  Widget _buildTableSelectionCard() {
    final totalCount = _tables.length;
    final busyCount = _tables.where((t) => t['status'] == 'occupied').length;
    final freeCount = totalCount - busyCount;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card Header: "Select Table" + Status Badges
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Select\nTable',
                style: GoogleFonts.poppins(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: context.textColor,
                  height: 1.15,
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      _TableStatPill(
                        dotColor: const Color(0xFF94A3B8),
                        bgColor: context.surfaceMutedColor,
                        textColor: const Color(0xFF64748B),
                        label: '$totalCount total',
                      ),
                      const SizedBox(width: 6),
                      _TableStatPill(
                        dotColor: const Color(0xFFEA580C),
                        bgColor: const Color(0xFFFFEDD5),
                        textColor: const Color(0xFFC2410C),
                        label: '$busyCount busy',
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _TableStatPill(
                    dotColor: const Color(0xFF16A34A),
                    bgColor: const Color(0xFFDCFCE7),
                    textColor: const Color(0xFF15803D),
                    label: '$freeCount free',
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Responsive Table Grid (2-col on phone, wider on tablet/desktop)
          Expanded(
            child: _isLoadingTables
                ? const Center(child: CircularProgressIndicator())
                : _tables.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.layoutGrid,
                              size: 36,
                              color: context.mutedTextColor,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No tables found',
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: _loadTablesFromDb,
                              icon: const Icon(LucideIcons.refreshCw, size: 15),
                              label: const Text('Refresh'),
                            ),
                          ],
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 900
                              ? 4
                              : constraints.maxWidth >= 600
                                  ? 3
                                  : 2;
                          return RefreshIndicator(
                            onRefresh: () async {
                              await _loadTablesFromDb();
                              await _refreshRevenueAndCounts();
                            },
                            child: GridView.builder(
                              itemCount: _tables.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 12,
                                mainAxisExtent: 136,
                              ),
                              itemBuilder: (context, index) {
                                final tbl = _tables[index];
                                final tId = tbl['id']?.toString() ?? '';
                                final isOccupied = tbl['status'] == 'occupied';
                                final pendingCount =
                                    (tbl['pendingCount'] as num?)?.toInt() ?? 0;
                                final total = (tbl['total'] is num)
                                    ? (tbl['total'] as num).toDouble()
                                    : 0.0;
                                final elapsedMinutes =
                                    tbl['elapsedMinutes'] as int?;
                                final hasReadyOrder =
                                    tbl['hasReadyOrder'] == true;
                                final resolvedStatus =
                                    tbl['cardStatus'] is QsrTableCardStatus
                                        ? tbl['cardStatus'] as QsrTableCardStatus
                                        : QsrTableCard.resolveStatus(
                                            rawStatus: isOccupied
                                                ? 'occupied'
                                                : 'available',
                                            elapsedMinutes: elapsedMinutes,
                                            pendingCount: pendingCount,
                                            hasReadyOrder: hasReadyOrder,
                                          );

                                return QsrTableCard(
                                  name: tbl['name']?.toString() ?? 'T',
                                  capacity:
                                      (tbl['capacity'] as num?)?.toInt() ?? 4,
                                  status: resolvedStatus,
                                  pendingCount: pendingCount,
                                  pendingAmount: total,
                                  elapsedMinutes: elapsedMinutes,
                                  isSelected: _activeTableId == tId,
                                  isLoading: _recallingTableId == tId,
                                  currencyFormatter: currencyFormatter,
                                  onTap: () => _selectTable(tbl),
                                  onShift: isOccupied
                                      ? () => _showTransferTableDialog(tbl)
                                      : null,
                                );
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  // ─── Menu Catalog View using Wave 2A QsrMenuGridView ───────────────────────
  Widget _buildMenuGrid() {
    return BlocBuilder<CartBloc, CartState>(
      buildWhen: (prev, curr) => prev.items != curr.items,
      builder: (context, cartState) {
        final quantities = <String, num>{};
        for (final ci in cartState.items) {
          final qty = ci.isHalf ? ci.quantity * 0.5 : ci.quantity;
          quantities[ci.menuItemId] = (quantities[ci.menuItemId] ?? 0) + qty;
        }

        return QsrMenuGridView(
          items: _catalog,
          itemQuantities: quantities,
          selectedCategory: _selectedCategory,
          searchQuery: _searchQuery,
          currencyFormatter: currencyFormatter,
          isLoading: _isLoadingCatalog,
          errorMessage: _catalogError,
          onRetry: _loadCatalogFromDb,
          onCategoryChanged: (cat) => setState(() => _selectedCategory = cat),
          onSearchChanged: (q) => setState(() => _searchQuery = q),
          onItemTap: (item) => _handleItemTap(context, item),
          onOutOfStockTap: (item) => _handleItemTap(context, item),
          onCustomItemTap: () => _openCustomItemDialog(context),
        );
      },
    );
  }

  // ─── Floating Cart Summary Bar (Phone/Narrow only) ─────────────────────────
  Widget _buildCartSummaryBar() {
    return BlocBuilder<CartBloc, CartState>(
      builder: (context, state) {
        if (state.items.isEmpty) return const SizedBox.shrink();

        return GestureDetector(
          onTap: () => CartDrawer.showAsBottomSheet(context),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(
                      LucideIcons.shoppingCart,
                      color: Colors.white,
                      size: 22,
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${state.totalQuantity}',
                          style: const TextStyle(
                            color: Color(0xFF1E293B),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 14),
                Text(
                  '${state.totalQuantity} items',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                Text(
                  currencyFormatter.format(state.grandTotal),
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  LucideIcons.chevronUp,
                  color: Colors.white,
                  size: 20,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<MenuItem> _buildSampleCatalog() {
    return const [
      MenuItem(
        id: '1',
        name: 'Paneer Kathi Roll',
        category: 'Rolls',
        price: 140.0,
        isVeg: true,
        modifiers: [
          MenuItemModifier(id: 'm1', name: 'Extra Cheese', price: 30.0),
          MenuItemModifier(id: 'm2', name: 'Spicy Mayo', price: 20.0),
        ],
      ),
      MenuItem(
        id: '2',
        name: 'Chicken Tikka Roll',
        category: 'Rolls',
        price: 180.0,
        isVeg: false,
      ),
      MenuItem(
        id: '3',
        name: 'Hyderabadi Chicken Biryani',
        category: 'Biryani',
        price: 280.0,
        isVeg: false,
      ),
      MenuItem(
        id: '4',
        name: 'Subz Veg Biryani',
        category: 'Biryani',
        price: 220.0,
        isVeg: true,
      ),
      MenuItem(
        id: '5',
        name: 'Butter Chicken Masala',
        category: 'Curries',
        price: 320.0,
        isVeg: false,
      ),
      MenuItem(
        id: '6',
        name: 'Dal Makhani Special',
        category: 'Curries',
        price: 240.0,
        isVeg: true,
      ),
      MenuItem(
        id: '7',
        name: 'Garlic Butter Naan',
        category: 'Breads',
        price: 60.0,
        isVeg: true,
      ),
      MenuItem(
        id: '8',
        name: 'Masala Chai',
        category: 'Beverages',
        price: 40.0,
        isVeg: true,
      ),
      MenuItem(
        id: '9',
        name: 'Cold Coffee with Ice Cream',
        category: 'Beverages',
        price: 120.0,
        isVeg: true,
      ),
      MenuItem(
        id: '10',
        name: 'Gulab Jamun (2 pcs)',
        category: 'Desserts',
        price: 70.0,
        isVeg: true,
        isAvailable: false,
      ),
    ];
  }
}

class _TableStatPill extends StatelessWidget {
  final Color dotColor;
  final Color bgColor;
  final Color textColor;
  final String label;

  const _TableStatPill({
    required this.dotColor,
    required this.bgColor,
    required this.textColor,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(radius: 3, backgroundColor: dotColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Live stateful wrapper for [QsrActiveOrdersSheet] wired to
/// [QsrOrderCheckoutService.fetchActiveOrders] and Supabase/offline mutations.
class _LiveActiveOrdersModal extends StatefulWidget {
  final String restaurantId;
  final QsrOrderCheckoutService checkoutService;
  final NumberFormat currencyFormatter;
  final bool soundEnabled;
  final VoidCallback onToggleSound;
  final VoidCallback onCountsChanged;
  final void Function(QsrActiveOrderItem item, Map<String, dynamic> rawRow)
      onRecall;
  final void Function(QsrActiveOrderItem item, Map<String, dynamic> rawRow)
      onPay;
  final VoidCallback onOrderDeleted;

  const _LiveActiveOrdersModal({
    required this.restaurantId,
    required this.checkoutService,
    required this.currencyFormatter,
    required this.soundEnabled,
    required this.onToggleSound,
    required this.onCountsChanged,
    required this.onRecall,
    required this.onPay,
    required this.onOrderDeleted,
  });

  @override
  State<_LiveActiveOrdersModal> createState() => _LiveActiveOrdersModalState();
}

class _LiveActiveOrdersModalState extends State<_LiveActiveOrdersModal> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  late bool _soundEnabled;
  String _statusFilter = 'all';
  String _dateFilter = 'today';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _soundEnabled = widget.soundEnabled;
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final rows = await widget.checkoutService.fetchActiveOrders(
      widget.restaurantId,
      dateFilter: _dateFilter,
      search: _searchQuery,
    );
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  QsrActiveOrderItem _mapRow(Map<String, dynamic> row) {
    final compMap = row['item_completion_status'] is Map
        ? Map<String, dynamic>.from(row['item_completion_status'] as Map)
        : <String, dynamic>{};
    final rawItems = OrderPayloadHelper.parseOrderItems(row);
    final lineItems = <QsrActiveOrderLineItem>[];
    for (var i = 0; i < rawItems.length; i++) {
      final it = rawItems[i];
      final id = (it['id']?.toString().isNotEmpty == true)
          ? it['id'].toString()
          : '$i';
      final done = compMap[id] == true || compMap['$i'] == true;
      lineItems.add(
        QsrActiveOrderLineItem(
          id: id,
          name: it['name']?.toString() ?? 'Item',
          quantity: (it['quantity'] as num?)?.toDouble() ?? 1.0,
          price: (it['price'] as num?)?.toDouble() ?? 0.0,
          isCompleted: done,
          isComplimentary: it['is_complimentary'] == true,
          notes: it['notes']?.toString() ?? '',
        ),
      );
    }

    final totalRaw = row['total'];
    final computed = lineItems.fold<double>(
      0.0,
      (s, it) => s + (it.isComplimentary ? 0.0 : it.price * it.quantity),
    );
    final total = (totalRaw is num && totalRaw > 0)
        ? totalRaw.toDouble()
        : computed;

    final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '')
            ?.toLocal() ??
        DateTime.now();

    final isKotOnly = row['is_kot_only'] == true;
    final koId = row['kitchen_order_id']?.toString() ??
        (isKotOnly ? row['id']?.toString() : null);

    return QsrActiveOrderItem(
      id: koId ?? row['id']?.toString() ?? '',
      orderId: isKotOnly ? row['order_id']?.toString() : row['id']?.toString(),
      orderNumber: row['order_number']?.toString(),
      tableName: (row['table_number'] ?? row['entity_name'])?.toString(),
      orderType:
          (row['order_type'] ?? row['source'] ?? 'dine_in').toString(),
      customerName: row['customer_name']?.toString(),
      customerPhone: row['customer_phone']?.toString(),
      status: (row['kitchen_status'] ?? row['status'] ?? 'new').toString(),
      priority: (row['priority'] ?? 'normal').toString(),
      totalAmount: total,
      createdAt: createdAt,
      items: lineItems,
      source: row['source']?.toString(),
      ncReason: row['nc_reason']?.toString(),
    );
  }

  Future<void> _toggleItem(
    QsrActiveOrderItem item,
    QsrActiveOrderLineItem line,
    bool completed,
  ) async {
    final rowIndex = _rows.indexWhere(
      (r) =>
          (r['kitchen_order_id']?.toString() ?? r['id']?.toString()) == item.id,
    );
    if (rowIndex < 0) return;

    final row = Map<String, dynamic>.from(_rows[rowIndex]);
    final compMap = row['item_completion_status'] is Map
        ? Map<String, dynamic>.from(row['item_completion_status'] as Map)
        : <String, dynamic>{};
    compMap[line.id] = completed;
    row['item_completion_status'] = compMap;
    setState(() => _rows[rowIndex] = row);

    final koId = row['kitchen_order_id']?.toString() ??
        (row['is_kot_only'] == true ? row['id']?.toString() : null);
    if (koId == null || koId.isEmpty) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('kitchen_orders')
            .update({
              'item_completion_status': compMap,
              'updated_at': nowIso,
            })
            .eq('id', koId);
        return;
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
      }
    }
    await OfflineSyncManager().enqueueWrite(
      type: 'kitchen_order',
      operation: 'update',
      payload: {
        'id': koId,
        'item_completion_status': compMap,
        'updated_at': nowIso,
      },
    );
  }

  Future<void> _changePriority(QsrActiveOrderItem item, String priority) async {
    final rowIndex = _rows.indexWhere(
      (r) =>
          (r['kitchen_order_id']?.toString() ?? r['id']?.toString()) == item.id,
    );
    if (rowIndex < 0) return;

    final row = Map<String, dynamic>.from(_rows[rowIndex]);
    row['priority'] = priority;
    setState(() => _rows[rowIndex] = row);

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final koId = row['kitchen_order_id']?.toString() ??
        (row['is_kot_only'] == true ? row['id']?.toString() : null);
    final orderId = item.orderId;

    if (ConnectivityService().isOnline.value) {
      try {
        if (koId != null && koId.isNotEmpty) {
          await SupabaseConfig.client
              .from('kitchen_orders')
              .update({'priority': priority, 'updated_at': nowIso})
              .eq('id', koId);
        }
        if (orderId != null && orderId.isNotEmpty) {
          await SupabaseConfig.client
              .from('orders')
              .update({'priority': priority, 'updated_at': nowIso})
              .eq('id', orderId);
        }
        return;
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
      }
    }
    if (koId != null && koId.isNotEmpty) {
      await OfflineSyncManager().enqueueWrite(
        type: 'kitchen_order',
        operation: 'update',
        payload: {'id': koId, 'priority': priority, 'updated_at': nowIso},
      );
    }
  }

  Future<void> _deleteOrder(QsrActiveOrderItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Cancel Order?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Cancel ${item.tableName ?? item.customerName ?? 'this order'}? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
            ),
            child: const Text(
              'Cancel Order',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final row = _rows.firstWhere(
      (r) =>
          (r['kitchen_order_id']?.toString() ?? r['id']?.toString()) == item.id,
      orElse: () => {},
    );
    final koId = row['kitchen_order_id']?.toString() ??
        (row['is_kot_only'] == true ? row['id']?.toString() : null);
    final orderId = item.orderId;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    var onlineOk = false;
    if (ConnectivityService().isOnline.value) {
      try {
        if (koId != null && koId.isNotEmpty) {
          await SupabaseConfig.client
              .from('kitchen_orders')
              .update({'status': 'cancelled', 'updated_at': nowIso})
              .eq('id', koId);
        }
        if (orderId != null && orderId.isNotEmpty) {
          await SupabaseConfig.client
              .from('orders')
              .update({'status': 'cancelled', 'updated_at': nowIso})
              .eq('id', orderId);
        }
        onlineOk = true;
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
      }
    }
    if (!onlineOk) {
      if (koId != null && koId.isNotEmpty) {
        await OfflineSyncManager().enqueueWrite(
          type: 'kitchen_order',
          operation: 'update',
          payload: {'id': koId, 'status': 'cancelled', 'updated_at': nowIso},
        );
      }
      if (orderId != null && orderId.isNotEmpty) {
        await OfflineSyncManager().enqueueWrite(
          type: 'order',
          operation: 'update',
          payload: {'id': orderId, 'status': 'cancelled', 'updated_at': nowIso},
        );
      }
    }

    await _load();
    widget.onCountsChanged();
    widget.onOrderDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final mapped = _rows.map(_mapRow).toList();
    return QsrActiveOrdersSheet(
      orders: mapped,
      isLoading: _loading,
      soundEnabled: _soundEnabled,
      selectedStatusFilter: _statusFilter,
      selectedDateFilter: _dateFilter,
      initialSearchQuery: _searchQuery,
      currencyFormatter: widget.currencyFormatter,
      onToggleSound: () {
        setState(() => _soundEnabled = !_soundEnabled);
        widget.onToggleSound();
      },
      onRefresh: () {
        _load();
        widget.onCountsChanged();
      },
      onFilterChanged: (status, date, search) {
        final shouldReload = date != _dateFilter || search != _searchQuery;
        setState(() {
          _statusFilter = status;
          _dateFilter = date;
          _searchQuery = search;
        });
        if (shouldReload) _load();
      },
      onToggleItem: _toggleItem,
      onPriorityChanged: _changePriority,
      onDelete: _deleteOrder,
      onRecall: (item) {
        final row = _rows.firstWhere(
          (r) =>
              (r['kitchen_order_id']?.toString() ?? r['id']?.toString()) ==
              item.id,
          orElse: () => {},
        );
        widget.onRecall(item, row);
      },
      onPay: (item) {
        final row = _rows.firstWhere(
          (r) =>
              (r['kitchen_order_id']?.toString() ?? r['id']?.toString()) ==
              item.id,
          orElse: () => {},
        );
        widget.onPay(item, row);
      },
    );
  }
}

/// Live stateful wrapper for [QsrPastOrdersSheet] wired to
/// [QsrOrderCheckoutService.fetchPastOrders], Reprint, and WhatsApp resend.
class _LivePastOrdersModal extends StatefulWidget {
  final String restaurantId;
  final QsrOrderCheckoutService checkoutService;
  final NumberFormat currencyFormatter;
  final Future<void> Function(QsrPastOrderItem order, Map<String, dynamic> raw)
      onReprint;
  final Future<void> Function(QsrPastOrderItem order) onWhatsApp;

  const _LivePastOrdersModal({
    required this.restaurantId,
    required this.checkoutService,
    required this.currencyFormatter,
    required this.onReprint,
    required this.onWhatsApp,
  });

  @override
  State<_LivePastOrdersModal> createState() => _LivePastOrdersModalState();
}

class _LivePastOrdersModalState extends State<_LivePastOrdersModal> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String _statusFilter = 'all';
  String _dateFilter = 'today';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final rows = await widget.checkoutService.fetchPastOrders(
      widget.restaurantId,
      dateFilter: _dateFilter,
      search: _searchQuery,
    );
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  QsrPastOrderItem _mapRow(Map<String, dynamic> row) {
    final parsed = OrderPayloadHelper.parseOrderItems(row);
    final summary = parsed
        .map((it) => '${it['quantity'] ?? 1}x ${it['name'] ?? 'Item'}')
        .toList();
    final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '')
            ?.toLocal() ??
        DateTime.now();

    return QsrPastOrderItem(
      id: row['id']?.toString() ?? '',
      orderNumber: row['order_number']?.toString(),
      tableName: (row['table_number'] ?? row['entity_name'])?.toString(),
      orderType: (row['order_type'] ?? 'dine_in').toString(),
      customerName: row['customer_name']?.toString(),
      customerPhone: row['customer_phone']?.toString(),
      status: (row['status'] ?? 'completed').toString(),
      paymentMethod: row['payment_method']?.toString(),
      totalAmount: (row['total'] as num?)?.toDouble() ?? 0.0,
      discountAmount: (row['discount_amount'] as num?)?.toDouble() ?? 0.0,
      itemCount: parsed.length,
      itemsSummary: summary,
      createdAt: createdAt,
      ncReason: row['nc_reason']?.toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mapped = _rows.map(_mapRow).toList();
    return QsrPastOrdersSheet(
      orders: mapped,
      isLoading: _loading,
      selectedDateFilter: _dateFilter,
      selectedStatusFilter: _statusFilter,
      currencyFormatter: widget.currencyFormatter,
      onRefresh: _load,
      onFilterChanged: (status, date, search) {
        final shouldReload = date != _dateFilter || search != _searchQuery;
        setState(() {
          _statusFilter = status;
          _dateFilter = date;
          _searchQuery = search;
        });
        if (shouldReload) _load();
      },
      onReprint: (item) {
        final row = _rows.firstWhere(
          (r) => r['id']?.toString() == item.id,
          orElse: () => {},
        );
        widget.onReprint(item, row);
      },
      onWhatsApp: (item) => widget.onWhatsApp(item),
    );
  }
}
