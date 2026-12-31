import 'dart:async';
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
  String _statusTab = 'all'; // all, new, cooking
  bool _todayOnly = true;
  bool _isLoading = false;
  late bool _tvMode;
  double _tvFontScale = 1.15;
  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _rawKotRows = [];
  RealtimeChannel? _kotChannel;
  Timer? _resubscribeTimer;
  bool _isChannelHealthy = false;
  int _resubscribeAttempt = 0;
  final Set<String> _inFlightTicketIds = {};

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
      ConnectivityService().wakeRevision.addListener(_onWake);
      _loadTickets();
      _setupRealtimeSubscription();
    }
  }

  @override
  void dispose() {
    if (widget.initialTickets == null) {
      ConnectivityService().wakeRevision.removeListener(_onWake);
    }
    _resubscribeTimer?.cancel();
    if (_tvMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _disposeChannel();
    super.dispose();
  }

  void _disposeChannel() {
    final ch = _kotChannel;
    _kotChannel = null;
    _isChannelHealthy = false;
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
    if (!mounted || widget.initialTickets != null) return;
    if (!ConnectivityService().isOnline.value) return;
    if (!_isChannelHealthy || _kotChannel == null) {
      _resubscribeTimer?.cancel();
      _resubscribeAttempt = 0;
      _setupRealtimeSubscription();
    }
    _loadTickets(silent: true);
  }

  void _scheduleResubscribe() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (_resubscribeTimer?.isActive ?? false) return;
    const delays = [2, 5, 15];
    final delaySec = delays[_resubscribeAttempt.clamp(0, delays.length - 1)];
    _resubscribeAttempt++;
    _resubscribeTimer = Timer(Duration(seconds: delaySec), () {
      if (!mounted || !ConnectivityService().isOnline.value) return;
      _setupRealtimeSubscription();
    });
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
    _resubscribeTimer?.cancel();
    _disposeChannel();
    try {
      late final RealtimeChannel channel;
      channel = SupabaseConfig.client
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
            callback: (payload) {
              if (!mounted || !identical(_kotChannel, channel)) return;
              _applyRealtimeKotEvent(payload);
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: (payload) {
              if (!mounted || !identical(_kotChannel, channel)) return;
              final newRec = payload.newRecord;
              final orderId = newRec['id']?.toString();
              if (orderId == null || orderId.isEmpty) return;
              final st = (newRec['status'] ?? '').toString().toLowerCase();
              final ps = (newRec['payment_status'] ?? '').toString().toLowerCase();
              final hasPm = (newRec['payment_method'] ?? '').toString().trim().isNotEmpty;
              final isClosed = st == 'completed' ||
                  st == 'cancelled' ||
                  st == 'nc' ||
                  (st == 'pending' &&
                      (ps == 'paid' || ps == 'completed' || ps == 'refunded') &&
                      hasPm);
              if (isClosed) {
                final before = _rawKotRows.length;
                _rawKotRows = _rawKotRows
                    .where((r) => r['order_id']?.toString() != orderId)
                    .toList();
                if (_rawKotRows.length != before) {
                  setState(() => _tickets = _mapKotRows(_rawKotRows));
                }
              }
            },
          );
      _kotChannel = channel;
      channel.subscribe((status, error) {
        if (!mounted || !identical(_kotChannel, channel)) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          _isChannelHealthy = true;
          _resubscribeAttempt = 0;
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          _isChannelHealthy = false;
          debugPrint('[KDSScreen] Realtime $status: $error');
          _scheduleResubscribe();
        }
      });
    } catch (e) {
      debugPrint('[KDSScreen] Realtime setup note: $e');
      _isChannelHealthy = false;
      _scheduleResubscribe();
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

  static String _formatElapsed(int minutes) {
    if (minutes < 0) return '0m';
    if (minutes < 60) return '${minutes}m';
    final hours = minutes ~/ 60;
    final remMin = minutes % 60;
    if (hours < 24) return remMin > 0 ? '${hours}h ${remMin}m' : '${hours}h';
    final days = hours ~/ 24;
    final remHours = hours % 24;
    return remHours > 0 ? '${days}d ${remHours}h' : '${days}d';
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
          ? (tableNum.toLowerCase().startsWith('table')
              ? tableNum
              : 'Table $tableNum')
          : ((src != null && src.isNotEmpty)
              ? src
              : ((cust != null && cust.isNotEmpty) ? cust : 'Counter'));

      return {
        'id': row['id'].toString(),
        'order_id': row['order_id']?.toString(),
        'table': displayTarget,
        'elapsed': _formatElapsed(diff),
        'elapsedMinutes': diff,
        'status': isCooking ? 'cooking' : 'pending',
        'station': items.isNotEmpty ? items.first['station'] : 'Kitchen',
        'items': items,
        '_offline': row['_offline'] == true,
      };
    }).toList();
  }

  Future<void> _loadTickets({bool silent = false}) async {
    if (!silent) {
      setState(() => _isLoading = true);
    }
    final restaurantId = AccessController().restaurantId;

    if (restaurantId != null && restaurantId.isNotEmpty) {
      List<Map<String, dynamic>> rows = [];
      Object? loadError;
      if (ConnectivityService().isOnline.value) {
        try {
          var kotQuery = SupabaseConfig.client
              .from('kitchen_orders')
              .select(
                'id, order_id, source, table_number, customer_name, status, priority, round_number, created_at, items',
              )
              .eq('restaurant_id', restaurantId)
              .inFilter('status', ['new', 'pending', 'cooking', 'preparing']);
          if (_todayOnly) {
            final now = DateTime.now();
            final startOfTodayUtc =
                DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
            kotQuery = kotQuery.gte('created_at', startOfTodayUtc);
          }
          final kotRes = await SupabaseConfig.runRead(
            () => kotQuery.order('created_at', ascending: true),
          );

          final rawKot = List<Map<String, dynamic>>.from(kotRes);
          final orderIds = rawKot
              .map((r) => r['order_id']?.toString())
              .whereType<String>()
              .where((id) => id.isNotEmpty)
              .toSet()
              .toList();

          final closedOrderIds = <String>{};
          if (orderIds.isNotEmpty) {
            try {
              final parentRes = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('orders')
                    .select('id, status, payment_status, payment_method')
                    .inFilter('id', orderIds),
              );
              for (final po in List<Map<String, dynamic>>.from(parentRes)) {
                final st = (po['status'] ?? '').toString().toLowerCase();
                final ps = (po['payment_status'] ?? '').toString().toLowerCase();
                final hasPm =
                    (po['payment_method'] ?? '').toString().trim().isNotEmpty;
                if (st == 'completed' ||
                    st == 'cancelled' ||
                    st == 'nc' ||
                    (st == 'pending' &&
                        (ps == 'paid' || ps == 'completed' || ps == 'refunded') &&
                        hasPm)) {
                  closedOrderIds.add(po['id'].toString());
                }
              }
            } catch (e) {
              debugPrint('[KDSScreen] Parent order check note: $e');
            }
          }

          rows = rawKot.where((r) {
            final oid = r['order_id']?.toString();
            return oid == null || oid.isEmpty || !closedOrderIds.contains(oid);
          }).toList();
          unawaited(
            OfflineSyncManager()
                .saveSnapshot('kitchen_orders', restaurantId, rows)
                .catchError((Object e) {
              debugPrint('[KDSScreen] Snapshot save note: $e');
            }),
          );
          ConnectivityService().reportNetworkSuccess();
        } catch (e) {
          loadError = e;
          debugPrint('[KDSScreen] Error loading tickets: $e');
          if (SupabaseConfig.isTransientNetworkError(e)) {
            ConnectivityService().reportNetworkFailure();
          }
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

      if (loadError != null && !silent && mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              merged.isNotEmpty
                  ? 'Showing cached tickets (sync failed)'
                  : 'Could not load kitchen tickets. Check connection.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.destructive,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () => _loadTickets(),
            ),
          ),
        );
      }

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

  int get _newCount =>
      _stationFilteredTickets.where((t) => t['status'] != 'cooking').length;

  int get _cookingCount =>
      _stationFilteredTickets.where((t) => t['status'] == 'cooking').length;

  int get _lateCount => _stationFilteredTickets
      .where((t) => ((t['elapsedMinutes'] as int?) ?? 0) >= 15)
      .length;

  List<Map<String, dynamic>> get _stationFilteredTickets {
    if (_selectedStation == 'All') return _tickets;
    return _tickets.where((t) {
      final station = (t['station'] ?? 'Curry').toString().toLowerCase();
      return station == _selectedStation.toLowerCase();
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredTickets {
    final base = _stationFilteredTickets;
    if (_statusTab == 'new') {
      return base.where((t) => t['status'] != 'cooking').toList();
    }
    if (_statusTab == 'cooking') {
      return base.where((t) => t['status'] == 'cooking').toList();
    }
    return base;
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

    final ticketId = ticket['id']?.toString() ?? '';
    if (ticketId.isEmpty || !_inFlightTicketIds.add(ticketId)) return;

    final isCooking = ticket['status'] == 'cooking';
    final nextDbStatus = isCooking ? 'ready' : 'preparing';
    final linkedOrderId = ticket['order_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final restaurantId = AccessController().restaurantId;
    final prevTicketsSnapshot = List<Map<String, dynamic>>.from(_tickets);
    final prevRawSnapshot = List<Map<String, dynamic>>.from(_rawKotRows);
    final prevStatus = ticket['status'];

    // Optimistic <50ms UI bump (update _rawKotRows too so realtime remaps never restore it)
    if (mounted) {
      setState(() {
        if (isCooking) {
          _rawKotRows.removeWhere((r) => r['id']?.toString() == ticketId);
          _tickets.removeWhere((t) => t['id']?.toString() == ticketId);
        } else {
          final rawIdx =
              _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
          if (rawIdx != -1) {
            _rawKotRows[rawIdx] = {
              ..._rawKotRows[rawIdx],
              'status': nextDbStatus,
            };
          }
          ticket['status'] = 'cooking';
        }
      });
    }

    try {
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
              final siblings = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('kitchen_orders')
                    .select('id, status')
                    .eq('order_id', linkedOrderId),
              );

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
          if (SupabaseConfig.isTransientNetworkError(e)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      if (!updatedOnline && restaurantId != null && restaurantId.isNotEmpty) {
        try {
          // Persist replayable queue entry BEFORE publishing mirror so UI never outlives a failed enqueue
          await OfflineSyncManager().enqueueWrite(
            type: 'kitchen_order',
            operation: 'update',
            payload: {
              'id': ticketId,
              'status': nextDbStatus,
              'bumped_at': isCooking ? nowIso : null,
              'started_at': !isCooking ? nowIso : null,
              'updated_at': nowIso,
            },
          );
          await OfflineSyncManager().upsertLocalMirror(
            'kitchen_orders',
            restaurantId,
            {'id': ticketId, 'status': nextDbStatus},
          );
        } catch (queueErr) {
          debugPrint('[KDSScreen] Offline enqueue failed, reverting: $queueErr');
          if (mounted) {
            setState(() {
              _rawKotRows = prevRawSnapshot;
              _tickets = prevTicketsSnapshot;
              ticket['status'] = prevStatus;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Failed to update ticket: $queueErr'),
                backgroundColor: AppColors.destructive,
              ),
            );
          }
        }
      }
    } finally {
      _inFlightTicketIds.remove(ticketId);
    }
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
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(_todayOnly ? 'Today' : 'All Time'),
                    selected: _todayOnly,
                    selectedColor: AppColors.available.withValues(alpha: 0.18),
                    checkmarkColor: AppColors.available,
                    avatar: const Icon(LucideIcons.calendar, size: 14),
                    onSelected: (v) {
                      setState(() => _todayOnly = v);
                      _loadTickets();
                    },
                  ),
                ),
                ...['All', 'Curry', 'Tandoor', 'Beverage', 'Dessert'].map((station) {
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
              }),
              ],
            ),
          ),
          const Divider(height: 1),
          // Status pill tabs matching React KDS
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                _buildStatusTabChip('all', 'All', _stationFilteredTickets.length, AppColors.primary),
                const SizedBox(width: 8),
                _buildStatusTabChip('new', 'New', _newCount, const Color(0xFFF97316)),
                const SizedBox(width: 8),
                _buildStatusTabChip('cooking', 'Prep', _cookingCount, AppColors.info),
              ],
            ),
          ),
          if (_lateCount > 0)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.destructive.withValues(alpha: _tvMode ? 0.18 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.destructive.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.alertTriangle,
                    size: 16,
                    color: AppColors.destructive,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$_lateCount Late Order${_lateCount > 1 ? 's' : ''} (>15 min)',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.destructive,
                    ),
                  ),
                ],
              ),
            ),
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

  Widget _buildStatusTabChip(
    String value,
    String label,
    int count,
    Color color,
  ) {
    final selected = _statusTab == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _statusTab = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? color
                : (_tvMode ? const Color(0xFF1E293B) : context.cardColor),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? color : (_tvMode ? Colors.white24 : context.borderColor),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? Colors.white
                      : (_tvMode ? Colors.white70 : context.textColor),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.25)
                      : color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTicketCard(BuildContext context, Map<String, dynamic> ticket) {
    final isCooking = ticket['status'] == 'cooking';
    final elapsedMins = (ticket['elapsedMinutes'] as int?) ?? 0;
    final isLate = elapsedMins >= 15;
    final rawId = (ticket['id'] ?? '').toString();
    final shortId = rawId.length > 6 ? rawId.substring(0, 6).toUpperCase() : rawId.toUpperCase();
    final borderColor = isLate
        ? AppColors.destructive
        : (isCooking ? AppColors.occupied : context.borderColor);

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: borderColor,
          width: (isLate || isCooking) ? 1.8 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (isLate)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.destructive,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'DELAYED',
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: (isCooking
                                      ? AppColors.info
                                      : const Color(0xFFF97316))
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isCooking ? 'PREP' : 'NEW',
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: isCooking
                                    ? AppColors.info
                                    : const Color(0xFFF97316),
                              ),
                            ),
                          ),
                          Text(
                            '#$shortId',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (ticket['table'] ?? 'Counter').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (isLate ? AppColors.destructive : AppColors.occupied)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.clock,
                        size: 13,
                        color: isLate ? AppColors.destructive : AppColors.occupied,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        (ticket['elapsed'] ?? '0m').toString(),
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isLate ? AppColors.destructive : AppColors.occupied,
                        ),
                      ),
                    ],
                  ),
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
