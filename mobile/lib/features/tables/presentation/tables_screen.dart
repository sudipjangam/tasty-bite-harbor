import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/services/table_shift_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../pos/presentation/quickserve_pos_screen.dart';
import '../data/table_management_service.dart';
import '../models/table_model.dart';
import 'widgets/qr_codes_tab_view.dart';
import 'widgets/reservations_tab_view.dart';
import 'widgets/table_action_modal.dart';
import 'widgets/table_booking_dialog.dart';
import 'widgets/table_card_tile.dart';
import 'widgets/table_dialog.dart';
import 'widgets/table_split_bill_dialog.dart';

class TablesScreen extends StatefulWidget {
  const TablesScreen({super.key});

  @override
  State<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends State<TablesScreen> {
  String _viewMode = 'grid'; // grid | reservations | qr
  List<RestaurantTable> _tables = [];
  List<TableReservationModel> _reservations = [];
  List<TableQrCodeModel> _qrCodes = [];
  String? _restaurantSlug;

  bool _isLoadingTables = true;
  bool _isLoadingReservations = false;
  bool _isLoadingQr = false;

  RealtimeChannel? _channel;
  Timer? _realtimeDebounce;
  Timer? _resubscribeTimer;
  bool _isChannelHealthy = false;
  int _resubscribeAttempt = 0;

  @override
  void initState() {
    super.initState();
    ConnectivityService().wakeRevision.addListener(_onWake);
    _loadAll();
    _setupRealtime();
  }

  @override
  void dispose() {
    ConnectivityService().wakeRevision.removeListener(_onWake);
    _realtimeDebounce?.cancel();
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
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (!_isChannelHealthy || _channel == null) {
      _resubscribeTimer?.cancel();
      _resubscribeAttempt = 0;
      _setupRealtime();
    }
    _loadAll(silent: true);
  }

  void _scheduleResubscribe() {
    if (!mounted || !ConnectivityService().isOnline.value) return;
    if (_resubscribeTimer?.isActive ?? false) return;
    const delays = [2, 5, 15];
    final delaySec = delays[_resubscribeAttempt.clamp(0, delays.length - 1)];
    _resubscribeAttempt++;
    _resubscribeTimer = Timer(Duration(seconds: delaySec), () {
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
          .channel('tables:mgmt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'restaurant_tables',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload();
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload();
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'kitchen_orders',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload();
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'table_reservations',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload(includeReservations: true);
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'qr_codes',
            filter: filter,
            callback: (_) {
              if (!mounted || !identical(_channel, ch)) return;
              _scheduleReload(includeQr: true);
            },
          );
      _channel = ch;
      ch.subscribe((status, error) {
        if (!mounted || !identical(_channel, ch)) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          _isChannelHealthy = true;
          _resubscribeAttempt = 0;
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          _isChannelHealthy = false;
          debugPrint('[TablesScreen] Realtime $status: $error');
          _scheduleResubscribe();
        }
      });
    } catch (e) {
      debugPrint('[TablesScreen] Realtime setup error: $e');
      _isChannelHealthy = false;
      _scheduleResubscribe();
    }
  }

  void _scheduleReload({
    bool includeReservations = false,
    bool includeQr = false,
  }) {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      _loadTables(silent: true);
      if (includeReservations || _viewMode == 'reservations') {
        _loadReservations(silent: true);
      }
      if (includeQr || _viewMode == 'qr') {
        _loadQr(silent: true);
      }
    });
  }

  Future<void> _loadAll({bool silent = false}) async {
    await Future.wait([
      _loadTables(silent: silent),
      _loadReservations(silent: silent),
      _loadQr(silent: silent),
    ]);
  }

  Future<void> _loadTables({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) {
      if (mounted) setState(() => _isLoadingTables = false);
      return;
    }
    if (!silent) setState(() => _isLoadingTables = true);
    final res = await TableManagementService.fetchTablesAndActiveOrders(rid);
    if (!mounted) return;
    setState(() {
      _tables = res.tables;
      _isLoadingTables = false;
    });
  }

  Future<void> _loadReservations({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent) setState(() => _isLoadingReservations = true);
    final res = await TableManagementService.fetchReservations(rid);
    if (!mounted) return;
    setState(() {
      _reservations = res.reservations;
      _isLoadingReservations = false;
    });
  }

  Future<void> _loadQr({bool silent = false}) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent) setState(() => _isLoadingQr = true);
    final results = await Future.wait([
      TableManagementService.fetchQrCodes(rid),
      _restaurantSlug == null
          ? TableManagementService.fetchRestaurantSlug(rid)
          : Future<String?>.value(_restaurantSlug),
    ]);
    if (!mounted) return;
    setState(() {
      _qrCodes = results[0] as List<TableQrCodeModel>;
      _restaurantSlug = results[1] as String?;
      _isLoadingQr = false;
    });
  }

  void _showToast(String message, {bool isError = false}) {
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

  Future<void> _openAddOrEditTable([RestaurantTable? editing]) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    final saved = await TableDialog.show(
      context,
      editingTable: editing,
      onSubmit: ({
        required name,
        required capacity,
        required status,
      }) async {
        final synced = await TableManagementService.upsertTable(
          restaurantId: rid,
          id: editing?.id,
          name: name,
          capacity: capacity,
          status: status,
        );
        _showToast(
          synced
              ? (editing != null ? 'Table updated.' : 'Table created.')
              : 'Saved offline — will sync when online.',
        );
      },
    );
    if (saved == true) {
      await _loadTables(silent: true);
    }
  }

  Future<void> _confirmDeleteTable(RestaurantTable table) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Table'),
        content: Text(
          'Delete "${table.name}"? Active orders will stay in Orders Management.',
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
      await TableManagementService.deleteTable(table.id);
      _showToast('Table "${table.name}" deleted.');
      await _loadTables(silent: true);
    } catch (e) {
      _showToast('Could not delete table: $e', isError: true);
    }
  }

  Future<void> _openBookingDialog([RestaurantTable? defaultTable]) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (_tables.isEmpty) {
      _showToast('Add a table first before creating a booking.', isError: true);
      return;
    }
    final saved = await TableBookingDialog.show(
      context,
      tables: _tables,
      defaultTableId: defaultTable?.id,
      onSubmit: ({
        required tableId,
        required customerName,
        customerPhone,
        required partySize,
        required reservationDate,
        required reservationTime,
        specialRequests,
      }) async {
        await TableManagementService.createReservation(
          restaurantId: rid,
          tableId: tableId,
          customerName: customerName,
          customerPhone: customerPhone,
          partySize: partySize,
          reservationDate: reservationDate,
          reservationTime: reservationTime,
          specialRequests: specialRequests,
        );
        _showToast('Reservation created successfully.');
      },
    );
    if (saved == true) {
      await Future.wait([
        _loadReservations(silent: true),
        _loadTables(silent: true),
      ]);
    }
  }

  void _openTableActionModal(RestaurantTable table) {
    final rid = _restaurantId;
    TableActionModal.show(
      context,
      table: table,
      onPunchPosOrder: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const QuickServePosScreen()),
        );
      },
      onOpenSplitBill: () {
        final order = table.activeOrder;
        if (order == null) return;
        TableSplitBillDialog.show(
          context,
          table: table,
          onSettle: (checks) async {
            await TableManagementService.settleSplitBill(
              orderId: order.orderId,
              tableId: table.id,
              checks: checks,
            );
            _showToast('Split bill settled & table is now available.');
            await _loadTables(silent: true);
          },
        );
      },
      onOpenMergeTransfer: () async {
        if (rid == null || rid.isEmpty) return;
        final result = await TableShiftService.showShiftDialog(
          context,
          restaurantId: rid,
          sourceTable: ShiftableTableInfo(
            id: table.id,
            name: table.name,
            capacity: table.capacity,
            status: table.status,
            activeTotal: table.activeOrder?.total ?? table.activeTotal,
            kitchenOrderId: table.activeOrder?.kitchenOrderId,
            orderId: table.activeOrder?.orderId,
          ),
          allTables: _tables
              .map(
                (t) => ShiftableTableInfo(
                  id: t.id,
                  name: t.name,
                  capacity: t.capacity,
                  status: t.status,
                  activeTotal: t.activeOrder?.total ?? t.activeTotal,
                  kitchenOrderId: t.activeOrder?.kitchenOrderId,
                  orderId: t.activeOrder?.orderId,
                ),
              )
              .toList(),
        );
        if (result != null && result.success) {
          _showToast(
            '${result.fromTableName} -> ${result.toTableName} updated.',
          );
          await _loadTables(silent: true);
        }
      },
      onFireCourse: (course) async {
        if (rid == null || rid.isEmpty || table.activeOrder == null) return;
        try {
          await TableManagementService.fireCourse(
            restaurantId: rid,
            orderId: table.activeOrder!.orderId,
            courseName: course,
            tableName: table.name,
          );
          _showToast('Course fired: $course for ${table.name}');
        } catch (e) {
          _showToast('Failed to fire course: $e', isError: true);
        }
      },
      onSetStatus: (status) async {
        try {
          await TableManagementService.setTableStatus(table.id, status);
          _showToast('Marked as ${status.toUpperCase()}');
          await _loadTables(silent: true);
        } catch (e) {
          _showToast('Failed to update status: $e', isError: true);
        }
      },
    );
  }

  Future<void> _generateOneQr(String tableId) async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      await TableManagementService.generateTableQrCode(
        restaurantId: rid,
        entityId: tableId,
      );
      _showToast('QR code generated successfully.');
      await _loadQr(silent: true);
    } catch (e) {
      _showToast('QR generation failed: $e', isError: true);
    }
  }

  Future<void> _generateAllQr() async {
    final rid = _restaurantId;
    if (rid == null || rid.isEmpty || _tables.isEmpty) return;
    var ok = 0;
    var fail = 0;
    for (final t in _tables) {
      try {
        await TableManagementService.generateTableQrCode(
          restaurantId: rid,
          entityId: t.id,
        );
        ok++;
      } catch (_) {
        fail++;
      }
    }
    _showToast(
      fail == 0
          ? '$ok QR codes generated successfully.'
          : '$ok generated, $fail failed.',
      isError: ok == 0 && fail > 0,
    );
    await _loadQr(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final stats = TableManagementService.computeFloorStats(_tables);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? AppColors.bgDark
        : const Color(0xFFF6F5FC); // subtle slate-purple web tint

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _loadAll(silent: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                sliver: SliverList.list(
                  children: [
                    _HeaderCard(
                      stats: stats,
                      onNewBooking: () => _openBookingDialog(),
                    ),
                    const SizedBox(height: 14),
                    _ViewModeTabs(
                      selected: _viewMode,
                      reservationsCount: _reservations.length,
                      onSelect: (mode) => setState(() => _viewMode = mode),
                    ),
                    const SizedBox(height: 16),
                    if (_viewMode == 'grid')
                      _buildGridTab()
                    else if (_viewMode == 'reservations')
                      ReservationsTabView(
                        reservations: _reservations,
                        isLoading: _isLoadingReservations,
                        onUpdateStatus: (id, status) async {
                          try {
                            await TableManagementService
                                .updateReservationStatus(
                              id: id,
                              status: status,
                            );
                            _showToast('Reservation updated.');
                            await Future.wait([
                              _loadReservations(silent: true),
                              _loadTables(silent: true),
                            ]);
                          } catch (e) {
                            _showToast('Update failed: $e', isError: true);
                          }
                        },
                        onDelete: (id) async {
                          try {
                            await TableManagementService.deleteReservation(id);
                            _showToast('Reservation deleted.');
                            await _loadReservations(silent: true);
                          } catch (e) {
                            _showToast('Delete failed: $e', isError: true);
                          }
                        },
                      )
                    else
                      QrCodesTabView(
                        tables: _tables,
                        qrCodes: _qrCodes,
                        restaurantId: _restaurantId ?? '',
                        restaurantSlug: _restaurantSlug,
                        restaurantName: _restaurantName,
                        isLoading: _isLoadingQr,
                        onGenerateOne: _generateOneQr,
                        onGenerateAll: _generateAllQr,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGridTab() {
    if (_isLoadingTables) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section header: All Tables (N) + Add Table
        Row(
          children: [
            Expanded(
              child: Text(
                'All Tables (${_tables.length})',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => _openAddOrEditTable(),
              icon: const Icon(LucideIcons.plus, size: 15),
              label: const Text('Add Table'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF141B41),
                foregroundColor: Colors.white,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (_tables.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              children: [
                Icon(
                  LucideIcons.layoutGrid,
                  size: 36,
                  color: context.mutedTextColor,
                ),
                const SizedBox(height: 10),
                Text(
                  'No tables configured yet',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap "+ Add Table" to create your first dining table.',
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
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 680) {
                final cols = constraints.maxWidth >= 960 ? 3 : 2;
                final rows = <Widget>[];
                for (var i = 0; i < _tables.length; i += cols) {
                  final slice = _tables.sublist(
                    i,
                    (i + cols > _tables.length) ? _tables.length : i + cols,
                  );
                  rows.add(
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var j = 0; j < cols; j++) ...[
                            if (j > 0) const SizedBox(width: 12),
                            Expanded(
                              child: j < slice.length
                                  ? _buildCard(slice[j])
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }
                return Column(children: rows);
              }
              return Column(
                children: [
                  for (var i = 0; i < _tables.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _buildCard(_tables[i]),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _buildCard(RestaurantTable table) {
    return TableCardTile(
      table: table,
      onTap: () => _openTableActionModal(table),
      onEdit: () => _openAddOrEditTable(table),
      onDelete: () => _confirmDeleteTable(table),
      onReserve: table.isAvailable ? () => _openBookingDialog(table) : null,
    );
  }
}

class _HeaderCard extends StatelessWidget {
  final FloorStats stats;
  final VoidCallback onNewBooking;

  const _HeaderCard({
    required this.stats,
    required this.onNewBooking,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? AppColors.borderDark : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1E2A5E), Color(0xFF0F172A)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E2A5E).withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  LucideIcons.layoutGrid,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tables & Bill Splitting',
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Table management, live turn times, KOT course firing & check splitting',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeaderMetricPill(
                  label: 'OCCUPANCY',
                  value: '${stats.occupancyRate}%\n(${stats.occupiedTables}/${stats.totalTables})',
                  bgColor: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFEEF2F9),
                  borderColor: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFD6DEEC),
                  valueColor: isDark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF1E2A5E),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HeaderMetricPill(
                  label: 'LIVE GUESTS',
                  value: '${stats.currentGuests} / ${stats.totalCapacity}\nPax',
                  bgColor: isDark
                      ? const Color(0xFF064E3B).withValues(alpha: 0.4)
                      : const Color(0xFFECFDF5),
                  borderColor: isDark
                      ? const Color(0xFF059669)
                      : const Color(0xFFD1FAE5),
                  valueColor: const Color(0xFF059669),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: onNewBooking,
                icon: const Icon(LucideIcons.calendar, size: 14),
                label: const Text('New Booking'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF141B41),
                  foregroundColor: Colors.white,
                  elevation: 2,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderMetricPill extends StatelessWidget {
  final String label;
  final String value;
  final Color bgColor;
  final Color borderColor;
  final Color valueColor;

  const _HeaderMetricPill({
    required this.label,
    required this.value,
    required this.bgColor,
    required this.borderColor,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: context.mutedTextColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewModeTabs extends StatelessWidget {
  final String selected;
  final int reservationsCount;
  final ValueChanged<String> onSelect;

  const _ViewModeTabs({
    required this.selected,
    required this.reservationsCount,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? AppColors.borderDark : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _TabPill(
              label: 'Card Grid View',
              selected: selected == 'grid',
              onTap: () => onSelect('grid'),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              label: 'Reservations',
              badgeCount: reservationsCount,
              selected: selected == 'reservations',
              onTap: () => onSelect('reservations'),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              icon: LucideIcons.qrCode,
              label: 'QR Codes',
              selected: selected == 'qr',
              onTap: () => onSelect('qr'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final int? badgeCount;
  final bool selected;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    this.icon,
    this.badgeCount,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFF6366F1)],
                  )
                : null,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: const Color(0xFF7C3AED).withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 13.5,
                  color: selected ? Colors.white : context.mutedTextColor,
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : context.mutedTextColor,
                  ),
                ),
              ),
              if (badgeCount != null && badgeCount! > 0) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white
                        : const Color(0xFF7C3AED).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF7C3AED),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
