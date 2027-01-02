import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart';
import '../data/rooms_models.dart';
import '../data/rooms_service.dart';
import 'widgets/rooms_sheets.dart';

class RoomsScreen extends StatefulWidget {
  final RoomsBundle? initialBundle;

  const RoomsScreen({
    super.key,
    this.initialBundle,
  });

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  final _service = RoomsService();
  final _searchCtrl = TextEditingController();

  int _tab = 0; // 0: Rooms, 1: Food Orders, 2: Stays, 3: Bills
  String _statusFilter = 'all';
  bool _loading = false;
  RoomsBundle? _bundle;
  String? _loadedRid;
  int _requestSeq = 0;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    AccessController().addListener(_handleAccessChange);
    if (widget.initialBundle != null) {
      _bundle = widget.initialBundle;
      _loadedRid = AccessController().restaurantId;
    } else {
      _loadBundle();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    AccessController().removeListener(_handleAccessChange);
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  void _scheduleRealtimeReload() {
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_loadBundle(silent: true));
    });
  }

  void _handleAccessChange() {
    final rid = AccessController().restaurantId;
    if (rid != _loadedRid && widget.initialBundle == null) {
      _rtDebounce?.cancel();
      final ch = _channel;
      _channel = null;
      if (ch != null) {
        unawaited(SupabaseConfig.client.removeChannel(ch));
      }
      if (!mounted) return;
      setState(() {
        _bundle = null;
        _loadedRid = rid;
      });
      _loadBundle();
      _subscribeRealtime();
    }
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('rooms_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'rooms',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'room_food_orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'reservations',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[RoomsScreen] Realtime note: $e');
    }
  }

  Future<void> _loadBundle({bool silent = false}) async {
    if (!mounted) return;
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final seq = ++_requestSeq;
    final outletChanged = rid != _loadedRid;
    _loadedRid = rid;
    if (!silent || outletChanged) {
      setState(() => _loading = true);
    }
    final b = await _service.loadBundle(rid);
    if (!mounted || seq != _requestSeq || AccessController().restaurantId != rid) {
      return;
    }
    setState(() {
      _bundle = b;
      _loading = false;
    });
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? AppColors.destructive : SwadeshiFinColors.navy,
        content: Text(msg),
      ),
    );
  }

  void _openRoomForm({Map<String, dynamic>? room}) {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RoomFormSheet(
        restaurantId: rid,
        service: _service,
        initialRoom: room,
        onSaved: () {
          _toast(room == null ? 'Room added' : 'Room updated');
          _loadBundle();
        },
      ),
    );
  }

  void _openCheckIn(Map<String, dynamic> room, {bool checkInNow = true}) {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RoomCheckInSheet(
        restaurantId: rid,
        service: _service,
        room: room,
        defaultCheckInNow: checkInNow,
        onSaved: () {
          _toast(checkInNow ? 'Guest checked in' : 'Reservation confirmed');
          _loadBundle();
        },
      ),
    );
  }

  void _openFoodOrder(
    RoomsBundle bundle,
    Map<String, dynamic> room,
    Map<String, dynamic>? reservation,
  ) {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RoomFoodOrderSheet(
        restaurantId: rid,
        service: _service,
        room: room,
        reservation: reservation,
        menuItems: bundle.menuItems,
        onOrderPlaced: () {
          _toast('Sent to Kitchen & added to room folio');
          _loadBundle();
        },
      ),
    );
  }

  void _openCheckout(
    RoomsBundle bundle,
    Map<String, dynamic> room,
    Map<String, dynamic>? reservation,
  ) {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    if (reservation == null) {
      _toast('No active reservation linked to this room.', isError: true);
      return;
    }
    if (bundle.failedSections.contains('food orders') ||
        bundle.failedSections.contains('room charges')) {
      _toast('Cannot checkout while food/room charges failed to load. Tap Refresh first.', isError: true);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RoomCheckoutSheet(
        restaurantId: rid,
        service: _service,
        room: room,
        reservation: reservation,
        roomFoodOrders: bundle.foodOrders,
        posOrders: bundle.posOrders,
        activePromotions: bundle.activePromotions,
        onCheckedOut: () {
          _toast('Checked out • room moved to Cleaning');
          _loadBundle();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle ??
        const RoomsBundle(
          rooms: [],
          reservations: [],
          foodOrders: [],
          posOrders: [],
          billings: [],
          menuItems: [],
          cleaningTasks: [],
        );
    final occ = computeRoomOccupancy(bundle.rooms);
    final activeResMap = mapActiveReservationsByRoom(bundle.reservations);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openRoomForm(),
              backgroundColor: SwadeshiFinColors.orange,
              foregroundColor: Colors.white,
              icon: const Icon(LucideIcons.plus, size: 18),
              label: Text(
                'Add Room',
                style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
            )
          : null,
      body: Column(
        children: [
          const OfflineStatusBanner(),
          // Premium Curved Swadeshi Navy Hero Header with Occupancy Ring
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0A1B38), Color(0xFF0F2547), Color(0xFF1D4ED8)],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (Navigator.canPop(context))
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(LucideIcons.arrowLeft, color: Colors.white, size: 20),
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            padding: EdgeInsets.zero,
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Rooms & Front Desk',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                AccessController().restaurantName ?? 'Hospitality Suite',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // 1-tap switcher to Table Bookings
                        InkWell(
                          onTap: () => Navigator.pushReplacementNamed(context, '/reservations'),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(LucideIcons.utensilsCrossed, size: 13, color: Colors.white),
                                const SizedBox(width: 5),
                                Text(
                                  'Tables',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _loadBundle,
                          icon: const Icon(LucideIcons.refreshCw, size: 17, color: Colors.white),
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Occupancy Ring + 3 crisp stat tiles
                    Row(
                      children: [
                        SizedBox(
                          width: 66,
                          height: 66,
                          child: CustomPaint(
                            painter: _OccupancyRingPainter(
                              pct: occ.occupancyPct,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${occ.occupancyPct.round()}%',
                                    style: GoogleFonts.poppins(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                      height: 1.0,
                                    ),
                                  ),
                                  Text(
                                    'FULL',
                                    style: GoogleFonts.inter(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white70,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Row(
                            children: [
                              _heroStat('In-House', '${occ.occupied}', const Color(0xFF60A5FA)),
                              const SizedBox(width: 8),
                              _heroStat('Ready', '${occ.available}', const Color(0xFF34D399)),
                              const SizedBox(width: 8),
                              _heroStat('Dirty', '${occ.cleaning}', const Color(0xFFFBBF24)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Floating Rounded Pill Tab Bar (4 crisp Lucide vector icons)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _pillTab(0, LucideIcons.bedDouble, 'Rooms'),
                  _pillTab(1, LucideIcons.utensilsCrossed, 'Food'),
                  _pillTab(2, LucideIcons.calendarDays, 'Stays'),
                  _pillTab(3, LucideIcons.receipt, 'Bills'),
                ],
              ),
            ),
          ),

          if (bundle.warning != null)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.alertTriangle, size: 14, color: Color(0xFFB45309)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      bundle.warning!,
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF92400E)),
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: _loading && _bundle == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadBundle,
                    child: _tab == 0
                        ? _buildRoomsTab(context, bundle, activeResMap)
                        : _tab == 1
                            ? _buildFoodTab(context, bundle, activeResMap)
                            : _tab == 2
                                ? _buildStaysTab(context, bundle)
                                : _buildBillsTab(context, bundle),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _heroStat(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: accent,
                height: 1.05,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pillTab(int index, IconData icon, String label) {
    final active = _tab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            gradient: active
                ? const LinearGradient(colors: [Color(0xFF0F2547), Color(0xFF1E3A8A)])
                : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? Colors.white : context.mutedTextColor,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? Colors.white : context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoomsTab(
    BuildContext context,
    RoomsBundle bundle,
    Map<String, Map<String, dynamic>> activeResMap,
  ) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = bundle.rooms.where((r) {
      final st = (r['status'] ?? 'available').toString().toLowerCase();
      if (_statusFilter != 'all' && st != _statusFilter) return false;
      if (q.isNotEmpty && !(r['name'] ?? '').toString().toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 92),
      children: [
        // Search + compact status chips
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search rooms...',
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  filled: true,
                  fillColor: context.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              ('all', 'All'),
              ('available', 'Ready'),
              ('occupied', 'Occupied'),
              ('cleaning', 'Cleaning'),
              ('maintenance', 'Maint.'),
            ].map((pair) {
              final sel = _statusFilter == pair.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(pair.$2),
                  selected: sel,
                  selectedColor: SwadeshiFinColors.orange,
                  labelStyle: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : context.textColor,
                  ),
                  onSelected: (_) => setState(() => _statusFilter = pair.$1),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          _emptyBox(
            context,
            LucideIcons.bedDouble,
            bundle.rooms.isEmpty ? 'No rooms added yet.' : 'No rooms match this filter.',
          )
        else
          ...filtered.map(
            (room) => _buildRoomCard(
              context,
              bundle,
              room,
              activeResMap[room['id'].toString()],
            ),
          ),
      ],
    );
  }

  Widget _buildRoomCard(
    BuildContext context,
    RoomsBundle bundle,
    Map<String, dynamic> room,
    Map<String, dynamic>? reservation,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final roomId = room['id'].toString();
    final status = (room['status'] ?? 'available').toString().toLowerCase();
    final rate = asRoomDouble(room['price']);
    final cap = asRoomInt(room['capacity']);

    final (accent, tintLight, tintDark, label, icon) = switch (status) {
      'occupied' => (
          const Color(0xFF1D4ED8),
          const Color(0xFFEFF6FF),
          const Color(0xFF172554),
          'OCCUPIED',
          LucideIcons.userCheck,
        ),
      'cleaning' => (
          const Color(0xFFD97706),
          const Color(0xFFFFFBEB),
          const Color(0xFF451A03),
          'CLEANING',
          LucideIcons.sparkles,
        ),
      'maintenance' => (
          const Color(0xFFE11D48),
          const Color(0xFFFFF1F2),
          const Color(0xFF4C0519),
          'MAINT.',
          LucideIcons.wrench,
        ),
      _ => (
          const Color(0xFF059669),
          const Color(0xFFECFDF5),
          const Color(0xFF022C22),
          'READY',
          LucideIcons.checkCircle2,
        ),
    };

    final foodTotal = status == 'occupied'
        ? computeDedupedRoomFoodTotal(
            roomFoodOrders: bundle.foodOrders,
            posOrders: bundle.posOrders,
            roomId: roomId,
            reservationId: reservation?['id']?.toString(),
          )
        : 0.0;

    final start = reservation != null
        ? DateTime.tryParse((reservation['start_time'] ?? '').toString())
        : null;
    final end = reservation != null
        ? DateTime.tryParse((reservation['end_time'] ?? '').toString())
        : null;
    final nights = (start != null && end != null) ? calcStayNights(start, end) : 1;
    final roomBill = nights * rate;
    final grandDue = roomBill + foodTotal;
    final foodShare = grandDue > 0 ? (foodTotal / grandDue).clamp(0.0, 1.0) : 0.0;
    final df = DateFormat('d MMM');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Tinted card header banner
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
            decoration: BoxDecoration(
              color: isDark ? tintDark : tintLight,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room['name']?.toString() ?? 'Room',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      Text(
                        '$cap guest${cap == 1 ? "" : "s"} • ${fmtRoomInr(rate)}/night',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _openRoomForm(room: room),
                  icon: Icon(LucideIcons.pencil, size: 15, color: context.mutedTextColor),
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (status == 'occupied' && reservation != null) ...[
                  // Guest monogram row
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: SwadeshiFinColors.navy,
                        child: Text(
                          roomGuestInitials((reservation['customer_name'] ?? 'G').toString()),
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (reservation['customer_name'] ?? 'Guest').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                            Text(
                              '${(reservation['customer_phone'] ?? 'No phone')}'
                              '${start != null && end != null ? " • ${df.format(start)}–${df.format(end)} (${nights}N)" : ""}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 2-tone folio summary strip (Navy Room + Orange Food + Due)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Room',
                              style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: context.mutedTextColor),
                            ),
                            Text(
                              fmtRoomInr(roomBill),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: isDark ? const Color(0xFF93C5FD) : SwadeshiFinColors.navy,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              'Food',
                              style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: context.mutedTextColor),
                            ),
                            Text(
                              fmtRoomInr(foodTotal),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: SwadeshiFinColors.orange),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Total Due',
                              style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: context.mutedTextColor),
                            ),
                            Text(
                              fmtRoomInr(grandDue),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: context.textColor),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      height: 7,
                      child: Row(
                        children: [
                          Expanded(
                            flex: ((1 - foodShare) * 100).round().clamp(1, 100),
                            child: Container(color: const Color(0xFF1D4ED8)),
                          ),
                          if (foodTotal > 0)
                            Expanded(
                              flex: (foodShare * 100).round().clamp(1, 100),
                              child: Container(color: SwadeshiFinColors.orange),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _openFoodOrder(bundle, room, reservation),
                          icon: const Icon(LucideIcons.utensilsCrossed, size: 15),
                          label: const Text('Room Food'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SwadeshiFinColors.orange,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _openCheckout(bundle, room, reservation),
                          icon: const Icon(LucideIcons.logOut, size: 15),
                          label: const Text('Checkout'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SwadeshiFinColors.emerald,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else if (status == 'occupied') ...[
                  if (bundle.failedSections.contains('reservations'))
                    Text(
                      'Could not load guest reservation right now. Tap refresh to retry.',
                      style: GoogleFonts.inter(fontSize: 12, color: SwadeshiFinColors.rose),
                    )
                  else ...[
                    Text(
                      'Marked occupied without an active guest reservation.',
                      style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _openCheckIn(room, checkInNow: true),
                            icon: const Icon(LucideIcons.userPlus, size: 15),
                            label: const Text('Link Guest'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: SwadeshiFinColors.navy,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              try {
                                await _service.updateRoomStatus(roomId, 'available');
                                _toast('Room marked ready');
                                _loadBundle();
                              } catch (e) {
                                _toast('Update failed: $e', isError: true);
                                _loadBundle();
                              }
                            },
                            child: const Text('Mark Ready'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ] else if (status == 'cleaning') ...[
                  Row(
                    children: [
                      const Icon(LucideIcons.clock, size: 15, color: Color(0xFFD97706)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Housekeeping turnaround in progress',
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: context.mutedTextColor),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            await _service.updateRoomStatus(roomId, 'available');
                            _toast('Marked Ready');
                            _loadBundle();
                          } catch (e) {
                            _toast('Update failed: $e', isError: true);
                            _loadBundle();
                          }
                        },
                        icon: const Icon(LucideIcons.check, size: 15),
                        label: const Text('Ready'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SwadeshiFinColors.emerald,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  if (reservation != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D4ED8).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Next: ${reservation['customer_name']}${start != null ? " (${df.format(start)})" : ""}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1D4ED8),
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _openCheckIn(room, checkInNow: false),
                          icon: const Icon(LucideIcons.calendarPlus, size: 15),
                          label: const Text('Reserve'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: SwadeshiFinColors.navy,
                            side: const BorderSide(color: Color(0xFF1E3A8A)),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: status == 'maintenance'
                              ? null
                              : () => _openCheckIn(room, checkInNow: true),
                          icon: const Icon(LucideIcons.logIn, size: 15),
                          label: const Text('Check In'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SwadeshiFinColors.emerald,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFoodTab(
    BuildContext context,
    RoomsBundle bundle,
    Map<String, Map<String, dynamic>> activeResMap,
  ) {
    final occupiedRooms = bundle.rooms
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'occupied')
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      children: [
        if (occupiedRooms.isNotEmpty) ...[
          Text(
            'Quick Order for In-House Rooms',
            style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: context.textColor),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: occupiedRooms.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final r = occupiedRooms[i];
                return ElevatedButton.icon(
                  onPressed: () => _openFoodOrder(bundle, r, activeResMap[r['id'].toString()]),
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: Text(r['name'].toString()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SwadeshiFinColors.orange,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          'Active Room Service Orders (${bundle.foodOrders.length})',
          style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: context.textColor),
        ),
        const SizedBox(height: 8),
        if (bundle.foodOrders.isEmpty)
          _emptyBox(
            context,
            LucideIcons.utensilsCrossed,
            bundle.menuItems.isEmpty
                ? 'No active food orders. Add menu items to start ordering.'
                : 'No active room service orders right now.',
          )
        else
          ...bundle.foodOrders.map((order) {
            final st = (order['status'] ?? 'pending').toString().toLowerCase();
            final rawItems = order['items'] is List ? order['items'] as List : const [];
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.borderColor),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: SwadeshiFinColors.orange.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(LucideIcons.chefHat, size: 18, color: SwadeshiFinColors.orange),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (order['customer_name'] ?? 'Room Guest').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${rawItems.length} item${rawItems.length == 1 ? "" : "s"} • ${fmtRoomInr(asRoomDouble(order['total']))} • ${st.toUpperCase()}',
                          style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
                        ),
                      ],
                    ),
                  ),
                  if (st == 'pending' || st == 'preparing')
                    ElevatedButton(
                      onPressed: () async {
                        try {
                          await _service.advanceFoodOrder(
                            order,
                            st == 'pending' ? 'preparing' : 'delivered',
                          );
                          _loadBundle();
                        } catch (e) {
                          _toast('Order update failed: $e', isError: true);
                          _loadBundle();
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: st == 'pending' ? SwadeshiFinColors.navy : SwadeshiFinColors.emerald,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(st == 'pending' ? 'Prepare' : 'Deliver'),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildStaysTab(BuildContext context, RoomsBundle bundle) {
    final upcoming = bundle.reservations
        .where((r) => ['confirmed', 'pending'].contains((r['status'] ?? '').toString().toLowerCase()))
        .toList();
    final df = DateFormat('d MMM');
    final roomNameById = {for (final r in bundle.rooms) r['id'].toString(): r['name'].toString()};
    final roomStatusById = {
      for (final r in bundle.rooms) r['id'].toString(): (r['status'] ?? 'available').toString().toLowerCase(),
    };

    if (upcoming.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _emptyBox(context, LucideIcons.calendarDays, 'No upcoming room reservations.'),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: upcoming.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final r = upcoming[idx];
        final start = DateTime.tryParse((r['start_time'] ?? '').toString());
        final end = DateTime.tryParse((r['end_time'] ?? '').toString());
        final nights = (start != null && end != null) ? calcStayNights(start, end) : 1;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (r['customer_name'] ?? 'Guest').toString(),
                      style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${roomNameById[r['room_id'].toString()] ?? "Room"} • ${start != null ? df.format(start) : ""}–${end != null ? df.format(end) : ""} (${nights}N)',
                      style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
                    ),
                  ],
                ),
              ),
              ElevatedButton(
                onPressed: (roomStatusById[r['room_id'].toString()] == 'occupied' ||
                        roomStatusById[r['room_id'].toString()] == 'maintenance')
                    ? null
                    : () async {
                        try {
                          await _service.checkInExistingReservation(r);
                          _toast('Guest checked in');
                          _loadBundle();
                        } catch (e) {
                          _toast('$e', isError: true);
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: SwadeshiFinColors.emerald,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(
                  roomStatusById[r['room_id'].toString()] == 'occupied'
                      ? 'Occupied'
                      : 'Check In',
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBillsTab(BuildContext context, RoomsBundle bundle) {
    final df = DateFormat('d MMM yyyy');
    if (bundle.billings.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _emptyBox(context, LucideIcons.receipt, 'No completed room bills yet.'),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: bundle.billings.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final b = bundle.billings[idx];
        final dt = DateTime.tryParse((b['created_at'] ?? '').toString());
        final foodAmt = asRoomDouble(b['food_orders_total']);
        final extrasRaw = b['additional_charges'] is List ? b['additional_charges'] as List : const [];
        final extrasAmt = extrasRaw.fold<double>(
          0,
          (s, e) => s + (e is Map ? asRoomDouble(e['amount']) : 0),
        );
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => BillDetailSheet(billing: b),
          ),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: SwadeshiFinColors.emerald.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(LucideIcons.receipt, size: 18, color: SwadeshiFinColors.emerald),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (b['customer_name'] ?? 'Guest').toString(),
                            style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${asRoomInt(b['days_stayed'])}N • ${(b['payment_method'] ?? 'cash').toString().toUpperCase()}${dt != null ? " • ${df.format(dt)}" : ""}',
                            style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      fmtRoomInr(asRoomDouble(b['total_amount'])),
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: SwadeshiFinColors.emerald,
                      ),
                    ),
                  ],
                ),
                if (foodAmt > 0 || extrasAmt > 0) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _billMiniChip(context, 'Room ${fmtRoomInr(asRoomDouble(b['room_charges']))}', const Color(0xFF1D4ED8)),
                      if (foodAmt > 0)
                        _billMiniChip(context, 'Food ${fmtRoomInr(foodAmt)}', SwadeshiFinColors.orange),
                      if (extrasAmt > 0)
                        _billMiniChip(context, 'Activities ${fmtRoomInr(extrasAmt)}', const Color(0xFF7C3AED)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _billMiniChip(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  Widget _emptyBox(BuildContext context, IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: context.mutedTextColor),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor),
          ),
        ],
      ),
    );
  }
}

class _OccupancyRingPainter extends CustomPainter {
  final double pct;
  _OccupancyRingPainter({required this.pct});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 5;
    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = (pct.clamp(0, 100) / 100) * math.pi * 2;
    if (sweep > 0) {
      final activePaint = Paint()
        ..color = const Color(0xFFF97316)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OccupancyRingPainter oldDelegate) => oldDelegate.pct != pct;
}
