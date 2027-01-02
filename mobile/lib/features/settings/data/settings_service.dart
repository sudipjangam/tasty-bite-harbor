import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/supabase_config.dart';

/// Loaded aggregate data backing all 10 Flutter Settings tabs.
class SettingsBundle {
  final Map<String, dynamic>? profile;
  final Map<String, dynamic>? restaurant;
  final Map<String, dynamic>? subscription;
  final Map<String, dynamic>? restaurantSettings;
  final Map<String, dynamic>? paymentSettings;
  final Map<String, dynamic>? scheduledReport;
  final bool managerPinConfigured;
  final int activeQrCount;
  final int totalQrScans;
  final List<Map<String, dynamic>> auditLogs;

  const SettingsBundle({
    this.profile,
    this.restaurant,
    this.subscription,
    this.restaurantSettings,
    this.paymentSettings,
    this.scheduledReport,
    this.managerPinConfigured = false,
    this.activeQrCount = 0,
    this.totalQrScans = 0,
    this.auditLogs = const [],
  });
}

/// Pure Supabase data layer for all 10 Settings tabs.
class SettingsService {
  static const _uuid = Uuid();

  Future<SettingsBundle> fetchAll({
    required String? userId,
    required String? restaurantId,
  }) async {
    Map<String, dynamic>? profile;
    Map<String, dynamic>? restaurant;
    Map<String, dynamic>? subscription;
    Map<String, dynamic>? restaurantSettings;
    Map<String, dynamic>? paymentSettings;
    Map<String, dynamic>? scheduledReport;
    bool pinConfigured = false;
    int activeQr = 0;
    int totalScans = 0;
    List<Map<String, dynamic>> auditLogs = [];

    if (userId != null && userId.isNotEmpty) {
      try {
        final r = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('profiles')
              .select('id, restaurant_id, first_name, last_name, email, phone, role, created_at')
              .eq('id', userId)
              .maybeSingle(),
        );
        if (r != null) profile = Map<String, dynamic>.from(r);
      } catch (e) {
        debugPrint('[SettingsService] profile note: $e');
      }
    }

    final rid = (restaurantId ?? '').isNotEmpty
        ? restaurantId!
        : (profile?['restaurant_id']?.toString() ?? '');
    if (rid.isEmpty) {
      return SettingsBundle(profile: profile);
    }

    final results = await Future.wait<void>([
      () async {
        try {
          final r = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurants')
                .select('*')
                .eq('id', rid)
                .maybeSingle(),
          );
          if (r != null) restaurant = Map<String, dynamic>.from(r);
        } catch (e) {
          debugPrint('[SettingsService] restaurant note: $e');
        }
      }(),
      () async {
        try {
          final r = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurant_subscriptions')
                .select(
                  'id, current_period_start, current_period_end, subscription_plans(id, name, price, features)',
                )
                .eq('restaurant_id', rid)
                .order('created_at', ascending: false)
                .limit(1)
                .maybeSingle(),
          );
          if (r != null) subscription = Map<String, dynamic>.from(r);
        } catch (e) {
          debugPrint('[SettingsService] subscription note: $e');
        }
      }(),
      () async {
        try {
          final r = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurant_settings')
                .select('*')
                .eq('restaurant_id', rid)
                .maybeSingle(),
          );
          if (r != null) restaurantSettings = Map<String, dynamic>.from(r);
        } catch (e) {
          debugPrint('[SettingsService] restaurant_settings note: $e');
        }
      }(),
      () async {
        try {
          final r = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('payment_settings')
                .select('*')
                .eq('restaurant_id', rid)
                .maybeSingle(),
          );
          if (r != null) paymentSettings = Map<String, dynamic>.from(r);
        } catch (e) {
          debugPrint('[SettingsService] payment_settings note: $e');
        }
      }(),
      () async {
        try {
          final r = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('scheduled_report_settings')
                .select(
                  'id, is_enabled, report_time, send_email, send_whatsapp, email_addresses, whatsapp_numbers',
                )
                .eq('restaurant_id', rid)
                .maybeSingle(),
          );
          if (r != null) scheduledReport = Map<String, dynamic>.from(r);
        } catch (e) {
          debugPrint('[SettingsService] scheduled_report note: $e');
        }
      }(),
      () async {
        try {
          final res = await SupabaseConfig.runRead(
            () => SupabaseConfig.client.rpc(
              'check_manager_pin_exists',
              params: {'p_restaurant_id': rid},
            ),
          );
          pinConfigured = res == true;
        } catch (e) {
          debugPrint('[SettingsService] check_manager_pin_exists note: $e');
        }
      }(),
      () async {
        try {
          final res = await SupabaseConfig.runRead(
            () => SupabaseConfig.client.rpc(
              'get_qr_code_totals',
              params: {'p_restaurant_id': rid},
            ),
          );
          if (res is Map) {
            activeQr = (res['active_qr_count'] as num?)?.toInt() ?? 0;
            totalScans = (res['total_qr_scans'] as num?)?.toInt() ?? 0;
            return;
          }
        } catch (rpcErr) {
          final msg = rpcErr.toString().toLowerCase();
          final missingRpc = msg.contains('pgrst202') ||
              msg.contains('42883') ||
              msg.contains('could not find the function') ||
              msg.contains('does not exist');
          if (!missingRpc) {
            debugPrint('[SettingsService] qr_codes rpc note: $rpcErr');
            return;
          }
        }
        try {
          final rows = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('qr_codes')
                .select('id, is_active, qr_scan_count')
                .eq('restaurant_id', rid),
          );
          for (final q in List<Map<String, dynamic>>.from(rows)) {
            if (q['is_active'] == true) activeQr++;
            totalScans += (q['qr_scan_count'] as num?)?.toInt() ?? 0;
          }
        } catch (e) {
          debugPrint('[SettingsService] qr_codes note: $e');
        }
      }(),
      () async {
        try {
          final rows = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('audit_logs')
                .select('*')
                .eq('restaurant_id', rid)
                .order('created_at', ascending: false)
                .limit(60),
          );
          auditLogs = List<Map<String, dynamic>>.from(rows);
        } catch (e) {
          debugPrint('[SettingsService] audit_logs note: $e');
        }
      }(),
    ]);
    results.length; // keep analyzer happy

    return SettingsBundle(
      profile: profile,
      restaurant: restaurant,
      subscription: subscription,
      restaurantSettings: restaurantSettings,
      paymentSettings: paymentSettings,
      scheduledReport: scheduledReport,
      managerPinConfigured: pinConfigured,
      activeQrCount: activeQr,
      totalQrScans: totalScans,
      auditLogs: auditLogs,
    );
  }

  Future<String> uploadLogo({
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (bytes.length > 2 * 1024 * 1024) {
      throw Exception('Logo must be under 2MB');
    }
    final dot = fileName.lastIndexOf('.');
    final ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : 'png';
    final mime = switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'svg' => 'image/svg+xml',
      _ => 'image/png',
    };
    final objectName = 'logo_${_uuid.v4()}.$ext';
    try {
      await SupabaseConfig.client.storage.from('images').uploadBinary(
            objectName,
            bytes,
            fileOptions: FileOptions(
              cacheControl: '3600',
              upsert: true,
              contentType: mime,
            ),
          );
      return SupabaseConfig.client.storage
          .from('images')
          .getPublicUrl(objectName);
    } catch (_) {
      return 'data:$mime;base64,${base64Encode(bytes)}';
    }
  }

  Future<void> updateRestaurant(String rid, Map<String, dynamic> patch) async {
    await SupabaseConfig.client
        .from('restaurants')
        .update(patch)
        .eq('id', rid);
  }

  Future<void> updateRestaurantGstSettings(
    String rid, {
    required String? gstin,
    required String registrationType,
    required double defaultGstRate,
    required bool pricesIncludeTax,
    required String stateCode,
    required bool showBuyerGstinOnPos,
  }) async {
    final cleanedGstin = (gstin ?? '').trim().toUpperCase();
    try {
      await SupabaseConfig.client
          .from('restaurants')
          .update({
            'gstin': cleanedGstin.isEmpty ? null : cleanedGstin,
            'gst_registration_type': registrationType,
            'default_gst_rate': defaultGstRate,
            'prices_include_tax': pricesIncludeTax,
            'state_code': stateCode,
            'show_buyer_gstin_on_pos': showBuyerGstinOnPos,
          })
          .eq('id', rid);
    } on PostgrestException catch (e) {
      if (e.code == '42703' || e.code == 'PGRST204') {
        throw Exception(
          'GST settings columns not found in database yet. Apply migration 20270101000003_gst_registration_settings.sql first.',
        );
      }
      rethrow;
    }
  }

  Future<void> upsertRestaurantSettings(
    String rid,
    Map<String, dynamic> patch,
  ) async {
    await SupabaseConfig.client.from('restaurant_settings').upsert(
      {
        'restaurant_id': rid,
        ...patch,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'restaurant_id',
    );
  }

  Future<void> upsertPaymentSettings(
    String rid,
    Map<String, dynamic> patch,
  ) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final upiId = patch['upi_id']?.toString().trim();
    // Write payment_settings first so a failure never leaves restaurants.upi_id diverged.
    // (Full multi-table atomicity requires a transactional Postgres RPC.)
    await SupabaseConfig.client.from('payment_settings').upsert(
      {
        'restaurant_id': rid,
        ...patch,
        'updated_at': nowIso,
      },
      onConflict: 'restaurant_id',
    );
    if (upiId != null && upiId.isNotEmpty) {
      await SupabaseConfig.client
          .from('restaurants')
          .update({'upi_id': upiId})
          .eq('id', rid);
    }
  }

  Future<void> upsertScheduledReport(
    String rid,
    Map<String, dynamic> patch,
  ) async {
    await SupabaseConfig.client.from('scheduled_report_settings').upsert(
      {
        'restaurant_id': rid,
        ...patch,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'restaurant_id',
    );
  }

  Future<void> setManagerPin(String rid, String pin) async {
    await SupabaseConfig.client.rpc(
      'set_manager_pin_by_owner',
      params: {'p_restaurant_id': rid, 'p_pin': pin},
    );
  }

  Future<List<Map<String, dynamic>>> fetchAuditLogs(String rid) async {
    final rows = await SupabaseConfig.runRead(
      () => SupabaseConfig.client
          .from('audit_logs')
          .select('*')
          .eq('restaurant_id', rid)
          .order('created_at', ascending: false)
          .limit(60),
    );
    return List<Map<String, dynamic>>.from(rows);
  }
}
