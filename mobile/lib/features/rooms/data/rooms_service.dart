import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import 'rooms_models.dart';

class RoomsBundle {
  final List<Map<String, dynamic>> rooms;
  final List<Map<String, dynamic>> reservations;
  final List<Map<String, dynamic>> foodOrders;
  final List<Map<String, dynamic>> posOrders;
  final List<Map<String, dynamic>> billings;
  final List<Map<String, dynamic>> menuItems;
  final List<Map<String, dynamic>> cleaningTasks;
  final List<Map<String, dynamic>> activePromotions;
  final Set<String> failedSections;
  final String? warning;

  const RoomsBundle({
    required this.rooms,
    required this.reservations,
    required this.foodOrders,
    required this.posOrders,
    required this.billings,
    required this.menuItems,
    required this.cleaningTasks,
    this.activePromotions = const [],
    this.failedSections = const {},
    this.warning,
  });
}

class RoomsService {
  static const _uuid = Uuid();

  Future<RoomsBundle> loadBundle(String restaurantId) async {
    final warnings = <String>[];
    Future<T> guard<T>(String label, Future<T> future, T fallback) async {
      try {
        return await future;
      } catch (e) {
        debugPrint('[RoomsService] $label failed: $e');
        warnings.add(label);
        return fallback;
      }
    }

    if (ConnectivityService().isOnline.value) {
      try {
        final res = await Future.wait<dynamic>([
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('rooms')
                .select('id, restaurant_id, name, capacity, price, status, created_at, updated_at')
                .eq('restaurant_id', restaurantId)
                .order('name'),
          ).then((r) => List<Map<String, dynamic>>.from(r)),
          guard(
            'reservations',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('reservations')
                  .select(
                    'id, restaurant_id, room_id, customer_name, customer_phone, customer_email, start_time, end_time, status, notes, special_occasion, special_occasion_date',
                  )
                  .eq('restaurant_id', restaurantId)
                  .inFilter('status', ['checked_in', 'confirmed', 'pending'])
                  .order('start_time', ascending: false),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'food orders',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_food_orders')
                  .select(
                    'id, restaurant_id, room_id, order_id, customer_name, items, total, status, created_at, updated_at',
                  )
                  .eq('restaurant_id', restaurantId)
                  .neq('status', 'cancelled')
                  .neq('status', 'completed')
                  .order('created_at', ascending: false),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'room charges',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('orders')
                  .select('id, reservation_id, total, status, payment_status, created_at')
                  .eq('restaurant_id', restaurantId)
                  .eq('payment_status', 'Pending - Room Charge')
                  .neq('status', 'cancelled')
                  .order('created_at', ascending: false),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'billing history',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_billings')
                  .select(
                    'id, room_id, reservation_id, customer_name, room_charges, food_orders_total, additional_charges, discount_amount, service_charge, total_amount, payment_method, payment_status, days_stayed, created_at',
                  )
                  .eq('restaurant_id', restaurantId)
                  .inFilter('payment_status', ['completed', 'paid'])
                  .order('created_at', ascending: false)
                  .limit(100),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          // Uses real column `is_veg` (NOT `is_vegetarian` which returns HTTP 400!)
          guard(
            'menu items',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('menu_items')
                  .select('id, name, price, description, category, is_veg, is_available')
                  .eq('restaurant_id', restaurantId)
                  .eq('is_available', true)
                  .order('name'),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'cleaning tasks',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('room_cleaning_schedules')
                  .select('id, room_id, status, cleaning_type, actual_start_time, updated_at')
                  .eq('restaurant_id', restaurantId)
                  .inFilter('status', ['pending', 'in_progress']),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'promotions',
            SupabaseConfig.runRead(
              () {
                final today = toLocalRoomYmd(DateTime.now());
                return SupabaseConfig.client
                    .from('promotion_campaigns')
                    .select('id, name, promotion_code, discount_percentage, discount_amount, start_date, end_date, is_active')
                    .eq('restaurant_id', restaurantId)
                    .eq('is_active', true)
                    .not('promotion_code', 'is', null)
                    .lte('start_date', today)
                    .gte('end_date', today);
              },
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
        ]);

        final rooms = List<Map<String, dynamic>>.from(res[0] as List);
        final foodOrders = List<Map<String, dynamic>>.from(res[2] as List);

        try {
          await OfflineSyncManager().saveSnapshot('rooms', restaurantId, rooms);
          if (!warnings.contains('food orders')) {
            await OfflineSyncManager().saveSnapshot('room_food_orders', restaurantId, foodOrders);
          }
        } catch (cacheErr) {
          debugPrint('[RoomsService] snapshot cache write skipped: $cacheErr');
        }

        return RoomsBundle(
          rooms: rooms,
          reservations: List<Map<String, dynamic>>.from(res[1] as List),
          foodOrders: foodOrders,
          posOrders: List<Map<String, dynamic>>.from(res[3] as List),
          billings: List<Map<String, dynamic>>.from(res[4] as List),
          menuItems: List<Map<String, dynamic>>.from(res[5] as List),
          cleaningTasks: List<Map<String, dynamic>>.from(res[6] as List),
          activePromotions: List<Map<String, dynamic>>.from(res[7] as List),
          failedSections: warnings.toSet(),
          warning: warnings.isNotEmpty ? 'Partial load: ${warnings.join(", ")}' : null,
        );
      } catch (e) {
        debugPrint('[RoomsService] online load failed: $e');
      }
    }

    final cachedRooms = await OfflineSyncManager().loadSnapshot('rooms', restaurantId);
    final cachedFood = await OfflineSyncManager().loadSnapshot('room_food_orders', restaurantId);
    return RoomsBundle(
      rooms: cachedRooms,
      reservations: const [],
      foodOrders: cachedFood,
      posOrders: const [],
      billings: const [],
      menuItems: const [],
      cleaningTasks: const [],
      warning: 'Offline mode — showing cached rooms & food orders.',
    );
  }

  Future<Map<String, dynamic>> saveRoom({
    required String restaurantId,
    String? existingId,
    required String name,
    required int capacity,
    required double price,
    required String status,
  }) async {
    final id = (existingId != null && existingId.isNotEmpty) ? existingId : _uuid.v4();
    final payload = {
      'id': id,
      'restaurant_id': restaurantId,
      'name': name.trim(),
      'capacity': capacity,
      'price': price,
      'status': status,
    };
    if (existingId != null && existingId.isNotEmpty) {
      await SupabaseConfig.client
          .from('rooms')
          .update({
            'name': name.trim(),
            'capacity': capacity,
            'price': price,
            'status': status,
          })
          .eq('id', existingId);
    } else {
      await SupabaseConfig.client.from('rooms').insert(payload);
    }
    return payload;
  }

  Future<void> updateRoomStatus(String roomId, String status) async {
    await SupabaseConfig.client.from('rooms').update({'status': status}).eq('id', roomId);
  }

  Future<void> checkInOrReserve({
    required String restaurantId,
    required Map<String, dynamic> room,
    required String customerName,
    String? customerPhone,
    String? customerEmail,
    required DateTime startDate,
    required DateTime endDate,
    String? notes,
    required bool checkInNow,
  }) async {
    final startTime = DateTime(startDate.year, startDate.month, startDate.day, 12, 0);
    var endTime = DateTime(endDate.year, endDate.month, endDate.day, 11, 0);
    if (!endTime.isAfter(startTime)) {
      endTime = startTime.add(const Duration(days: 1)).subtract(const Duration(hours: 1));
    }

    final inserted = await SupabaseConfig.client
        .from('reservations')
        .insert({
          'restaurant_id': restaurantId,
          'room_id': room['id'],
          'customer_name': customerName.trim(),
          'customer_phone': (customerPhone ?? '').trim().isEmpty ? null : customerPhone!.trim(),
          'customer_email': (customerEmail ?? '').trim().isEmpty ? null : customerEmail!.trim(),
          'start_time': startTime.toIso8601String(),
          'end_time': endTime.toIso8601String(),
          'notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
          'status': checkInNow ? 'checked_in' : 'confirmed',
        })
        .select('id')
        .single();

    // Only flip room status to occupied when guest is checking in now;
    // rollback reservation if room update fails so state never diverges.
    if (checkInNow) {
      try {
        await SupabaseConfig.client
            .from('rooms')
            .update({'status': 'occupied'})
            .eq('id', room['id'].toString());
      } catch (_) {
        await SupabaseConfig.client
            .from('reservations')
            .delete()
            .eq('id', inserted['id'].toString());
        rethrow;
      }
    }
  }

  Future<void> checkInExistingReservation(Map<String, dynamic> reservation) async {
    final roomId = reservation['room_id'].toString();
    final room = await SupabaseConfig.client
        .from('rooms')
        .select('status')
        .eq('id', roomId)
        .single();
    final st = (room['status'] ?? 'available').toString().toLowerCase();
    if (st == 'occupied' || st == 'maintenance') {
      throw Exception('Room is currently $st and cannot be checked in.');
    }
    await SupabaseConfig.client
        .from('rooms')
        .update({'status': 'occupied'})
        .eq('id', roomId);
    try {
      await SupabaseConfig.client
          .from('reservations')
          .update({'status': 'checked_in'})
          .eq('id', reservation['id'].toString());
    } catch (_) {
      await SupabaseConfig.client
          .from('rooms')
          .update({'status': st})
          .eq('id', roomId);
      rethrow;
    }
  }

  /// Sends Room Service order to Kitchen KDS (`kitchen_orders`), POS (`orders`),
  /// AND Room Folio (`room_food_orders` with NOT NULL `customer_name` + `items`).
  /// Uses compensating rollback if any downstream insert fails.
  Future<void> placeRoomFoodOrder({
    required String restaurantId,
    required Map<String, dynamic> room,
    required Map<String, dynamic>? reservation,
    required List<Map<String, dynamic>> cartItems,
  }) async {
    final roomId = room['id'].toString();
    final roomName = (room['name'] ?? 'Room').toString();
    final rawGuest = (reservation?['customer_name'] ?? '').toString().trim();
    final guestName = rawGuest.isEmpty ? 'Room Guest' : rawGuest;
    final reservationId = reservation?['id']?.toString();

    final total = cartItems.fold<double>(
      0,
      (sum, item) => sum + asRoomDouble(item['price']) * asRoomInt(item['quantity']),
    );

    final orderStrings = cartItems.map((item) {
      final p = asRoomDouble(item['price']);
      final priceLabel = p % 1 == 0 ? p.toStringAsFixed(0) : p.toStringAsFixed(2);
      return '${asRoomInt(item['quantity'])}x ${item['name']} (₹$priceLabel)';
    }).toList();

    String? koId;
    String? orderId;
    try {
      final kitchenRes = await SupabaseConfig.client
          .from('kitchen_orders')
          .insert({
            'restaurant_id': restaurantId,
            'source': 'Room Service - $roomName',
            'items': cartItems
                .map((i) => {
                      'name': i['name'],
                      'quantity': asRoomInt(i['quantity']),
                      'price': asRoomDouble(i['price']),
                    })
                .toList(),
            'status': 'new',
            'customer_name': guestName,
          })
          .select('id')
          .single();
      koId = kitchenRes['id'].toString();

      final orderRes = await SupabaseConfig.client
          .from('orders')
          .insert({
            'restaurant_id': restaurantId,
            'customer_name': guestName,
            'items': orderStrings,
            'total': total,
            'status': 'pending',
            'source': 'room_service',
            'order_type': 'room-service',
            if (reservationId != null && reservationId.isNotEmpty)
              'reservation_id': reservationId,
            'payment_status': 'Pending - Room Charge',
          })
          .select('id')
          .single();
      orderId = orderRes['id'].toString();

      await SupabaseConfig.client
          .from('kitchen_orders')
          .update({'order_id': orderId})
          .eq('id', koId);

      await SupabaseConfig.client.from('room_food_orders').insert({
        'restaurant_id': restaurantId,
        'room_id': roomId,
        'order_id': orderId,
        'customer_name': guestName,
        'items': cartItems,
        'total': total,
        'status': 'pending',
      });
    } catch (_) {
      // Delete child kitchen_order before parent order; never let first error skip second cleanup
      if (koId != null) {
        try {
          await SupabaseConfig.client.from('kitchen_orders').delete().eq('id', koId);
        } catch (e) {
          debugPrint('[RoomsService] rollback kitchen_order failed: $e');
        }
      }
      if (orderId != null) {
        try {
          await SupabaseConfig.client.from('orders').delete().eq('id', orderId);
        } catch (e) {
          debugPrint('[RoomsService] rollback order failed: $e');
        }
      }
      rethrow;
    }
  }

  Future<void> advanceFoodOrder(Map<String, dynamic> order, String nextStatus) async {
    final prevStatus = (order['status'] ?? 'pending').toString();
    final orderId = order['order_id']?.toString();
    // Advance kitchen order first so folio status never outruns KDS on failure
    if (orderId != null && orderId.isNotEmpty) {
      final koStatus = nextStatus == 'delivered' ? 'completed' : nextStatus;
      await SupabaseConfig.client
          .from('kitchen_orders')
          .update({'status': koStatus})
          .eq('order_id', orderId);
    }
    try {
      await SupabaseConfig.client
          .from('room_food_orders')
          .update({'status': nextStatus})
          .eq('id', order['id'].toString());
    } catch (_) {
      if (orderId != null && orderId.isNotEmpty) {
        await SupabaseConfig.client
            .from('kitchen_orders')
            .update({'status': prevStatus == 'pending' ? 'new' : prevStatus})
            .eq('order_id', orderId);
      }
      rethrow;
    }
  }

  Future<({bool valid, Map<String, dynamic>? promotion, String? error})> validatePromoCode({
    required String restaurantId,
    required String code,
    required double orderSubtotal,
  }) async {
    try {
      final resp = await SupabaseConfig.client.functions.invoke(
        'validate-promo-code',
        body: {
          'code': code.trim(),
          'orderSubtotal': orderSubtotal,
          'restaurantId': restaurantId,
        },
      );
      final data = resp.data;
      if (resp.status >= 400 || data is! Map) {
        return (valid: false, promotion: null, error: 'Could not validate promo code.');
      }
      if (data['valid'] == true && data['promotion'] is Map) {
        return (
          valid: true,
          promotion: Map<String, dynamic>.from(data['promotion'] as Map),
          error: null,
        );
      }
      return (
        valid: false,
        promotion: null,
        error: data['error']?.toString() ?? 'Invalid or expired promotion code.',
      );
    } catch (e) {
      return (valid: false, promotion: null, error: 'Promo check failed: $e');
    }
  }

  Future<String> checkoutRoom({
    required String restaurantId,
    required Map<String, dynamic> room,
    required Map<String, dynamic> reservation,
    required int daysStayed,
    required double roomCharges,
    required double foodOrdersTotal,
    required List<String> foodOrderIds,
    required List<String> billedPosOrderIds,
    required List<Map<String, dynamic>> additionalCharges,
    required double discountAmount,
    required double serviceCharge,
    required double grandTotal,
    required String paymentMethod,
    String? appliedPromotionId,
    double promoDiscountAmount = 0,
    String? resumeBillingId,
    void Function(String savedBillingId)? onBillingSaved,
  }) async {
    final roomId = room['id'].toString();
    final resId = reservation['id'].toString();
    final guestName = (reservation['customer_name'] ?? 'Guest').toString();

    String billingId;
    if (resumeBillingId != null && resumeBillingId.isNotEmpty) {
      billingId = resumeBillingId;
    } else {
      final billingRow = await SupabaseConfig.client
          .from('room_billings')
          .insert({
            'restaurant_id': restaurantId,
            'room_id': roomId,
            'reservation_id': resId,
            'customer_name': guestName,
            'room_charges': roomCharges,
            'service_charge': serviceCharge,
            'additional_charges': additionalCharges
                .map((c) => {
                      'name': c['name'].toString(),
                      'amount': asRoomDouble(c['amount']),
                    })
                .toList(),
            'discount_amount': discountAmount,
            'total_amount': grandTotal,
            'payment_method': paymentMethod,
            'payment_status': 'completed',
            'days_stayed': daysStayed,
            'food_orders_total': foodOrdersTotal,
            'food_orders_ids': foodOrderIds,
            'whatsapp_sent': false,
          })
          .select('id')
          .single();
      billingId = billingRow['id'].toString();
      onBillingSaved?.call(billingId);
    }

    if (appliedPromotionId != null && appliedPromotionId.isNotEmpty && resumeBillingId == null) {
      try {
        await SupabaseConfig.client.functions.invoke(
          'log-promotion-usage',
          body: {
            'orderId': billingId,
            'promotionId': appliedPromotionId,
            'restaurantId': restaurantId,
            'customerName': guestName,
            'customerPhone': reservation['customer_phone'],
            'orderTotal': grandTotal,
            'discountAmount': promoDiscountAmount,
          },
        );
      } catch (e) {
        debugPrint('[RoomsService] log-promotion-usage note: $e');
      }
    }

    await SupabaseConfig.client
        .from('reservations')
        .update({'status': 'checked_out'})
        .eq('id', resId);

    // Mark ONLY the exact orders included in this saved bill (never touch concurrent new orders).
    if (billedPosOrderIds.isNotEmpty) {
      await SupabaseConfig.client
          .from('orders')
          .update({'payment_status': 'paid', 'status': 'completed'})
          .inFilter('id', billedPosOrderIds)
          .eq('payment_status', 'Pending - Room Charge');
    }

    if (foodOrderIds.isNotEmpty) {
      await SupabaseConfig.client
          .from('room_food_orders')
          .update({'status': 'completed'})
          .inFilter('id', foodOrderIds);
    }

    // Move room to cleaning & create post-checkout housekeeping task
    await SupabaseConfig.client
        .from('rooms')
        .update({'status': 'cleaning'})
        .eq('id', roomId);

    try {
      final now = DateTime.now();
      await SupabaseConfig.client.from('room_cleaning_schedules').insert({
        'restaurant_id': restaurantId,
        'room_id': roomId,
        'scheduled_date': toLocalRoomYmd(now),
        'scheduled_time':
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:00',
        'cleaning_type': 'post_checkout',
        'status': 'pending',
        'priority': 'urgent',
        'trigger_source': 'checkout',
        'reservation_id': resId,
        'estimated_duration': 45,
        'notes': 'Post-checkout cleaning for $guestName ($daysStayed night(s)).',
        'checklist_completed': const [],
      });
    } catch (e) {
      debugPrint('[RoomsService] cleaning task note: $e');
    }
    return billingId;
  }
}
