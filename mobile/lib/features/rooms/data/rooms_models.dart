import 'package:intl/intl.dart';

double asRoomDouble(dynamic v) {
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : 0.0;
  }
  final parsed = double.tryParse(v?.toString() ?? '');
  return (parsed != null && parsed.isFinite) ? parsed : 0.0;
}

int asRoomInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

String fmtRoomInr(num amount, {bool exact = false}) {
  final fmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: exact ? 2 : 0,
  );
  return fmt.format(amount);
}

int calcStayNights(DateTime start, DateTime end) {
  // Use UTC calendar dates so DST spring-forward (47h) never undercounts nights.
  final s = DateTime.utc(start.year, start.month, start.day);
  final e = DateTime.utc(end.year, end.month, end.day);
  final diff = e.difference(s).inDays;
  return diff < 1 ? 1 : diff;
}

String toLocalRoomYmd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

class RoomOccupancySnapshot {
  final int totalRooms;
  final int occupied;
  final int available;
  final int cleaning;
  final int maintenance;
  final double occupancyPct;

  const RoomOccupancySnapshot({
    required this.totalRooms,
    required this.occupied,
    required this.available,
    required this.cleaning,
    required this.maintenance,
    required this.occupancyPct,
  });
}

RoomOccupancySnapshot computeRoomOccupancy(List<Map<String, dynamic>> rooms) {
  var occupied = 0;
  var available = 0;
  var cleaning = 0;
  var maintenance = 0;
  for (final r in rooms) {
    final st = (r['status'] ?? 'available').toString().toLowerCase();
    if (st == 'occupied') {
      occupied++;
    } else if (st == 'cleaning') {
      cleaning++;
    } else if (st == 'maintenance') {
      maintenance++;
    } else {
      available++;
    }
  }
  final total = rooms.length;
  final activePool = total - maintenance;
  final pct = activePool > 0 ? (occupied / activePool) * 100 : 0.0;
  return RoomOccupancySnapshot(
    totalRooms: total,
    occupied: occupied,
    available: available,
    cleaning: cleaning,
    maintenance: maintenance,
    occupancyPct: pct,
  );
}

/// Returns active reservation per room_id:
/// prefers checked_in over confirmed; among confirmed stays, picks nearest upcoming start_time.
Map<String, Map<String, dynamic>> mapActiveReservationsByRoom(
  List<Map<String, dynamic>> reservations,
) {
  final map = <String, Map<String, dynamic>>{};
  for (final row in reservations) {
    final st = (row['status'] ?? '').toString().toLowerCase();
    if (st != 'checked_in' && st != 'confirmed') continue;
    final roomId = (row['room_id'] ?? '').toString();
    if (roomId.isEmpty) continue;
    final existing = map[roomId];
    if (existing == null) {
      map[roomId] = row;
    } else {
      final exSt = (existing['status'] ?? '').toString().toLowerCase();
      if (exSt != 'checked_in' && st == 'checked_in') {
        map[roomId] = row;
      } else if (exSt == 'confirmed' && st == 'confirmed') {
        final curStart = DateTime.tryParse((existing['start_time'] ?? '').toString());
        final newStart = DateTime.tryParse((row['start_time'] ?? '').toString());
        if (newStart != null && (curStart == null || newStart.isBefore(curStart))) {
          map[roomId] = row;
        }
      }
    }
  }
  return map;
}

/// Computes deduplicated pending room food total for checkout (room_food_orders + unlinked POS orders).
double computeDedupedRoomFoodTotal({
  required List<Map<String, dynamic>> roomFoodOrders,
  required List<Map<String, dynamic>> posOrders,
  required String roomId,
  String? reservationId,
}) {
  final linkedOrderIds = <String>{};
  var total = 0.0;
  for (final f in roomFoodOrders) {
    final st = (f['status'] ?? '').toString().toLowerCase();
    if (st == 'cancelled' || st == 'completed') continue;
    if ((f['room_id'] ?? '').toString() != roomId) continue;
    total += asRoomDouble(f['total']);
    final oid = (f['order_id'] ?? '').toString();
    if (oid.isNotEmpty) linkedOrderIds.add(oid);
  }
  if (reservationId != null && reservationId.isNotEmpty) {
    for (final o in posOrders) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      if (st == 'cancelled') continue;
      if ((o['reservation_id'] ?? '').toString() != reservationId) continue;
      if ((o['payment_status'] ?? '').toString() != 'Pending - Room Charge') continue;
      final oid = (o['id'] ?? '').toString();
      if (linkedOrderIds.contains(oid)) continue;
      total += asRoomDouble(o['total']);
    }
  }
  return total;
}

String roomGuestInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'G';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}
