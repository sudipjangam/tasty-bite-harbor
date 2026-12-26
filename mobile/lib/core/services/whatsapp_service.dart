import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../access/access_controller.dart';
import '../network/supabase_config.dart';
import '../offline/connectivity_service.dart';

class WhatsAppBillService {
  static String normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.startsWith('0') && digits.length == 11) {
      digits = digits.substring(1);
    }
    if (digits.length == 10) {
      digits = '91$digits';
    }
    return digits;
  }

  static Future<bool> sendOrderBill({
    required String phone,
    required double total,
    String? customerName,
    String? orderId,
  }) async {
    final cleaned = normalizePhone(phone);
    if (cleaned.length < 10) return false;
    if (!ConnectivityService().isOnline.value) return false;

    final access = AccessController();
    final rid = access.restaurantId;
    if (rid == null || rid.isEmpty) return false;

    final formattedAmount = 'Rs.${total.toStringAsFixed(2)}';
    final formattedDate = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final restaurantName = access.restaurantName ?? 'Restaurant';
    final contact = access.restaurantPhone ?? '';
    final shortBillId = (orderId != null && orderId.length >= 8)
        ? orderId.substring(0, 8)
        : (orderId ?? 'bill');

    try {
      final res = await SupabaseConfig.client.functions.invoke(
        'send-whatsapp-unified',
        body: {
          'phoneNumber': cleaned,
          'restaurantId': rid,
          'customerName':
              (customerName != null && customerName.trim().isNotEmpty)
                  ? customerName.trim()
                  : 'Customer',
          'restaurantName': restaurantName,
          'templateName': 'invoice_with_contact',
          'amount': formattedAmount,
          'variables': {
            'customer_name':
                (customerName != null && customerName.trim().isNotEmpty)
                    ? customerName.trim()
                    : 'Customer',
            'restaurant_name': restaurantName,
            'amount': formattedAmount,
            'order_date': formattedDate,
            'contact_number': contact.isNotEmpty ? contact : '-',
          },
          'buttons': [
            {'type': 'url', 'value': shortBillId},
          ],
        },
      );
      final data = res.data;
      return data is Map && data['success'] == true;
    } catch (e) {
      debugPrint('[WhatsAppBillService] sendOrderBill skipped: $e');
      return false;
    }
  }
}
