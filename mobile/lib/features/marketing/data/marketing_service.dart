import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import 'marketing_models.dart';

class MarketingBundle {
  final List<Map<String, dynamic>> campaigns;
  final List<Map<String, dynamic>> waSends;
  final List<Map<String, dynamic>> templates;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> orders;
  final double walletBalance;
  final List<Map<String, dynamic>> walletTxns;
  final String? restaurantPhone;
  final String? warning;

  const MarketingBundle({
    required this.campaigns,
    required this.waSends,
    required this.templates,
    required this.customers,
    required this.orders,
    required this.walletBalance,
    required this.walletTxns,
    this.restaurantPhone,
    this.warning,
  });
}

class MarketingService {
  static const _uuid = Uuid();

  Future<MarketingBundle> loadBundle(String restaurantId) async {
    final warnings = <String>[];
    Future<T> guard<T>(String label, Future<T> future, T fallback) async {
      try {
        return await future;
      } catch (e) {
        debugPrint('[MarketingService] $label failed: $e');
        warnings.add(label);
        return fallback;
      }
    }

    Future<List<Map<String, dynamic>>> fetchAllPages(
      Future<dynamic> Function(int from, int to) pageQuery,
    ) async {
      final out = <Map<String, dynamic>>[];
      const pageSize = 1000;
      for (var page = 0; page < 50; page++) {
        final from = page * pageSize;
        final rows = await SupabaseConfig.runRead(
          () => pageQuery(from, from + pageSize - 1),
        );
        final batch = List<Map<String, dynamic>>.from(rows as List);
        out.addAll(batch);
        if (batch.length < pageSize) break;
      }
      return out;
    }

    if (ConnectivityService().isOnline.value) {
      try {
        final res = await Future.wait<dynamic>([
          SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('promotion_campaigns')
                .select(
                  'id, restaurant_id, name, description, status, discount_percentage, discount_amount, promotion_code, start_date, end_date, is_active, created_at',
                )
                .eq('restaurant_id', restaurantId)
                .order('created_at', ascending: false),
          ).then((r) => List<Map<String, dynamic>>.from(r)),
          guard(
            'WhatsApp logs',
            fetchAllPages(
              (from, to) => SupabaseConfig.client
                  .from('whatsapp_campaign_sends')
                  .select(
                    'id, campaign_id, customer_id, customer_name, customer_phone, template_name, status, failure_reason, sent_at, created_at',
                  )
                  .eq('restaurant_id', restaurantId)
                  .order('created_at', ascending: false)
                  .range(from, to),
            ),
            <Map<String, dynamic>>[],
          ),
          guard(
            'templates',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('whatsapp_templates')
                  .select('id, name, display_name, category, language, status, body, variables, buttons')
                  .eq('restaurant_id', restaurantId)
                  .order('created_at', ascending: false),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'customers',
            fetchAllPages(
              (from, to) => SupabaseConfig.client
                  .from('customers')
                  .select(
                    'id, name, phone, email, loyalty_points, loyalty_tier_id, visit_count, total_spent, last_visit_date, birthday',
                  )
                  .eq('restaurant_id', restaurantId)
                  .order('created_at', ascending: false)
                  .range(from, to),
            ),
            <Map<String, dynamic>>[],
          ),
          guard(
            'orders',
            fetchAllPages(
              (from, to) => SupabaseConfig.client
                  .from('orders')
                  .select('id, total, status, discount_notes, created_at')
                  .eq('restaurant_id', restaurantId)
                  .neq('status', 'cancelled')
                  .order('created_at', ascending: false)
                  .range(from, to),
            ),
            <Map<String, dynamic>>[],
          ),
          guard(
            'wallet',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('restaurant_wallets')
                  .select('balance')
                  .eq('restaurant_id', restaurantId)
                  .maybeSingle(),
            ),
            null,
          ),
          guard(
            'wallet txns',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('wallet_transactions')
                  .select('id, amount, transaction_type, description, created_at')
                  .eq('restaurant_id', restaurantId)
                  .order('created_at', ascending: false)
                  .limit(10),
            ).then((r) => List<Map<String, dynamic>>.from(r)),
            <Map<String, dynamic>>[],
          ),
          guard(
            'restaurant phone',
            SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('restaurants')
                  .select('phone')
                  .eq('id', restaurantId)
                  .maybeSingle(),
            ),
            null,
          ),
        ]);

        final campaigns = await OfflineSyncManager().mergeWithMirrors(
          'promotion_campaigns',
          restaurantId,
          List<Map<String, dynamic>>.from(res[0] as List),
        );
        final walletRow = res[5] as Map<String, dynamic>?;
        final restRow = res[7] as Map<String, dynamic>?;

        final bundle = MarketingBundle(
          campaigns: campaigns,
          waSends: List<Map<String, dynamic>>.from(res[1] as List),
          templates: List<Map<String, dynamic>>.from(res[2] as List),
          customers: List<Map<String, dynamic>>.from(res[3] as List),
          orders: List<Map<String, dynamic>>.from(res[4] as List),
          walletBalance: asMarketingDouble(walletRow?['balance']),
          walletTxns: List<Map<String, dynamic>>.from(res[6] as List),
          restaurantPhone: restRow?['phone']?.toString(),
          warning: warnings.isNotEmpty
              ? 'Partial sync: could not load ${warnings.join(", ")}'
              : null,
        );

        await OfflineSyncManager().saveSnapshot(
          'promotion_campaigns',
          restaurantId,
          List<Map<String, dynamic>>.from(res[0] as List),
        );
        // Only overwrite cached logs when the WhatsApp-log query succeeded.
        if (!warnings.contains('WhatsApp logs')) {
          await OfflineSyncManager().saveSnapshot(
            'marketing_sends',
            restaurantId,
            bundle.waSends,
          );
        }
        return bundle;
      } catch (e) {
        debugPrint('[MarketingService] online load failed: $e');
      }
    }

    final cachedCamps = await OfflineSyncManager().loadSnapshot(
      'promotion_campaigns',
      restaurantId,
    );
    final mergedCamps = await OfflineSyncManager().mergeWithMirrors(
      'promotion_campaigns',
      restaurantId,
      cachedCamps,
    );
    final cachedSends = await OfflineSyncManager().loadSnapshot(
      'marketing_sends',
      restaurantId,
    );

    return MarketingBundle(
      campaigns: mergedCamps,
      waSends: cachedSends,
      templates: const [],
      customers: const [],
      orders: const [],
      walletBalance: 0,
      walletTxns: const [],
      warning: 'Offline mode — showing cached campaigns & send logs.',
    );
  }

  Future<({Map<String, dynamic> row, bool queued})> saveCampaign({
    required String restaurantId,
    required Map<String, dynamic> data,
    String? existingId,
  }) async {
    final id = (existingId != null && existingId.isNotEmpty) ? existingId : _uuid.v4();
    final isEdit = existingId != null && existingId.isNotEmpty;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'id': id,
      'restaurant_id': restaurantId,
      ...data,
      if (!isEdit) 'created_at': nowIso,
    };

    var queued = false;
    final hasPending = await OfflineSyncManager()
        .hasPendingWritesForRecords({'promotion_campaign'}, {id});
    if (!hasPending && ConnectivityService().isOnline.value) {
      try {
        if (isEdit) {
          final updateFields = Map<String, dynamic>.from(payload)..remove('id');
          await SupabaseConfig.client
              .from('promotion_campaigns')
              .update(updateFields)
              .eq('id', id);
        } else {
          await SupabaseConfig.client.from('promotion_campaigns').insert(payload);
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[MarketingService] saveCampaign online failed: $e');
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    if (queued) {
      await OfflineSyncManager().upsertLocalMirror('promotion_campaigns', restaurantId, {
        ...payload,
        '_offlinePending': true,
      });
      await OfflineSyncManager().enqueueWrite(
        type: 'promotion_campaign',
        operation: isEdit ? 'update' : 'upsert',
        payload: payload,
      );
    } else {
      // Clear stale mirror after successful online save (never retain shadow copy).
      await OfflineSyncManager().removeLocalMirror('promotion_campaigns', restaurantId, id);
      await OfflineSyncManager().upsertSnapshotRow('promotion_campaigns', restaurantId, payload);
    }
    return (row: payload, queued: queued);
  }

  Future<void> deleteCampaign({
    required String restaurantId,
    required String id,
  }) async {
    await SupabaseConfig.client.from('promotion_campaigns').delete().eq('id', id);
    await OfflineSyncManager().removeLocalMirror('promotion_campaigns', restaurantId, id);
    await OfflineSyncManager().removeSnapshotRow('promotion_campaigns', restaurantId, id);
  }

  Future<({int success, int failed, List<String> errors})> sendWhatsAppBroadcast({
    required String restaurantId,
    required List<Map<String, dynamic>> recipients,
    required String templateName,
    List<dynamic>? templateVariables,
    List<dynamic>? templateButtons,
    String? campaignId,
    String? offerText,
    String? promoCode,
    String? restaurantName,
    String? restaurantPhone,
    void Function(int done, int total)? onProgress,
  }) async {
    int success = 0;
    int failed = 0;
    final errors = <String>[];
    final valid = recipients.where((c) => hasValidMarketingPhone(c['phone'])).toList();

    final hasUrlButton = (templateButtons != null &&
            templateButtons.any((b) {
              if (b is! Map) return false;
              final t = (b['type'] ?? '').toString().toUpperCase();
              final s = (b['subtype'] ?? '').toString().toLowerCase();
              return t == 'URL' || s == 'url';
            })) ||
        (templateButtons == null && templateName == 'invoice_with_contact');

    // Build variable map sized strictly to the template's schema
    final rawDefs = <Map<String, dynamic>>[];
    if (templateVariables != null && templateVariables.isNotEmpty) {
      for (final item in templateVariables) {
        if (item is Map) {
          rawDefs.add(Map<String, dynamic>.from(item));
        }
      }
      rawDefs.sort(
        (a, b) => asMarketingInt(a['position']).compareTo(asMarketingInt(b['position'])),
      );
    } else if (templateName == 'invoice_with_contact') {
      rawDefs.addAll([
        {'position': 1, 'name': 'customer_name', 'sample': 'Guest'},
        {'position': 2, 'name': 'restaurant_name', 'sample': 'Restaurant'},
        {'position': 3, 'name': 'amount', 'sample': 'Special Offer'},
        {'position': 4, 'name': 'order_date', 'sample': DateTime.now().toIso8601String().substring(0, 10)},
        {'position': 5, 'name': 'contact_number', 'sample': '-'},
      ]);
    }

    String resolveVarValue(String varName, String guestName, String sample) {
      final today = DateTime.now().toIso8601String().substring(0, 10);
      switch (varName) {
        case 'customer_name':
          return guestName;
        case 'restaurant_name':
          return restaurantName ?? 'Restaurant';
        case 'amount':
          return (offerText ?? '').isNotEmpty ? offerText! : (sample.isNotEmpty ? sample : 'Special Offer');
        case 'discount_code':
        case 'promo_code':
          return (promoCode ?? '').isNotEmpty ? promoCode!.toUpperCase() : (sample.isNotEmpty ? sample : '-');
        case 'order_date':
          return today;
        case 'contact_number':
          return (restaurantPhone ?? '').isNotEmpty ? restaurantPhone! : (sample.isNotEmpty ? sample : '-');
        default:
          return sample.isNotEmpty ? sample : '-';
      }
    }

    // Keep sends sequential until server reserves wallet funds atomically before dispatch.
    var doneCount = 0;
    for (final c in valid) {
      final name = (c['name'] ?? 'Guest').toString();
      final phone = (c['phone'] ?? '').toString();
      try {
        final vars = <String, String>{};
        if (rawDefs.isNotEmpty) {
          for (var idx = 0; idx < rawDefs.length; idx++) {
            final def = rawDefs[idx];
            final pos = asMarketingInt(def['position']) > 0
                ? asMarketingInt(def['position'])
                : idx + 1;
            final varName = (def['name'] ?? '').toString();
            final sample = (def['sample'] ?? '').toString();
            vars['$pos'] = resolveVarValue(varName, name, sample);
          }
        }
        final digitsPhone = phone.replaceAll(RegExp(r'\D'), '');
        final resp = await SupabaseConfig.client.functions.invoke(
          'send-whatsapp-unified',
          body: {
            'phoneNumber': phone,
            'restaurantId': restaurantId,
            'templateName': templateName,
            'variables': vars,
            if (hasUrlButton)
              'buttons': [
                {'type': 'url', 'value': digitsPhone},
              ],
            'customerId': c['id'],
            'customerName': name,
            if (campaignId != null && campaignId.isNotEmpty)
              'campaignId': campaignId,
          },
        );
        final data = resp.data;
        // Edge function returns HTTP 200 with { success: false, error } on wallet/provider rejections.
        if (resp.status >= 400 || data is! Map || data['success'] != true) {
          final msg = (data is Map ? data['error']?.toString() : null) ??
              'Provider rejected message';
          throw Exception(msg);
        }
        success++;
      } catch (e) {
        failed++;
        errors.add('$name: $e');
      } finally {
        doneCount++;
        onProgress?.call(doneCount, valid.length);
      }
    }
    return (success: success, failed: failed, errors: errors);
  }
}
