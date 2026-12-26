import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/access/guards.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';

class KDSScreen extends StatefulWidget {
  final bool initialTvMode;
  final List<Map<String, dynamic>>? initialTickets;

  const KDSScreen({
    super.key,
    this.initialTvMode = false,
    this.initialTickets,
  });

  @override
  State<KDSScreen> createState() => _KDSScreenState();
}

class _KDSScreenState extends State<KDSScreen> {
  String _selectedStation = 'All';
  bool _isLoading = false;
  late bool _tvMode;
  double _tvFontScale = 1.15;
  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _rawKotRows = [];
  RealtimeChannel? _kotChannel;

  @override
  void initState() {
    super.initState();
    _tvMode = widget.initialTvMode;
    if (_tvMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    if (widget.initialTickets != null) {
      _tickets = widget.initialTickets!;
    } else {
      _loadTickets();
      _setupRealtimeSubscription();
    }
  }

  @override
  void dispose() {
    if (_tvMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _kotChannel?.unsubscribe();
    super.dispose();
  }

  void _toggleTvMode() {
    setState(() => _tvMode = !_tvMode);
    if (_tvMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _setupRealtimeSubscription() {
    final restaurantId = AccessController().restaurantId;
    if (restaurantId == null || restaurantId.isEmpty) return;
    try {
      _kotChannel = SupabaseConfig.client
          .channel('kds:kitchen_orders:$restaurantId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'kitchen_orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: _applyRealtimeKotEvent,
          )
          .subscribe();
    } catch (e) {
      debugPrint('[KDSScreen] Realtime setup note: $e');
    }
  }

  static bool _isActiveKotStatus(dynamic status) {
    final st = (status ?? '').toString().toLowerCase();
    return st == 'new' ||
        st == 'pending' ||
        st == 'cooking' ||
        st == 'preparing';
  }

  void _applyRealtimeKotEvent(PostgresChangePayload payload) {
    if (!mounted) return;
    final eventType = payload.eventType;
    final newRec = Map<String, dynamic>.from(payload.newRecord);
    final oldRec = Map<String, dynamic>.from(payload.oldRecord);

    if (eventType == PostgresChangeEvent.delete) {
      final id = oldRec['id']?.toString();
      if (id == null || id.isEmpty) {
        _loadTickets();
        return;
      }
      _rawKotRows =
          _rawKotRows.where((r) => r['id']?.toString() != id).toList();
      setState(() => _tickets = _mapKotRows(_rawKotRows));
      return;
    }

    final id = newRec['id']?.toString();
    if (id == null || id.isEmpty) {
      _loadTickets();
      return;
    }

    final nextRows = List<Map<String, dynamic>>.from(_rawKotRows);
    final idx = nextRows.indexWhere((r) => r['id']?.toString() == id);
    final active = _isActiveKotStatus(newRec['status']);

    if (!active) {
      if (idx != -1) {
        nextRows.removeAt(idx);
      } else {
        return;
      }
    } else if (idx != -1) {
      nextRows[idx] = {...nextRows[idx], ...newRec};
    } else {
      nextRows.add(newRec);
    }

    nextRows.sort((a, b) {
      final da = DateTime.tryParse(a['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final db = DateTime.tryParse(b['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return da.compareTo(db);
    });

    _rawKotRows = nextRows;
    setState(() => _tickets = _mapKotRows(_rawKotRows));
  }

  List<Map<String, dynamic>> _mapKotRows(List<Map<String, dynamic>> rows) {
    return rows.where((row) {
      final st = (row['status'] ?? '').toString().toLowerCase();
      return st == 'new' ||
          st == 'pending' ||
          st == 'cooking' ||
          st == 'preparing';
    }).map<Map<String, dynamic>>((row) {
      final rawItems = row['items'] is List ? (row['items'] as List) : [];
      final items = rawItems.map<Map<String, dynamic>>((item) {
        if (item is Map) {
          return {
            'name': item['name'] ?? 'Item',
            'qty': item['quantity'] ?? item['qty'] ?? 1,
            'notes': item['notes'] is List
                ? (item['notes'] as List).join(', ')
                : (item['notes'] ?? ''),
            'station': item['station'] ?? 'Kitchen',
          };
        }
        return {
          'name': item.toString(),
          'qty': 1,
          'notes': '',
          'station': 'Kitchen',
        };
      }).toList();

      final createdAt =
          DateTime.tryParse(row['created_at']?.toString() ?? '') ??
              DateTime.now();
      final diff = DateTime.now().difference(createdAt).inMinutes;
      final status = (row['status'] ?? '').toString().toLowerCase();
      final isCooking = status == 'cooking' || status == 'preparing';
      final tableNum = row['table_number']?.toString().trim();
      final src = row['source']?.toString().trim();
      final cust = row['customer_name']?.toString().trim();
      final displayTarget = (tableNum != null && tableNum.isNotEmpty)
          ? 'Table $tableNum'
          : ((src != null && src.isNotEmpty)
              ? src
              : ((cust != null && cust.isNotEmpty) ? cust : 'Counter'));

      return {
        'id': row['id'].toString(),
        'order_id': row['order_id']?.toString(),
        'table': displayTarget,
        'elapsed': '${diff}m',
        'status': isCooking ? 'cooking' : 'pending',
        'station': items.isNotEmpty ? items.first['station'] : 'Kitchen',
        'items': items,
        '_offline': row['_offline'] == true,
      };
    }).toList();
  }

  Future<void> _loadTickets() async {
    setState(() => _isLoading = true);
    final restaurantId = AccessController().restaurantId;

    if (restaurantId != null && restaurantId.isNotEmpty) {
      List<Map<String, dynamic>> rows = [];
      if (ConnectivityService().isOnline.value) {
        try {
          final kotRes = await SupabaseConfig.client
              .from('kitchen_orders')
              .select(
                'id, order_id, source, table_number, customer_name, status, priority, round_number, created_at, items',
              )
              .eq('restaurant_id', restaurantId)
              .inFilter('status', ['new', 'pending', 'cooking', 'preparing'])
              .order('created_at', ascending: true);

          rows = List<Map<String, dynamic>>.from(kotRes);
          await OfflineSyncManager().saveSnapshot(
            'kitchen_orders',
            restaurantId,
            rows,
          );
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          debugPrint('[KDSScreen] Error loading tickets: $e');
          ConnectivityService().reportNetworkFailure();
        }
      }

      if (rows.isEmpty) {
        rows = await OfflineSyncManager().loadSnapshot(
          'kitchen_orders',
          restaurantId,
        );
      }
      final merged = await OfflineSyncManager().mergeWithMirrors(
        'kitchen_orders',
        restaurantId,
        rows,
      );

      if (merged.isNotEmpty || !kDebugMode) {
        if (!mounted) return;
        _rawKotRows = merged;
        setState(() {
          _tickets = _mapKotRows(merged);
          _isLoading = false;
        });
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _tickets = kDebugMode ? _getDemoTickets() : [];
      _isLoading = false;
    });
  }

  List<Map<String, dynamic>> _getDemoTickets() {
    return [
      {
        'id': '101',
        'table': 'Table 4',
        'elapsed': '4m',
        'status': 'cooking',
        'station': 'Curry',
        'items': [
          {'name': 'Butter Chicken', 'qty': 2, 'notes': 'Less spicy', 'station': 'Curry'},
          {'name': 'Garlic Naan', 'qty': 4, 'notes': '', 'station': 'Tandoor'},
        ]
      },
      {
        'id': '102',
        'table': 'QSR Counter',
        'elapsed': '1m',
        'status': 'pending',
        'station': 'Tandoor',
        'items': [
          {'name': 'Paneer Tikka Roll', 'qty': 1, 'notes': 'Extra chutney', 'station': 'Tandoor'},
          {'name': 'Cold Coffee', 'qty': 1, 'notes': '', 'station': 'Beverage'},
        ]
      },
    ];
  }

  List<Map<String, dynamic>> get _filteredTickets {
    if (_selectedStation == 'All') return _tickets;
    return _tickets.where((t) {
      final station = (t['station'] ?? 'Curry').toString().toLowerCase();
      return station == _selectedStation.toLowerCase();
    }).toList();
  }

  Future<void> _advanceTicketStatus(Map<String, dynamic> ticket) async {
    final hasMutationAccess = AccessController().hasPermission('kitchen.manage') ||
        AccessController().hasPermission('kitchen.view') ||
        AccessController().isAdmin;

    if (!hasMutationAccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access denied: kitchen write permission required'),
          backgroundColor: AppColors.destructive,
        ),
      );
      return;
    }

    final isCooking = ticket['status'] == 'cooking';
    final nextDbStatus = isCooking ? 'ready' : 'preparing';
    final linkedOrderId = ticket['order_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final restaurantId = AccessController().restaurantId;

    var updatedOnline = false;
    if (restaurantId != null &&
        restaurantId.isNotEmpty &&
        ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('kitchen_orders')
            .update({
              'status': nextDbStatus,
              'bumped_at': isCooking ? nowIso : null,
              'started_at': !isCooking ? nowIso : null,
              'updated_at': nowIso,
            })
            .eq('id', ticket['id']);

        if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
          if (!isCooking) {
            await SupabaseConfig.client
                .from('orders')
                .update({'status': 'preparing', 'updated_at': nowIso})
                .eq('id', linkedOrderId);
          } else {
            final siblings = await SupabaseConfig.client
                .from('kitchen_orders')
                .select('id, status')
                .eq('order_id', linkedOrderId);

            final allReady = siblings.every((s) {
              final st = s['status']?.toString().toLowerCase();
              return st == 'ready' || st == 'completed';
            });

            if (allReady) {
              await SupabaseConfig.client
                  .from('orders')
                  .update({'status': 'ready', 'updated_at': nowIso})
                  .eq('id', linkedOrderId);
            }
          }
        }
        ConnectivityService().reportNetworkSuccess();
        updatedOnline = true;
      } catch (e) {
        debugPrint('[KDSScreen] Remote update error, queuing offline: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!updatedOnline && restaurantId != null && restaurantId.isNotEmpty) {
      await OfflineSyncManager().enqueueWrite(
        type: 'kitchen_order',
        operation: 'update',
        payload: {
          'id': ticket['id'].toString(),
          'status': nextDbStatus,
          'bumped_at': isCooking ? nowIso : null,
          'started_at': !isCooking ? nowIso : null,
          'updated_at': nowIso,
        },
      );
      await OfflineSyncManager().upsertLocalMirror(
        'kitchen_orders',
        restaurantId,
        {'id': ticket['id'].toString(), 'status': nextDbStatus},
      );
    }

    if (!mounted) return;
    setState(() {
      if (isCooking) {
        _tickets.removeWhere((t) => t['id'] == ticket['id']);
      } else {
        ticket['status'] = 'cooking';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = Scaffold(
      backgroundColor: _tvMode ? const Color(0xFF090D16) : null,
      appBar: AppBar(
        backgroundColor: _tvMode ? const Color(0xFF0F172A) : null,
        foregroundColor: _tvMode ? Colors.white : null,
        title: Row(
          children: [
            Flexible(
              child: Text(
                _tvMode ? 'Kitchen TV Display' : 'Kitchen Display (KDS)',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                  color: _tvMode ? Colors.white : null,
                ),
              ),
            ),
            if (_tvMode) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.available.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${_filteredTickets.length} ACTIVE • ${DateFormat('hh:mm a').format(DateTime.now())}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.available,
                  ),
                ),
              ),
            ],
          ],
        ),
        elevation: 0,
        actions: [
          if (_tvMode)
            PopupMenuButton<double>(
              tooltip: 'TV Text Size',
              icon: const Icon(LucideIcons.type, color: Colors.white),
              onSelected: (v) => setState(() => _tvFontScale = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 1.0, child: Text('Compact (1.0x)')),
                PopupMenuItem(value: 1.15, child: Text('Standard (1.15x)')),
                PopupMenuItem(value: 1.35, child: Text('Large TV (1.35x)')),
              ],
            ),
          IconButton(
            icon: Icon(_tvMode ? LucideIcons.minimize2 : LucideIcons.tv),
            tooltip: _tvMode ? 'Exit TV Mode' : 'Kitchen TV Mode',
            onPressed: _toggleTvMode,
          ),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw),
            tooltip: 'Refresh Tickets',
            onPressed: _loadTickets,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: ['All', 'Curry', 'Tandoor', 'Beverage', 'Dessert'].map((station) {
                final isSelected = _selectedStation == station;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(station),
                    selected: isSelected,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : (_tvMode ? Colors.white70 : null),
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (_) {
                      setState(() => _selectedStation = station);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const Divider(height: 1),
          if (_isLoading)
            const LinearProgressIndicator(minHeight: 2, color: AppColors.primary),
          Expanded(
            child: _filteredTickets.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.chefHat,
                          size: 48,
                          color: _tvMode ? Colors.white54 : context.mutedTextColor,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No Active Kitchen Tickets',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: _tvMode ? Colors.white : null,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Orders placed in Fast POS will appear here instantly',
                          style: TextStyle(
                            color: _tvMode ? Colors.white60 : context.mutedTextColor,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  )
                : Theme(
                    data: _tvMode ? AppTheme.darkTheme : Theme.of(context),
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(_tvMode ? _tvFontScale : 1.0),
                      ),
                      child: ResponsiveMasonryList<Map<String, dynamic>>(
                        items: _filteredTickets,
                        minTileWidth: _tvMode ? 280 : 320,
                        maxColumns: _tvMode ? 5 : 4,
                        columnSpacing: 14,
                        itemBuilder: (ctx, ticket) => _buildTicketCard(ctx, ticket),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );

    if (!AccessController().isInitialized) {
      return screen;
    }
    return PermissionGuard(
      permission: 'kitchen.view',
      child: screen,
    );
  }

  Widget _buildTicketCard(BuildContext context, Map<String, dynamic> ticket) {
    final isCooking = ticket['status'] == 'cooking';

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isCooking ? AppColors.occupied : context.borderColor,
          width: isCooking ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          '#${ticket['id']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Chip(
                        label: Text(ticket['table']),
                        backgroundColor: context.surfaceMutedColor,
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    const Icon(LucideIcons.clock, size: 14, color: AppColors.occupied),
                    const SizedBox(width: 4),
                    Text(
                      ticket['elapsed'],
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.occupied,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 20),
            ...(ticket['items'] as List).map((item) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item['qty']}x',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['name'],
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if ((item['notes'] ?? '').isNotEmpty)
                            Text(
                              item['notes'],
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.destructive,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      isCooking ? AppColors.available : AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _advanceTicketStatus(ticket),
                child: Text(
                  isCooking ? 'Mark as Ready ✓' : 'Start Cooking →',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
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
