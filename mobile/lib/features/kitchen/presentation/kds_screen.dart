import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/access/guards.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/theme/app_theme.dart';
import 'widgets/kds_sheets.dart';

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

class _KDSScreenState extends State<KDSScreen> with WidgetsBindingObserver {
  static final _clockTimeFmt = DateFormat('hh:mm a');
  bool _appResumed = true;
  // Memoized derived ticket slices so 1s clock ticks never re-filter/re-aggregate.
  List<Map<String, dynamic>>? _memoSourceTickets;
  String? _memoStation;
  List<Map<String, dynamic>> _memoStationTickets = const [];
  List<Map<String, dynamic>> _memoNewTickets = const [];
  List<Map<String, dynamic>> _memoCookingTickets = const [];
  List<Map<String, dynamic>> _memoReadyTickets = const [];
  List<MapEntry<String, int>> _memoAllDay = const [];
  int _memoAllDayTotal = 0;

  void _ensureTicketDerived() {
    if (identical(_memoSourceTickets, _tickets) &&
        _memoStation == _selectedStation) {
      return;
    }
    _memoSourceTickets = _tickets;
    _memoStation = _selectedStation;
    final filtered =
        _tickets.where((t) => kdsStationMatches(t, _selectedStation)).toList();
    _memoStationTickets = filtered;
    _memoNewTickets = filtered.where((t) => t['status'] == 'pending').toList();
    _memoCookingTickets =
        filtered.where((t) => t['status'] == 'cooking').toList();
    _memoReadyTickets = filtered.where((t) => t['status'] == 'ready').toList();
    _memoAllDay = computeAllDayPrep(filtered);
    _memoAllDayTotal = _memoAllDay.fold<int>(0, (s, e) => s + e.value);
  }

  String _selectedStation = 'All';
  String _dateRange = 'today'; // today, yesterday, last7days, thisMonth, all
  String _statusTab = 'new'; // new, cooking, ready, all, allday
  bool _showAllDayDesktop = false;
  bool _isLoading = false;
  String? _loadError;
  bool _compactItems = false;
  final Set<String> _expandedCompactIds = {};

  late bool _tvMode;
  double _tvFontScale = 1.15;
  bool _tvShowControls = true;

  bool _soundEnabled = true;
  bool _overdueAlertEnabled = true;
  String _voiceLang = 'mr';
  double _voiceRate = 0.95;

  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _rawKotRows = [];
  Map<String, dynamic>? _lastBumpedTicket;
  Map<String, dynamic>? _lastBumpedRawRow;

  RealtimeChannel? _kotChannel;
  Timer? _resubscribeTimer;
  Timer? _clockTimer;
  Timer? _overdueTimer;
  DateTime _now = DateTime.now();
  bool _isChannelHealthy = false;
  int _resubscribeAttempt = 0;
  final Set<String> _inFlightTicketIds = {};
  final Map<String, Future<void>> _itemWriteChains = {};
  final Map<String, Future<void>> _priorityWriteChains = {};
  final Map<String, Map<String, dynamic>> _pendingItemPatches = {};
  final Map<String, int> _pendingItemCounts = {};
  final Map<String, int> _localItemEditGen = {};
  final Map<String, String> _pendingPriorities = {};
  final Map<String, int> _pendingPrioritySeq = {};
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tvMode = widget.initialTvMode;
    if (_tvMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    if (widget.initialTickets != null) {
      _tickets = widget.initialTickets!.map(_normalizeInjectedTicket).toList();
      _statusTab = _tickets.any((t) => t['status'] == 'pending') ? 'new' : 'all';
    } else {
      _loadAudioPrefs();
      ConnectivityService().wakeRevision.addListener(_onWake);
      _loadTickets();
      _setupRealtimeSubscription();
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_appResumed || !TickerMode.of(context)) return;
        setState(() => _now = DateTime.now());
      });
      _overdueTimer = Timer.periodic(const Duration(minutes: 3), (_) {
        if (!mounted || !_soundEnabled || !_overdueAlertEnabled) return;
        final hasOverdue = _tickets.any((t) {
          final st = (t['status'] ?? '').toString();
          if (st == 'ready') return false;
          return _elapsedSeconds(t) >= 20 * 60;
        });
        if (hasOverdue) {
          HapticFeedback.heavyImpact();
          SystemSound.play(SystemSoundType.alert);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextResumed = state == AppLifecycleState.resumed;
    if (nextResumed != _appResumed) {
      _appResumed = nextResumed;
      if (nextResumed && mounted && TickerMode.of(context)) {
        setState(() => _now = DateTime.now());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _overdueTimer?.cancel();
    _resubscribeTimer?.cancel();
    if (widget.initialTickets == null) {
      ConnectivityService().wakeRevision.removeListener(_onWake);
    }
    if (_tvMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _disposeChannel();
    super.dispose();
  }

  Future<void> _loadAudioPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _soundEnabled = prefs.getBool('kds_sound_enabled') ?? true;
        _overdueAlertEnabled = prefs.getBool('kds_overdue_alert') ?? true;
        _voiceLang = prefs.getString('kds_voice_lang') ?? 'mr';
        _voiceRate = prefs.getDouble('kds_voice_rate') ?? 0.95;
      });
    } catch (_) {}
  }

  Map<String, dynamic> _normalizeInjectedTicket(Map<String, dynamic> t) {
    final items = (t['items'] is List ? t['items'] as List : const [])
        .map<Map<String, dynamic>>((it) {
      if (it is Map) return Map<String, dynamic>.from(it);
      return {'name': it.toString(), 'qty': 1, 'notes': '', 'station': 'Kitchen'};
    }).toList();
    final comp = t['completionStatus'] is List
        ? List<bool>.from((t['completionStatus'] as List).map((e) => e == true))
        : List<bool>.filled(items.length, false);
    final rawStatus = (t['status'] ?? 'pending').toString().toLowerCase();
    final normalizedStatus = rawStatus == 'ready'
        ? 'ready'
        : (rawStatus == 'cooking' || rawStatus == 'preparing')
            ? 'cooking'
            : 'pending';
    return {
      ...t,
      'id': (t['id'] ?? '').toString(),
      'status': normalizedStatus,
      'priority': (t['priority'] ?? 'normal').toString().toLowerCase(),
      'items': items,
      'completionStatus': comp,
    };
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
    SystemChrome.setEnabledSystemUIMode(
      _tvMode ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  static bool _isActiveKotRow(Map<String, dynamic> row) {
    if (row['bumped_at'] != null && row['bumped_at'].toString().isNotEmpty) {
      return false;
    }
    final st = (row['status'] ?? '').toString().toLowerCase();
    return st == 'new' ||
        st == 'pending' ||
        st == 'cooking' ||
        st == 'preparing' ||
        st == 'ready';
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
                _rawKotRows =
                    _rawKotRows.where((r) => r['order_id']?.toString() != orderId).toList();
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
          setState(() {});
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          _isChannelHealthy = false;
          debugPrint('[KDSScreen] Realtime $status: $error');
          if (mounted) setState(() {});
          _scheduleResubscribe();
        }
      });
    } catch (e) {
      debugPrint('[KDSScreen] Realtime setup note: $e');
      _isChannelHealthy = false;
      _scheduleResubscribe();
    }
  }

  void _applyRealtimeKotEvent(PostgresChangePayload payload) {
    if (!mounted) return;
    final eventType = payload.eventType;
    final newRec = Map<String, dynamic>.from(payload.newRecord);
    final oldRec = Map<String, dynamic>.from(payload.oldRecord);

    if (eventType == PostgresChangeEvent.delete) {
      final id = oldRec['id']?.toString();
      if (id == null || id.isEmpty) {
        _loadTickets(silent: true);
        return;
      }
      _rawKotRows = _rawKotRows.where((r) => r['id']?.toString() != id).toList();
      setState(() => _tickets = _mapKotRows(_rawKotRows));
      return;
    }

    final id = newRec['id']?.toString();
    if (id == null || id.isEmpty) {
      _loadTickets(silent: true);
      return;
    }

    final nextRows = List<Map<String, dynamic>>.from(_rawKotRows);
    final idx = nextRows.indexWhere((r) => r['id']?.toString() == id);
    final active = _isActiveKotRow(newRec);

    final pendingPatch = _pendingItemPatches[id];
    final pendingPrio = _pendingPriorities[id];
    final overlay = <String, dynamic>{
      ...?pendingPatch,
      'priority': ?pendingPrio,
    };
    if (!active) {
      if (idx != -1) {
        nextRows.removeAt(idx);
      } else {
        return;
      }
    } else if (idx != -1) {
      nextRows[idx] = {
        ...nextRows[idx],
        ...newRec,
        ...overlay,
      };
    } else {
      nextRows.add({
        ...newRec,
        ...overlay,
      });
      if (_soundEnabled) {
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.alert);
      }
    }

    _rawKotRows = nextRows;
    setState(() => _tickets = _mapKotRows(_rawKotRows));
  }

  bool _isWithinSelectedDateRange(Map<String, dynamic> row) {
    if (_dateRange == 'all') return true;
    final raw = row['created_at']?.toString();
    if (raw == null || raw.isEmpty) return true;
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return true;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    if (_dateRange == 'today') return !dt.isBefore(todayStart);
    if (_dateRange == 'yesterday') {
      final yStart = DateTime(now.year, now.month, now.day - 1);
      return !dt.isBefore(yStart) && dt.isBefore(todayStart);
    }
    if (_dateRange == 'last7days') {
      // Calendar-date math (DST-safe): 6 previous days + today = 7 days
      return !dt.isBefore(DateTime(now.year, now.month, now.day - 6));
    }
    if (_dateRange == 'thisMonth') {
      return !dt.isBefore(DateTime(now.year, now.month, 1));
    }
    return true;
  }

  List<Map<String, dynamic>> _mapKotRows(List<Map<String, dynamic>> rows) {
    final mapped = rows
        .where((r) => _isActiveKotRow(r) && _isWithinSelectedDateRange(r))
        .map<Map<String, dynamic>>((row) {
      final rawItems = row['items'] is List ? (row['items'] as List) : [];
      final rawComp = row['item_completion_status'] is List
          ? (row['item_completion_status'] as List)
          : const [];

      final items = rawItems.map<Map<String, dynamic>>((item) {
        if (item is Map) {
          final notesList = item['notes'] is List
              ? (item['notes'] as List).map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
              : (item['notes'] != null && item['notes'].toString().trim().isNotEmpty
                  ? [item['notes'].toString().trim()]
                  : <String>[]);
          return {
            'name': item['name'] ?? 'Item',
            'qty': item['quantity'] ?? item['qty'] ?? 1,
            'notes': notesList.join(', '),
            'notesList': notesList,
            'station': item['station'] ?? row['station'] ?? 'Kitchen',
            'priority': (item['priority'] ?? 'normal').toString().toLowerCase(),
            'is_addition': item['is_addition'] == true,
            'parent_order_number': item['parent_order_number'],
            'has_allergy': item['has_allergy'] == true || notesList.any(isAllergyNote),
          };
        }
        return {
          'name': item.toString(),
          'qty': 1,
          'notes': '',
          'notesList': <String>[],
          'station': row['station'] ?? 'Kitchen',
          'priority': 'normal',
          'is_addition': false,
          'has_allergy': false,
        };
      }).toList();

      final comp = List<bool>.generate(
        items.length,
        (i) => i < rawComp.length ? rawComp[i] == true : false,
      );

      final createdAt =
          DateTime.tryParse(row['created_at']?.toString() ?? '') ?? DateTime.now();
      final status = (row['status'] ?? '').toString().toLowerCase();
      final normalizedStatus = status == 'ready'
          ? 'ready'
          : (status == 'cooking' || status == 'preparing')
              ? 'cooking'
              : 'pending';
      final tableNum = row['table_number']?.toString().trim();
      final rawSrc = (row['source'] ?? '').toString().trim();
      final cust = row['customer_name']?.toString().trim();
      final server = row['server_name']?.toString().trim();
      final displayTarget = (tableNum != null && tableNum.isNotEmpty)
          ? (tableNum.toLowerCase().startsWith('table') ? tableNum : 'Table $tableNum')
          : (rawSrc.isNotEmpty
              ? rawSrc
              : ((cust != null && cust.isNotEmpty) ? cust : 'Counter'));

      return {
        'id': row['id'].toString(),
        'order_id': row['order_id']?.toString(),
        'table': displayTarget,
        'source': rawSrc.isNotEmpty ? rawSrc : 'DINE-IN',
        'order_type': (row['order_type'] ?? 'dine_in').toString().toLowerCase(),
        'customer_name': cust ?? '',
        'server_name': server ?? '',
        'created_at': createdAt.toIso8601String(),
        'elapsedMinutes': _now.difference(createdAt).inMinutes,
        'status': normalizedStatus,
        'priority': (row['priority'] ?? 'normal').toString().toLowerCase(),
        'station': (row['station'] ?? (items.isNotEmpty ? items.first['station'] : 'Kitchen'))
            .toString(),
        'modified': items.any((i) => i['is_addition'] == true),
        'items': items,
        'completionStatus': comp,
        '_offline': row['_offline'] == true,
      };
    }).toList();

    _sortTickets(mapped);
    return mapped;
  }

  void _sortTickets(List<Map<String, dynamic>> list) {
    // Sort VIP -> RUSH -> Normal, then oldest first so late orders stay on top
    list.sort((a, b) {
      const rank = {'vip': 0, 'rush': 1, 'normal': 2};
      final ra = rank[a['priority']] ?? 2;
      final rb = rank[b['priority']] ?? 2;
      if (ra != rb) return ra.compareTo(rb);
      final ca = DateTime.tryParse(a['created_at']?.toString() ?? '') ?? DateTime.now();
      final cb = DateTime.tryParse(b['created_at']?.toString() ?? '') ?? DateTime.now();
      return ca.compareTo(cb);
    });
  }

  int _elapsedSeconds(Map<String, dynamic> ticket) {
    final iso = ticket['created_at']?.toString();
    if (iso != null) {
      final dt = DateTime.tryParse(iso);
      if (dt != null) return _now.difference(dt).inSeconds.clamp(0, 864000);
    }
    return ((ticket['elapsedMinutes'] as int?) ?? 0) * 60;
  }

  int _elapsedMinutes(Map<String, dynamic> ticket) => _elapsedSeconds(ticket) ~/ 60;

  Future<void> _loadTickets({bool silent = false}) async {
    final gen = ++_loadGen;
    final startEditGens = Map<String, int>.from(_localItemEditGen);
    if (!silent) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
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
                'id, order_id, source, order_type, table_number, customer_name, server_name, station, status, priority, round_number, bumped_at, created_at, items, item_completion_status',
              )
              .eq('restaurant_id', restaurantId)
              .inFilter('status', ['new', 'pending', 'cooking', 'preparing', 'ready'])
              .isFilter('bumped_at', null);

          final now = DateTime.now();
          final todayStart = DateTime(now.year, now.month, now.day);
          if (_dateRange == 'today') {
            kotQuery = kotQuery.gte('created_at', todayStart.toUtc().toIso8601String());
          } else if (_dateRange == 'yesterday') {
            final yStart = DateTime(now.year, now.month, now.day - 1);
            kotQuery = kotQuery
                .gte('created_at', yStart.toUtc().toIso8601String())
                .lt('created_at', todayStart.toUtc().toIso8601String());
          } else if (_dateRange == 'last7days') {
            kotQuery = kotQuery.gte(
              'created_at',
              DateTime(now.year, now.month, now.day - 6).toUtc().toIso8601String(),
            );
          } else if (_dateRange == 'thisMonth') {
            kotQuery = kotQuery.gte(
              'created_at',
              DateTime(now.year, now.month, 1).toUtc().toIso8601String(),
            );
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
              const chunkSize = 100;
              final chunks = <List<String>>[
                for (var i = 0; i < orderIds.length; i += chunkSize)
                  orderIds.sublist(
                    i,
                    i + chunkSize > orderIds.length
                        ? orderIds.length
                        : i + chunkSize,
                  ),
              ];
              final parentBatches = await Future.wait(
                chunks.map(
                  (chunk) => SupabaseConfig.runRead(
                    () => SupabaseConfig.client
                        .from('orders')
                        .select('id, status, payment_status, payment_method')
                        .inFilter('id', chunk),
                  ),
                ),
              );
              for (final batch in parentBatches) {
                for (final po in List<Map<String, dynamic>>.from(batch)) {
                  final st = (po['status'] ?? '').toString().toLowerCase();
                  final ps = (po['payment_status'] ?? '').toString().toLowerCase();
                  final hasPm =
                      (po['payment_method'] ?? '').toString().trim().isNotEmpty;
                  if (st == 'completed' ||
                      st == 'cancelled' ||
                      st == 'nc' ||
                      (st == 'pending' &&
                          (ps == 'paid' ||
                              ps == 'completed' ||
                              ps == 'refunded') &&
                          hasPm)) {
                    closedOrderIds.add(po['id'].toString());
                  }
                }
              }
            } catch (e) {
              debugPrint('[KDSScreen] Parent check note: $e');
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
          debugPrint('[KDSScreen] Load error: $e');
          if (SupabaseConfig.isTransientNetworkError(e)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      if (rows.isEmpty) {
        rows = await OfflineSyncManager().loadSnapshot('kitchen_orders', restaurantId);
      }
      final merged = await OfflineSyncManager().mergeWithMirrors(
        'kitchen_orders',
        restaurantId,
        rows,
      );

      if (!mounted || gen != _loadGen) return;
      if (merged.isNotEmpty || !kDebugMode) {
        // Reconcile any local item/priority edits made after this load began
        final reconciled = merged.map<Map<String, dynamic>>((row) {
          final id = row['id']?.toString() ?? '';
          var next = row;
          if (id.isNotEmpty) {
            final editedDuringLoad =
                (_localItemEditGen[id] ?? 0) != (startEditGens[id] ?? 0);
            if (editedDuringLoad) {
              final curRaw = _rawKotRows.where((r) => r['id']?.toString() == id);
              if (curRaw.isNotEmpty) {
                next = {
                  ...next,
                  'items': curRaw.first['items'],
                  'item_completion_status': curRaw.first['item_completion_status'],
                };
              }
            }
            if (_pendingItemPatches.containsKey(id)) {
              next = {...next, ..._pendingItemPatches[id]!};
            }
            if (_pendingPriorities.containsKey(id)) {
              next = {...next, 'priority': _pendingPriorities[id]};
            }
          }
          return next;
        }).toList();
        _rawKotRows = reconciled;
        setState(() {
          _tickets = _mapKotRows(reconciled);
          _isLoading = false;
          _loadError = loadError != null
              ? (merged.isNotEmpty
                  ? 'Showing cached tickets (sync failed)'
                  : 'Could not load kitchen tickets. Check connection.')
              : null;
        });
        return;
      }
    }

    if (!mounted || gen != _loadGen) return;
    setState(() {
      _tickets = kDebugMode ? _getDemoTickets() : [];
      _isLoading = false;
      _loadError = null;
    });
  }

  List<Map<String, dynamic>> _getDemoTickets() => [
        {
          'id': '101',
          'table': 'Table 4',
          'source': 'QR',
          'order_type': 'dine_in',
          'customer_name': 'Priya D.',
          'server_name': 'Self QR',
          'created_at': DateTime.now().subtract(const Duration(minutes: 21)).toIso8601String(),
          'status': 'pending',
          'priority': 'rush',
          'station': 'Grill',
          'modified': true,
          'items': [
            {
              'name': 'Paneer Tikka Masala',
              'qty': 2,
              'notes': 'Allergy: Nut-free',
              'notesList': ['Allergy: Nut-free'],
              'station': 'Grill',
              'priority': 'first',
              'has_allergy': true,
            },
            {
              'name': 'Garlic Naan',
              'qty': 4,
              'notes': '',
              'notesList': <String>[],
              'station': 'Grill',
              'priority': 'normal',
              'is_addition': true,
              'parent_order_number': '101',
            },
          ],
          'completionStatus': [false, false],
        },
        {
          'id': '102',
          'table': 'QSR Counter',
          'source': 'QSR',
          'order_type': 'takeaway',
          'created_at': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
          'status': 'cooking',
          'priority': 'normal',
          'station': 'Fryer',
          'items': [
            {'name': 'Samosa', 'qty': 2, 'notes': 'Extra chutney', 'notesList': ['Extra chutney'], 'station': 'Fryer', 'priority': 'normal'},
            {'name': 'Cold Coffee', 'qty': 1, 'notes': '', 'notesList': <String>[], 'station': 'Drinks', 'priority': 'last'},
          ],
          'completionStatus': [true, false],
        },
      ];

  bool _canMutate() {
    if (!AccessController().isInitialized) return true;
    final ok = AccessController().hasPermission('kitchen.manage') ||
        AccessController().hasPermission('kitchen.view') ||
        AccessController().isAdmin;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access denied: kitchen write permission required'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
    return ok;
  }

  List<Map<String, dynamic>> get _stationFilteredTickets {
    _ensureTicketDerived();
    return _memoStationTickets;
  }

  int get _lateCount => _stationFilteredTickets
      .where((t) => t['status'] != 'ready' && _elapsedMinutes(t) >= 15)
      .length;

  int get _pendingItemsCount => _stationFilteredTickets
      .where((t) => t['status'] != 'ready')
      .fold<int>(0, (sum, t) {
        final items = (t['items'] as List?) ?? const [];
        final comp = (t['completionStatus'] as List?) ?? const [];
        var rem = 0;
        for (var i = 0; i < items.length; i++) {
          if (i >= comp.length || comp[i] != true) rem++;
        }
        return sum + rem;
      });

  Future<void> _advanceTicketStatus(Map<String, dynamic> ticket) async {
    if (!_canMutate()) return;
    final ticketId = ticket['id']?.toString() ?? '';
    if (ticketId.isEmpty || !_inFlightTicketIds.add(ticketId)) return;

    final curStatus = (ticket['status'] ?? 'pending').toString();
    final isNew = curStatus == 'pending';
    final isCooking = curStatus == 'cooking';
    final isReady = curStatus == 'ready';
    final nextUiStatus = isNew ? 'cooking' : (isCooking ? 'ready' : 'bumped');
    final nextDbStatus = isNew ? 'preparing' : (isCooking ? 'ready' : 'completed');
    final linkedOrderId = ticket['order_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final restaurantId = AccessController().restaurantId;

    final prevTicketCopy = Map<String, dynamic>.from(ticket);
    final rawIdxForRollback = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
    final prevRawRowCopy = rawIdxForRollback != -1
        ? Map<String, dynamic>.from(_rawKotRows[rawIdxForRollback])
        : null;
    final prevBumped = _lastBumpedTicket;
    final prevBumpedRaw = _lastBumpedRawRow;

    if (mounted) {
      setState(() {
        _memoSourceTickets = null;
        if (isReady) {
          _lastBumpedTicket = prevTicketCopy;
          _lastBumpedRawRow = prevRawRowCopy;
          _rawKotRows.removeWhere((r) => r['id']?.toString() == ticketId);
          _tickets.removeWhere((t) => t['id']?.toString() == ticketId);
        } else {
          final rawIdx = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
          if (rawIdx != -1) {
            _rawKotRows[rawIdx] = {..._rawKotRows[rawIdx], 'status': nextDbStatus};
          }
          final tIdx = _tickets.indexWhere((t) => t['id']?.toString() == ticketId);
          if (tIdx != -1) {
            _tickets[tIdx] = {..._tickets[tIdx], 'status': nextUiStatus};
          }
        }
      });
    }
    if (_soundEnabled) {
      HapticFeedback.lightImpact();
      if (isCooking) SystemSound.play(SystemSoundType.click);
    }

    // Fire-and-forget auto inventory deduction when starting prep.
    // deduct-inventory-on-prep expects body.order_id = kitchen_orders.id (ticketId).
    if (isNew && widget.initialTickets == null && ConnectivityService().isOnline.value) {
      unawaited(
        SupabaseConfig.client.functions
            .invoke('deduct-inventory-on-prep', body: {'order_id': ticketId})
            .catchError((Object e) {
          debugPrint('[KDSScreen] deduct-inventory-on-prep note: $e');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Inventory deduction warning — order prep continues.'),
                backgroundColor: KdsPalette.amber,
                duration: Duration(seconds: 3),
              ),
            );
          }
          return FunctionResponse(status: 500, data: null);
        }),
      );
    }

    try {
      if (widget.initialTickets != null) return;
      var updatedOnline = false;
      final patch = <String, dynamic>{
        'id': ticketId,
        'status': nextDbStatus,
        if (isNew) 'started_at': nowIso,
        if (isCooking) 'completed_at': nowIso,
        if (isReady) 'bumped_at': nowIso,
        'updated_at': nowIso,
      };
      if (restaurantId != null &&
          restaurantId.isNotEmpty &&
          ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('kitchen_orders')
              .update(Map<String, dynamic>.from(patch)..remove('id'))
              .eq('id', ticketId);

          if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
            if (isNew) {
              await SupabaseConfig.client
                  .from('orders')
                  .update({'status': 'preparing', 'updated_at': nowIso})
                  .eq('id', linkedOrderId);
            } else if (isReady) {
              // Complete parent order only when no sibling ticket remains active/ready
              final siblings = await SupabaseConfig.runRead(
                () => SupabaseConfig.client
                    .from('kitchen_orders')
                    .select('id, status, bumped_at')
                    .eq('order_id', linkedOrderId),
              );
              final anyRemaining = siblings.any((s) {
                if (s['id']?.toString() == ticketId) return false;
                final bumped = s['bumped_at']?.toString() ?? '';
                if (bumped.isNotEmpty) return false;
                final st = (s['status'] ?? '').toString().toLowerCase();
                return st == 'new' ||
                    st == 'pending' ||
                    st == 'cooking' ||
                    st == 'preparing' ||
                    st == 'ready';
              });
              if (!anyRemaining) {
                await SupabaseConfig.client
                    .from('orders')
                    .update({'status': 'completed', 'updated_at': nowIso})
                    .eq('id', linkedOrderId);
              }
            } else if (isCooking) {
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
          debugPrint('[KDSScreen] Remote update error, queuing: $e');
          if (SupabaseConfig.isTransientNetworkError(e)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      if (!updatedOnline && restaurantId != null && restaurantId.isNotEmpty) {
        final queuePayload = <String, dynamic>{
          ...patch,
          if (isReady && linkedOrderId != null && linkedOrderId.isNotEmpty)
            '_reconcileParentOrderId': linkedOrderId,
        };
        try {
          await OfflineSyncManager().enqueueWrite(
            type: 'kitchen_order',
            operation: 'update',
            payload: queuePayload,
          );
          await OfflineSyncManager().upsertLocalMirror('kitchen_orders', restaurantId, patch);
        } catch (queueErr) {
          if (mounted) {
            // Targeted rollback: restore only this ticket so intervening realtime edits stay intact
            setState(() {
              _memoSourceTickets = null;
              if (prevRawRowCopy != null) {
                _rawKotRows.removeWhere((r) => r['id']?.toString() == ticketId);
                _rawKotRows.add(prevRawRowCopy);
              }
              _tickets.removeWhere((t) => t['id']?.toString() == ticketId);
              _tickets.add(prevTicketCopy);
              _sortTickets(_tickets);
              if (isReady && _lastBumpedTicket?['id']?.toString() == ticketId) {
                _lastBumpedTicket = prevBumped;
                _lastBumpedRawRow = prevBumpedRaw;
              }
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

  Future<void> _undoLastBump() async {
    final prev = _lastBumpedTicket;
    final prevRawRow = _lastBumpedRawRow;
    if (prev == null || !_canMutate()) return;
    final ticketId = prev['id'].toString();
    if (!_inFlightTicketIds.add(ticketId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please wait — bump is still finishing...')),
      );
      return;
    }

    final linkedOrderId = prev['order_id']?.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final restaurantId = AccessController().restaurantId;

    setState(() {
      _memoSourceTickets = null;
      _tickets.removeWhere((t) => t['id']?.toString() == ticketId);
      _tickets.insert(0, {...prev, 'status': 'ready'});
      _sortTickets(_tickets);
      if (prevRawRow != null) {
        _rawKotRows.removeWhere((r) => r['id']?.toString() == ticketId);
        _rawKotRows.add({...prevRawRow, 'status': 'ready', 'bumped_at': null});
      }
      _lastBumpedTicket = null;
      _lastBumpedRawRow = null;
    });

    try {
      if (widget.initialTickets != null) return;
      final patch = <String, dynamic>{
        'id': ticketId,
        'status': 'ready',
        'bumped_at': null,
        'updated_at': nowIso,
      };
      var restoredOnline = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('kitchen_orders')
              .update({'status': 'ready', 'bumped_at': null, 'updated_at': nowIso})
              .eq('id', ticketId);
          if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
            final siblings = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('kitchen_orders')
                  .select('id, status, bumped_at')
                  .eq('order_id', linkedOrderId),
            );
            final hasCookingSibling = siblings.any((s) {
              if (s['id']?.toString() == ticketId) return false;
              if ((s['bumped_at']?.toString() ?? '').isNotEmpty) return false;
              final st = (s['status'] ?? '').toString().toLowerCase();
              return st == 'new' ||
                  st == 'pending' ||
                  st == 'cooking' ||
                  st == 'preparing';
            });
            if (!hasCookingSibling) {
              await SupabaseConfig.client
                  .from('orders')
                  .update({'status': 'ready', 'updated_at': nowIso})
                  .eq('id', linkedOrderId);
            }
          }
          if (restaurantId != null && restaurantId.isNotEmpty) {
            await OfflineSyncManager().removeLocalMirror('kitchen_orders', restaurantId, ticketId);
          }
          restoredOnline = true;
        } catch (e) {
          debugPrint('[KDSScreen] Undo bump remote error, queuing: $e');
          if (SupabaseConfig.isTransientNetworkError(e)) {
            ConnectivityService().reportNetworkFailure();
          }
        }
      }

      if (!restoredOnline && restaurantId != null && restaurantId.isNotEmpty) {
        // Single atomic kitchen_order write w/ _reconcileParentOrderId so replay
        // computes parent status from live siblings (no stale 'ready' over 'preparing').
        final queuePayload = <String, dynamic>{
          ...patch,
          if (linkedOrderId != null && linkedOrderId.isNotEmpty)
            '_reconcileParentOrderId': linkedOrderId,
        };
        var enqueued = false;
        try {
          await OfflineSyncManager().enqueueWrite(
            type: 'kitchen_order',
            operation: 'update',
            payload: queuePayload,
          );
          enqueued = true;
        } catch (queueErr) {
          if (mounted) {
            setState(() {
              _memoSourceTickets = null;
              _tickets.removeWhere((t) => t['id']?.toString() == ticketId);
              _rawKotRows.removeWhere((r) => r['id']?.toString() == ticketId);
              _lastBumpedTicket = prev;
              _lastBumpedRawRow = prevRawRow;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Undo failed: $queueErr'),
                backgroundColor: KdsPalette.rose,
              ),
            );
          }
        }
        if (enqueued) {
          try {
            await OfflineSyncManager().upsertLocalMirror('kitchen_orders', restaurantId, patch);
          } catch (mirrorErr) {
            debugPrint('[KDSScreen] Undo mirror write note: $mirrorErr');
          }
        }
      }
    } finally {
      _inFlightTicketIds.remove(ticketId);
    }
  }

  Future<void> _toggleItemCompletion(Map<String, dynamic> ticket, int itemIndex) async {
    if (!_canMutate()) return;
    final ticketId = ticket['id'].toString();
    final tIdx = _tickets.indexWhere((t) => t['id'] == ticketId);
    if (tIdx == -1) return;
    final items = (_tickets[tIdx]['items'] as List?) ?? const [];
    final comp = List<bool>.generate(
      items.length,
      (i) => i < ((_tickets[tIdx]['completionStatus'] as List?)?.length ?? 0)
          ? (_tickets[tIdx]['completionStatus'] as List)[i] == true
          : false,
    );
    comp[itemIndex] = !comp[itemIndex];
    setState(() {
      _memoSourceTickets = null;
      _tickets[tIdx] = {..._tickets[tIdx], 'completionStatus': comp};
      final rawIdx = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
      if (rawIdx != -1) {
        _rawKotRows[rawIdx] = {..._rawKotRows[rawIdx], 'item_completion_status': comp};
      }
    });
    if (_soundEnabled) HapticFeedback.selectionClick();
    await _persistItemsPatch(ticketId, comp: comp);
  }

  Future<void> _markAllDone(Map<String, dynamic> ticket) async {
    if (!_canMutate()) return;
    final ticketId = ticket['id'].toString();
    final tIdx = _tickets.indexWhere((t) => t['id'] == ticketId);
    if (tIdx == -1) return;
    final items = (_tickets[tIdx]['items'] as List?) ?? const [];
    final comp = List<bool>.filled(items.length, true);
    setState(() {
      _memoSourceTickets = null;
      _tickets[tIdx] = {..._tickets[tIdx], 'completionStatus': comp};
      final rawIdx = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
      if (rawIdx != -1) {
        _rawKotRows[rawIdx] = {..._rawKotRows[rawIdx], 'item_completion_status': comp};
      }
    });
    await _persistItemsPatch(ticketId, comp: comp);
  }

  Future<void> _moveItem(Map<String, dynamic> ticket, int fromIdx, int toIdx) async {
    if (!_canMutate() || fromIdx == toIdx) return;
    final ticketId = ticket['id'].toString();
    final tIdx = _tickets.indexWhere((t) => t['id'] == ticketId);
    if (tIdx == -1) return;
    final displayItems = List<dynamic>.from((_tickets[tIdx]['items'] as List?) ?? const []);
    if (toIdx < 0 || toIdx >= displayItems.length) return;
    final comp = List<bool>.generate(
      displayItems.length,
      (i) => i < ((_tickets[tIdx]['completionStatus'] as List?)?.length ?? 0)
          ? (_tickets[tIdx]['completionStatus'] as List)[i] == true
          : false,
    );
    final movedDisplay = displayItems.removeAt(fromIdx);
    final movedComp = comp.removeAt(fromIdx);
    displayItems.insert(toIdx, movedDisplay);
    comp.insert(toIdx, movedComp);

    // Reorder the original raw DB items to preserve every server field
    List<dynamic>? rawItemsToPersist;
    final rawIdx = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
    if (rawIdx != -1 && _rawKotRows[rawIdx]['items'] is List) {
      final rawItems = List<dynamic>.from(_rawKotRows[rawIdx]['items'] as List);
      if (fromIdx < rawItems.length && toIdx < rawItems.length) {
        final movedRaw = rawItems.removeAt(fromIdx);
        rawItems.insert(toIdx, movedRaw);
        rawItemsToPersist = rawItems;
        _rawKotRows[rawIdx] = {
          ..._rawKotRows[rawIdx],
          'items': rawItems,
          'item_completion_status': comp,
        };
      }
    }

    setState(() {
      _memoSourceTickets = null;
      _tickets[tIdx] = {
        ..._tickets[tIdx],
        'items': displayItems,
        'completionStatus': comp,
      };
    });
    await _persistItemsPatch(ticketId, comp: comp, rawItems: rawItemsToPersist);
  }

  /// Serializes per-ticket item writes & preserves pending edits across realtime events.
  Future<void> _persistItemsPatch(
    String ticketId, {
    required List<bool> comp,
    List<dynamic>? rawItems,
  }) {
    if (widget.initialTickets != null) return Future.value();
    final fields = <String, dynamic>{
      'item_completion_status': comp,
      'items': ?rawItems,
    };
    _pendingItemPatches[ticketId] = {
      ...?_pendingItemPatches[ticketId],
      ...fields,
    };
    _localItemEditGen[ticketId] = (_localItemEditGen[ticketId] ?? 0) + 1;
    _pendingItemCounts[ticketId] = (_pendingItemCounts[ticketId] ?? 0) + 1;

    final prev = _itemWriteChains[ticketId] ?? Future.value();
    final next = prev.catchError((_) {}).then((_) async {
      final restaurantId = AccessController().restaurantId;
      final patch = <String, dynamic>{
        'id': ticketId,
        ...fields,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      try {
        if (ConnectivityService().isOnline.value) {
          try {
            await SupabaseConfig.client
                .from('kitchen_orders')
                .update(fields)
                .eq('id', ticketId);
            return;
          } catch (e) {
            debugPrint('[KDSScreen] items update error, queuing: $e');
            if (SupabaseConfig.isTransientNetworkError(e)) {
              ConnectivityService().reportNetworkFailure();
            }
          }
        }
        if (restaurantId != null && restaurantId.isNotEmpty) {
          try {
            await OfflineSyncManager().enqueueWrite(
              type: 'kitchen_order',
              operation: 'update',
              payload: patch,
            );
          } catch (queueErr) {
            debugPrint('[KDSScreen] item enqueue failed: $queueErr');
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Item update failed to save: $queueErr'),
                  backgroundColor: KdsPalette.rose,
                ),
              );
              unawaited(_loadTickets(silent: true));
            }
            return;
          }
          try {
            await OfflineSyncManager().upsertLocalMirror('kitchen_orders', restaurantId, patch);
          } catch (mirrorErr) {
            debugPrint('[KDSScreen] item mirror write note: $mirrorErr');
          }
        }
      } finally {
        final left = (_pendingItemCounts[ticketId] ?? 1) - 1;
        if (left <= 0) {
          _pendingItemCounts.remove(ticketId);
          _pendingItemPatches.remove(ticketId);
        } else {
          _pendingItemCounts[ticketId] = left;
        }
      }
    });
    _itemWriteChains[ticketId] = next;
    return next;
  }

  Future<void> _cyclePriority(Map<String, dynamic> ticket) {
    if (!_canMutate()) return Future.value();
    const order = ['normal', 'rush', 'vip'];
    final ticketId = ticket['id'].toString();
    final idxNow = _tickets.indexWhere((t) => t['id'] == ticketId);
    final cur = (idxNow != -1 ? _tickets[idxNow]['priority'] : ticket['priority'] ?? 'normal')
        .toString()
        .toLowerCase();
    final next = order[(order.indexOf(cur) + 1) % order.length];
    final seq = (_pendingPrioritySeq[ticketId] ?? 0) + 1;
    _pendingPrioritySeq[ticketId] = seq;
    _pendingPriorities[ticketId] = next;
    final linkedOrderId = ticket['order_id']?.toString();
    final restaurantId = AccessController().restaurantId;

    setState(() {
      _memoSourceTickets = null;
      final idx = _tickets.indexWhere((t) => t['id'] == ticketId);
      if (idx != -1) _tickets[idx] = {..._tickets[idx], 'priority': next};
      _sortTickets(_tickets);
      final rIdx = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
      if (rIdx != -1) _rawKotRows[rIdx] = {..._rawKotRows[rIdx], 'priority': next};
    });

    if (widget.initialTickets != null) return Future.value();
    final prev = _priorityWriteChains[ticketId] ?? Future.value();
    final chained = prev.catchError((_) {}).then((_) async {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      var savedOnline = false;
      try {
        if (ConnectivityService().isOnline.value) {
          try {
            await SupabaseConfig.client
                .from('kitchen_orders')
                .update({'priority': next, 'updated_at': nowIso})
                .eq('id', ticketId);
            if (linkedOrderId != null && linkedOrderId.isNotEmpty) {
              await SupabaseConfig.client
                  .from('orders')
                  .update({'priority': next, 'updated_at': nowIso})
                  .eq('id', linkedOrderId);
            }
            savedOnline = true;
          } catch (e) {
            debugPrint('[KDSScreen] priority update error, queuing: $e');
            if (SupabaseConfig.isTransientNetworkError(e)) {
              ConnectivityService().reportNetworkFailure();
            }
          }
        }

        if (!savedOnline && restaurantId != null && restaurantId.isNotEmpty) {
          try {
            final patch = {
              'id': ticketId,
              'priority': next,
              'updated_at': nowIso,
            };
            await OfflineSyncManager().enqueueWrite(
              type: 'kitchen_order',
              operation: 'update',
              payload: patch,
            );
            try {
              await OfflineSyncManager().upsertLocalMirror('kitchen_orders', restaurantId, patch);
            } catch (_) {}
          } catch (queueErr) {
            // Only roll back if no newer priority selection superseded this write
            if (_pendingPrioritySeq[ticketId] == seq && mounted) {
              _pendingPriorities.remove(ticketId);
              setState(() {
                _memoSourceTickets = null;
                final idx = _tickets.indexWhere((t) => t['id'] == ticketId);
                if (idx != -1) _tickets[idx] = {..._tickets[idx], 'priority': cur};
                _sortTickets(_tickets);
                final rIdx = _rawKotRows.indexWhere((r) => r['id']?.toString() == ticketId);
                if (rIdx != -1) _rawKotRows[rIdx] = {..._rawKotRows[rIdx], 'priority': cur};
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to update priority: $queueErr'),
                  backgroundColor: KdsPalette.rose,
                ),
              );
            }
          }
        }
      } finally {
        if (_pendingPrioritySeq[ticketId] == seq) {
          _pendingPriorities.remove(ticketId);
        }
      }
    });
    _priorityWriteChains[ticketId] = chained;
    return chained;
  }

  void _openSheet(Widget sheet) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => sheet,
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureTicketDerived();
    final isWide = MediaQuery.sizeOf(context).width >= 960;
    final news = _memoNewTickets;
    final cooking = _memoCookingTickets;
    final ready = _memoReadyTickets;
    final allDay = _memoAllDay;
    final allDayTotal = _memoAllDayTotal;

    final screen = Scaffold(
      backgroundColor: _tvMode ? const Color(0xFF070F1D) : context.bgColor,
      appBar: (_tvMode && !_tvShowControls)
          ? null
          : AppBar(
              backgroundColor: _tvMode ? const Color(0xFF0F172A) : null,
              foregroundColor: _tvMode ? Colors.white : null,
              title: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      gradient: KdsPalette.orangeGradient,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.chefHat, size: 15, color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _tvMode ? 'Kitchen TV Display' : 'Kitchen Display (KDS)',
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: _tvMode ? Colors.white : context.textColor,
                      ),
                    ),
                  ),
                  if (_tvMode) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: KdsPalette.emerald.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_stationFilteredTickets.length} LIVE • ${_clockTimeFmt.format(_now)}',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6EE7B7),
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isChannelHealthy
                            ? KdsPalette.emerald
                            : KdsPalette.amber,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                if (_tvMode)
                  PopupMenuButton<double>(
                    tooltip: 'TV Text Size',
                    icon: const Icon(LucideIcons.type, color: Colors.white),
                    onSelected: (v) => setState(() => _tvFontScale = v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 1.0, child: Text('A (1.0x)')),
                      PopupMenuItem(value: 1.15, child: Text('A+ (1.15x)')),
                      PopupMenuItem(value: 1.35, child: Text('A++ (1.35x)')),
                    ],
                  ),
                IconButton(
                  icon: Icon(_soundEnabled ? LucideIcons.volume2 : LucideIcons.volumeX,
                      color: _soundEnabled ? KdsPalette.emerald : null),
                  tooltip: 'Alerts & Voice Settings',
                  onPressed: () => _openSheet(
                    KdsVoiceSettingsSheet(
                      soundEnabled: _soundEnabled,
                      overdueEnabled: _overdueAlertEnabled,
                      languageCode: _voiceLang,
                      speechRate: _voiceRate,
                      onChanged: ({
                        required bool soundEnabled,
                        required bool overdueEnabled,
                        required String languageCode,
                        required double speechRate,
                      }) =>
                          setState(() {
                        _soundEnabled = soundEnabled;
                        _overdueAlertEnabled = overdueEnabled;
                        _voiceLang = languageCode;
                        _voiceRate = speechRate;
                      }),
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(_compactItems ? LucideIcons.list : LucideIcons.layoutGrid),
                  tooltip: _compactItems ? 'Detailed Items' : 'Compact Cards',
                  onPressed: () => setState(() => _compactItems = !_compactItems),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.helpCircle),
                  tooltip: 'Kitchen Guide',
                  onPressed: () => _openSheet(const KdsHelpSheet()),
                ),
                IconButton(
                  icon: Icon(_tvMode ? LucideIcons.minimize2 : LucideIcons.tv),
                  tooltip: _tvMode ? 'Exit TV Mode' : 'Kitchen TV Mode',
                  onPressed: _toggleTvMode,
                ),
                IconButton(
                  icon: const Icon(LucideIcons.refreshCw),
                  tooltip: 'Refresh Tickets',
                  onPressed: () => _loadTickets(),
                ),
              ],
            ),
      floatingActionButton: _tvMode
          ? FloatingActionButton.small(
              backgroundColor: KdsPalette.orangeDeep,
              foregroundColor: Colors.white,
              onPressed: () => setState(() => _tvShowControls = !_tvShowControls),
              child: Icon(_tvShowControls ? LucideIcons.eyeOff : LucideIcons.eye),
            )
          : null,
      body: SafeArea(
        child: Column(
          children: [
            if (!_soundEnabled)
              InkWell(
                onTap: () {
                  setState(() => _soundEnabled = true);
                  HapticFeedback.mediumImpact();
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: const BoxDecoration(gradient: KdsPalette.orangeGradient),
                  child: Text(
                    '🔇 Tap to enable sound & haptic alerts',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (_loadError != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                color: KdsPalette.rose.withValues(alpha: 0.14),
                child: Row(
                  children: [
                    const Icon(LucideIcons.alertTriangle, size: 15, color: KdsPalette.rose),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _loadError!,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: KdsPalette.rose,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _loadTickets(),
                      child: const Text('Retry', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
            // Compact Date + Station + Load ribbon
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                children: [
                  // Date range selector pill
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: _tvMode ? const Color(0xFF101C31) : context.cardColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _tvMode ? Colors.white24 : context.borderColor,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _dateRange,
                        isDense: true,
                        dropdownColor: _tvMode ? const Color(0xFF101C31) : null,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _tvMode ? Colors.white : context.textColor,
                        ),
                        items: kKdsDateRanges
                            .map((d) => DropdownMenuItem(value: d.$1, child: Text(d.$2)))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _dateRange = v);
                          _loadTickets();
                        },
                      ),
                    ),
                  ),
                  // Kitchen Load badge
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: _pendingItemsCount > 15
                          ? KdsPalette.roseGradient
                          : _pendingItemsCount >= 9
                              ? KdsPalette.orangeGradient
                              : KdsPalette.emeraldGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _pendingItemsCount > 15
                          ? 'Surge +20m ($_pendingItemsCount)'
                          : _pendingItemsCount >= 9
                              ? 'Busy +10m ($_pendingItemsCount)'
                              : 'Load: $_pendingItemsCount',
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  ...kKdsStations.map((st) {
                    final sel = _selectedStation == st;
                    final cnt = _tickets.where((t) => kdsStationMatches(t, st)).length;
                    return Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('$st ($cnt)'),
                        selected: sel,
                        selectedColor: KdsPalette.navy,
                        labelStyle: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: sel
                              ? Colors.white
                              : (_tvMode ? Colors.white70 : context.textColor),
                        ),
                        onSelected: (_) => setState(() => _selectedStation = st),
                      ),
                    );
                  }),
                ],
              ),
            ),
            if (_lateCount > 0)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: KdsPalette.rose.withValues(alpha: _tvMode ? 0.25 : 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: KdsPalette.rose.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.alertTriangle, size: 15, color: KdsPalette.rose),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '$_lateCount Late Order${_lateCount > 1 ? 's' : ''} (≥15 min)',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: KdsPalette.rose,
                        ),
                      ),
                    ),
                    if (_lastBumpedTicket != null)
                      TextButton.icon(
                        onPressed: _undoLastBump,
                        style: TextButton.styleFrom(
                          foregroundColor: KdsPalette.amber,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(LucideIcons.undo2, size: 13),
                        label: const Text('Undo Bump', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                  ],
                ),
              ),
            if (_lastBumpedTicket != null && _lateCount == 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _undoLastBump,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: KdsPalette.amber,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(LucideIcons.undo2, size: 14),
                    label: Text(
                      'Undo Bump (${_lastBumpedTicket!['table']})',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            // Narrow screen 5-tab bar / Wide screen All-Day toggle
            if (!isWide)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Row(
                  children: [
                    _tabChip('new', 'New', news.length, KdsPalette.orangeDeep),
                    const SizedBox(width: 4),
                    _tabChip('cooking', 'Prep', cooking.length, KdsPalette.navyBright),
                    const SizedBox(width: 4),
                    _tabChip('ready', 'Ready', ready.length, KdsPalette.emerald),
                    const SizedBox(width: 4),
                    _tabChip('all', 'All', _stationFilteredTickets.length, KdsPalette.navyDark),
                    const SizedBox(width: 4),
                    _tabChip('allday', 'All-Day', allDayTotal, KdsPalette.amber),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                child: Row(
                  children: [
                    _widePill('NEW', news.length, KdsPalette.orangeGradient),
                    const SizedBox(width: 8),
                    _widePill('PREP', cooking.length, KdsPalette.navyGradient),
                    const SizedBox(width: 8),
                    _widePill('READY', ready.length, KdsPalette.emeraldGradient),
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: () => setState(() => _showAllDayDesktop = !_showAllDayDesktop),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _showAllDayDesktop ? KdsPalette.orangeDeep : KdsPalette.navy,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(LucideIcons.clipboardList, size: 14),
                      label: Text('All-Day ($allDayTotal)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            if (_isLoading)
              const LinearProgressIndicator(minHeight: 2, color: KdsPalette.orangeDeep),
            if (isWide && _showAllDayDesktop)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: KdsAllDayCard(
                  items: allDay,
                  darkSurface: _tvMode,
                  maxBodyHeight: 150,
                ),
              ),
            Expanded(
              child: Theme(
                data: _tvMode ? AppTheme.darkTheme : Theme.of(context),
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(_tvMode ? _tvFontScale : 1.0),
                  ),
                  child: isWide
                      ? _buildWideKanban(news, cooking, ready)
                      : _buildNarrowBody(news, cooking, ready, allDay),
                ),
              ),
            ),
          ],
        ),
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

  Widget _tabChip(String id, String label, int count, Color color) {
    final sel = _statusTab == id;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _statusTab = id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? color : (_tvMode ? const Color(0xFF101C31) : context.cardColor),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: sel ? color : (_tvMode ? Colors.white24 : context.borderColor),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: sel ? Colors.white : (_tvMode ? Colors.white70 : context.textColor),
                ),
              ),
              const SizedBox(height: 1),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0.5),
                decoration: BoxDecoration(
                  color: sel ? Colors.white24 : color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: sel ? Colors.white : color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _widePill(String label, int count, LinearGradient grad) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(gradient: grad, borderRadius: BorderRadius.circular(10)),
      child: Text(
        '$label  $count',
        style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white),
      ),
    );
  }

  Widget _buildWideKanban(
    List<Map<String, dynamic>> news,
    List<Map<String, dynamic>> cooking,
    List<Map<String, dynamic>> ready,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _buildColumn('New Orders', KdsPalette.orangeGradient, news)),
          const SizedBox(width: 10),
          Expanded(child: _buildColumn('Preparing', KdsPalette.navyGradient, cooking)),
          const SizedBox(width: 10),
          Expanded(child: _buildColumn('Ready', KdsPalette.emeraldGradient, ready)),
        ],
      ),
    );
  }

  Widget _buildColumn(
    String title,
    LinearGradient headerGrad,
    List<Map<String, dynamic>> tickets,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: _tvMode ? const Color(0xFF0C1524) : context.surfaceMutedColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _tvMode ? Colors.white12 : context.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(gradient: headerGrad),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${tickets.length}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: tickets.isEmpty
                ? Center(
                    child: Text(
                      'No orders',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: _tvMode ? Colors.white38 : context.mutedTextColor,
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => _loadTickets(),
                    child: ListView.builder(
                      padding: const EdgeInsets.all(10),
                      itemCount: tickets.length,
                      itemBuilder: (ctx, idx) => _buildTicketCard(ctx, tickets[idx]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildNarrowBody(
    List<Map<String, dynamic>> news,
    List<Map<String, dynamic>> cooking,
    List<Map<String, dynamic>> ready,
    List<MapEntry<String, int>> allDay,
  ) {
    if (_statusTab == 'allday') {
      return ListView(
        padding: const EdgeInsets.all(10),
        children: [KdsAllDayCard(items: allDay, darkSurface: _tvMode)],
      );
    }
    final list = _statusTab == 'new'
        ? news
        : _statusTab == 'cooking'
            ? cooking
            : _statusTab == 'ready'
                ? ready
                : _stationFilteredTickets;
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.chefHat, size: 42, color: _tvMode ? Colors.white38 : context.mutedTextColor),
            const SizedBox(height: 10),
            Text(
              'No Active Kitchen Tickets',
              style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _tvMode ? Colors.white : context.textColor,
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadTickets(),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 18),
        itemCount: list.length,
        itemBuilder: (ctx, idx) => _buildTicketCard(ctx, list[idx]),
      ),
    );
  }

  Widget _buildTicketCard(BuildContext context, Map<String, dynamic> ticket) {
    final id = (ticket['id'] ?? '').toString();
    final shortId = id.length > 6 ? id.substring(0, 6).toUpperCase() : id.toUpperCase();
    final st = (ticket['status'] ?? 'pending').toString();
    final isCooking = st == 'cooking';
    final isReady = st == 'ready';
    final prio = (ticket['priority'] ?? 'normal').toString();
    final elapsedSecs = _elapsedSeconds(ticket);
    final elapsedMins = elapsedSecs ~/ 60;
    final aging = kdsAgingTier(elapsedMins, st);
    final items = (ticket['items'] as List?) ?? const [];
    final comp = (ticket['completionStatus'] as List?) ?? const [];
    final doneCount = comp.where((e) => e == true).length;
    final pct = items.isEmpty ? 0.0 : (doneCount / items.length).clamp(0.0, 1.0);
    final isExpanded = !_compactItems || _expandedCompactIds.contains(id);
    final customer = (ticket['customer_name'] ?? '').toString().trim();
    final server = (ticket['server_name'] ?? '').toString().trim();
    final src = (ticket['source'] ?? 'DINE-IN').toString().toUpperCase();

    final borderCol = aging == 'critical'
        ? KdsPalette.rose
        : aging == 'warn'
            ? KdsPalette.amber
            : prio == 'vip'
                ? const Color(0xFFF59E0B)
                : prio == 'rush'
                    ? KdsPalette.orange
                    : (_tvMode ? Colors.white24 : context.borderColor);

    final timerCol = aging == 'critical'
        ? KdsPalette.rose
        : aging == 'warn'
            ? KdsPalette.amber
            : KdsPalette.emerald;

    final ctaGrad = isReady
        ? KdsPalette.orangeGradient
        : isCooking
            ? KdsPalette.emeraldGradient
            : KdsPalette.navyGradient;
    final ctaLabel = isReady ? 'Bump ↗' : (isCooking ? 'Mark Ready ✓' : 'Start Prep →');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: _tvMode ? const Color(0xFF101C31) : context.cardColor,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: borderCol,
          width: (aging != 'ok' || prio != 'normal') ? 2.0 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: timerCol,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              aging == 'critical'
                                  ? 'DELAYED ${formatLiveElapsed(elapsedSecs)}'
                                  : aging == 'warn'
                                      ? 'WARN ${formatLiveElapsed(elapsedSecs)}'
                                      : formatLiveElapsed(elapsedSecs),
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (ticket['modified'] == true)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'MODIFIED',
                                style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.black),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: KdsPalette.navy.withValues(alpha: _tvMode ? 0.8 : 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              src.length > 10 ? src.substring(0, 10) : src,
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: _tvMode ? Colors.white : KdsPalette.navy,
                              ),
                            ),
                          ),
                          Text(
                            '#$shortId',
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: _tvMode ? Colors.white60 : context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        (ticket['table'] ?? 'Counter').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _tvMode ? Colors.white : context.textColor,
                        ),
                      ),
                      if (customer.isNotEmpty || server.isNotEmpty)
                        Text(
                          [
                            if (customer.isNotEmpty) 'Guest: $customer',
                            if (server.isNotEmpty) 'Server: $server',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: _tvMode ? Colors.white60 : context.mutedTextColor,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _cyclePriority(ticket),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: prio == 'vip'
                          ? const Color(0xFFF59E0B)
                          : prio == 'rush'
                              ? KdsPalette.rose
                              : (_tvMode ? Colors.white12 : context.surfaceMutedColor),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: prio == 'normal'
                            ? (_tvMode ? Colors.white24 : context.borderColor)
                            : Colors.transparent,
                      ),
                    ),
                    child: Text(
                      prio == 'vip' ? '★ VIP' : prio == 'rush' ? '⚡ RUSH' : 'Normal',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: prio == 'normal'
                            ? (_tvMode ? Colors.white70 : context.textColor)
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Progress bar + All Done
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      backgroundColor: _tvMode ? Colors.white12 : context.borderColor,
                      color: pct >= 1.0 ? KdsPalette.emerald : KdsPalette.navyBright,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$doneCount/${items.length}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _tvMode ? Colors.white70 : context.mutedTextColor,
                  ),
                ),
                if (items.isNotEmpty && doneCount < items.length) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => _markAllDone(ticket),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        border: Border.all(color: KdsPalette.emerald),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'All Done',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: KdsPalette.emerald,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (_compactItems) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap: () => setState(() {
                  if (_expandedCompactIds.contains(id)) {
                    _expandedCompactIds.remove(id);
                  } else {
                    _expandedCompactIds.add(id);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 14,
                        color: _tvMode ? Colors.white60 : context.mutedTextColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isExpanded ? 'Collapse Items' : 'Show ${items.length} Items',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _tvMode ? Colors.white70 : context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (isExpanded) ...[
              const SizedBox(height: 8),
              ...List.generate(items.length, (idx) {
                final item = items[idx] is Map ? Map<String, dynamic>.from(items[idx] as Map) : <String, dynamic>{'name': items[idx].toString(), 'qty': 1};
                final done = idx < comp.length && comp[idx] == true;
                final noteStr = (item['notes'] ?? '').toString().trim();
                final hasAllergy = item['has_allergy'] == true || (noteStr.isNotEmpty && isAllergyNote(noteStr));
                final course = (item['priority'] ?? 'normal').toString();
                final isAdd = item['is_addition'] == true;
                final parentNo = item['parent_order_number'];

                return InkWell(
                  onTap: () => _toggleItemCompletion(ticket, idx),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                    decoration: BoxDecoration(
                      color: done
                          ? KdsPalette.emerald.withValues(alpha: _tvMode ? 0.22 : 0.1)
                          : hasAllergy
                              ? KdsPalette.rose.withValues(alpha: 0.1)
                              : (_tvMode ? const Color(0xFF15243D) : context.surfaceMutedColor),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: done
                            ? KdsPalette.emerald.withValues(alpha: 0.5)
                            : hasAllergy
                                ? KdsPalette.rose.withValues(alpha: 0.6)
                                : (_tvMode ? Colors.white12 : context.borderColor),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          done ? LucideIcons.checkSquare : LucideIcons.square,
                          size: 18,
                          color: done ? KdsPalette.emerald : (_tvMode ? Colors.white54 : context.mutedTextColor),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: done ? KdsPalette.emerald.withValues(alpha: 0.2) : KdsPalette.navy,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '${item['qty'] ?? item['quantity'] ?? 1}×',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: done ? KdsPalette.emerald : Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 5,
                                runSpacing: 3,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    (item['name'] ?? 'Item').toString(),
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      decoration: done ? TextDecoration.lineThrough : null,
                                      color: _tvMode ? Colors.white : context.textColor,
                                    ),
                                  ),
                                  if (course == 'first' && !done)
                                    _miniTag('FIRST', KdsPalette.rose, Colors.white),
                                  if (course == 'last' && !done)
                                    _miniTag('LAST', KdsPalette.navyBright, Colors.white),
                                  if (isAdd)
                                    _miniTag(
                                      parentNo != null ? '+ADD #$parentNo' : '+ADD',
                                      const Color(0xFFF59E0B),
                                      Colors.black,
                                    ),
                                ],
                              ),
                              if (noteStr.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    hasAllergy ? '⚠ ALLERGY: $noteStr' : 'Note: $noteStr',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: hasAllergy ? KdsPalette.rose : KdsPalette.amber,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (items.length > 1)
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (idx > 0)
                                GestureDetector(
                                  onTap: () => _moveItem(ticket, idx, idx - 1),
                                  child: Icon(LucideIcons.chevronUp, size: 15, color: _tvMode ? Colors.white54 : context.mutedTextColor),
                                ),
                              if (idx < items.length - 1)
                                GestureDetector(
                                  onTap: () => _moveItem(ticket, idx, idx + 1),
                                  child: Icon(LucideIcons.chevronDown, size: 15, color: _tvMode ? Colors.white54 : context.mutedTextColor),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: ctaGrad, borderRadius: BorderRadius.circular(10)),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _advanceTicketStatus(ticket),
                  child: Text(
                    ctaLabel,
                    style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniTag(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(
        text,
        style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }
}
