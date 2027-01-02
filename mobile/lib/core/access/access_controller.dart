import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../network/supabase_config.dart';

class AccessController extends ChangeNotifier {
  static final AccessController _instance = AccessController._internal();
  factory AccessController() => _instance;
  AccessController._internal();

  static const _defaultGstRate = 5.0;
  static const _defaultStateCode = '27-Maharashtra';
  static const Map<String, String> _gstStateCodes = {
    '01': '01-Jammu and Kashmir',
    '02': '02-Himachal Pradesh',
    '03': '03-Punjab',
    '04': '04-Chandigarh',
    '05': '05-Uttarakhand',
    '06': '06-Haryana',
    '07': '07-Delhi',
    '08': '08-Rajasthan',
    '09': '09-Uttar Pradesh',
    '10': '10-Bihar',
    '11': '11-Sikkim',
    '12': '12-Arunachal Pradesh',
    '13': '13-Nagaland',
    '14': '14-Manipur',
    '15': '15-Mizoram',
    '16': '16-Tripura',
    '17': '17-Meghalaya',
    '18': '18-Assam',
    '19': '19-West Bengal',
    '20': '20-Jharkhand',
    '21': '21-Odisha',
    '22': '22-Chhattisgarh',
    '23': '23-Madhya Pradesh',
    '24': '24-Gujarat',
    '26': '26-Dadra and Nagar Haveli and Daman and Diu',
    '27': '27-Maharashtra',
    '29': '29-Karnataka',
    '30': '30-Goa',
    '31': '31-Lakshadweep',
    '32': '32-Kerala',
    '33': '33-Tamil Nadu',
    '34': '34-Puducherry',
    '35': '35-Andaman and Nicobar Islands',
    '36': '36-Telangana',
    '37': '37-Andhra Pradesh',
    '38': '38-Ladakh',
  };

  static String? _deriveStateCodeFromGstin(String? gstin) {
    final cleaned = (gstin ?? '').trim();
    if (cleaned.length < 2) return null;
    return _gstStateCodes[cleaned.substring(0, 2)];
  }

  bool _initialized = false;
  bool _isAdmin = false;
  bool _isSuperAdmin = false;
  String? _restaurantId;
  String? _userId;
  String? _restaurantName;
  String? _restaurantAddress;
  String? _restaurantPhone;
  String? _restaurantGstin;
  String _gstRegistrationType = 'none';
  double _defaultGstRateValue = _defaultGstRate;
  bool _pricesIncludeTax = true;
  String _stateCode = _defaultStateCode;
  bool _showBuyerGstinOnPos = false;
  String? _serverName;
  String? _roleName;
  String? _userEmail;
  String? _restaurantUpiVpa = 'swadeshisolutions@upi';

  final Set<String> _permissions = {};
  final Set<String> _subscriptionComponents = {};

  bool get isInitialized => _initialized;
  bool get isAdmin => _isAdmin;
  bool get isSuperAdmin => _isSuperAdmin;
  String? get restaurantId => _restaurantId;
  String? get userId => _userId;
  String? get restaurantName => _restaurantName;
  String? get restaurantAddress => _restaurantAddress;
  String? get restaurantPhone => _restaurantPhone;
  String? get restaurantGstin => _restaurantGstin;
  String get gstRegistrationType => _gstRegistrationType;
  double get defaultGstRate => _defaultGstRateValue;
  bool get pricesIncludeTax => _pricesIncludeTax;
  String get stateCode => _stateCode;
  bool get showBuyerGstinOnPos => _showBuyerGstinOnPos;
  double get effectiveGstPercent =>
      _gstRegistrationType == 'regular' ? _defaultGstRateValue : 0.0;
  String? get serverName => _serverName;
  String? get roleName => _roleName;
  String? get userEmail => _userEmail;
  String? get restaurantUpiVpa => _restaurantUpiVpa;

  /// True for Owner / Admin / Superadmin roles (matches Web full-access logic).
  bool get isOwnerOrAdmin {
    if (_isSuperAdmin || _isAdmin) return true;
    final r = (_roleName ?? '').toLowerCase().trim();
    return r == 'owner' || r == 'admin' || r == 'superadmin';
  }

  /// True for Manager role (when not already owner/admin).
  bool get isManager {
    if (isOwnerOrAdmin) return false;
    final r = (_roleName ?? '').toLowerCase().trim();
    return r == 'manager' || r == 'store_manager' || r == 'floor_manager';
  }

  static bool _isMeaningfulGstin(String? value) {
    final v = (value ?? '').trim().toLowerCase();
    return v.isNotEmpty &&
        v != 'not set' &&
        v != 'n/a' &&
        v != 'na' &&
        v != 'none' &&
        v != '-';
  }

  static String _normalizeGstRegistrationType(dynamic raw, String? gstin) {
    final v = (raw ?? '').toString().trim().toLowerCase();
    if (v == 'none' || v == 'composition' || v == 'regular') return v;
    return _isMeaningfulGstin(gstin) ? 'regular' : 'none';
  }

  static bool _isMissingColumnError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42703' || error.code == 'PGRST204') return true;
      final msg = '${error.message} ${error.details ?? ''}'.toLowerCase();
      return msg.contains('does not exist') || msg.contains('could not find');
    }
    final s = error.toString().toLowerCase();
    return s.contains('42703') ||
        s.contains('pgrst204') ||
        s.contains('does not exist') ||
        (s.contains('could not find') && s.contains('column'));
  }

  void _resetGstFields() {
    _restaurantGstin = null;
    _gstRegistrationType = 'none';
    _defaultGstRateValue = _defaultGstRate;
    _pricesIncludeTax = true;
    _stateCode = _defaultStateCode;
    _showBuyerGstinOnPos = false;
  }

  void updateRestaurantDetails({String? name, String? upiVpa, String? address, String? phone, String? gstin, String? server}) {
    if (name != null) _restaurantName = name;
    if (upiVpa != null) _restaurantUpiVpa = upiVpa;
    if (address != null) _restaurantAddress = address;
    if (phone != null) _restaurantPhone = phone;
    if (gstin != null) _restaurantGstin = gstin;
    if (server != null) _serverName = server;
    notifyListeners();
  }

  void updateGstSettings({
    String? gstin,
    String? registrationType,
    double? defaultGstRate,
    bool? pricesIncludeTax,
    String? stateCode,
    bool? showBuyerGstinOnPos,
  }) {
    if (gstin != null) {
      final cleaned = gstin.trim().toUpperCase();
      _restaurantGstin = cleaned.isEmpty ? null : cleaned;
    }
    if (registrationType != null) {
      final norm = registrationType.trim().toLowerCase();
      if (norm == 'none' || norm == 'composition' || norm == 'regular') {
        _gstRegistrationType = norm;
      }
    }
    if (defaultGstRate != null && defaultGstRate >= 0) {
      _defaultGstRateValue = defaultGstRate;
    }
    if (pricesIncludeTax != null) _pricesIncludeTax = pricesIncludeTax;
    if (stateCode != null && stateCode.trim().isNotEmpty) {
      _stateCode = stateCode.trim();
    }
    if (showBuyerGstinOnPos != null) {
      _showBuyerGstinOnPos = showBuyerGstinOnPos;
    }
    notifyListeners();
  }

  String? _loadedRestaurantId;
  int _accessLoadGen = 0;

  static String _cacheKey(String userId) => 'access_cache_$userId';

  /// Hydrates cached access state synchronously from SharedPreferences for instant cold start.
  Future<bool> hydrateFromCache(String userId, String? fallbackRestaurantId) async {
    final gen = ++_accessLoadGen;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (gen != _accessLoadGen) return false;
      final raw = prefs.getString(_cacheKey(userId));
      if (raw == null || raw.isEmpty) return false;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _userId = userId;
      _restaurantId = map['restaurant_id']?.toString() ?? fallbackRestaurantId;
      _loadedRestaurantId = _restaurantId;
      _restaurantName = map['restaurant_name']?.toString();
      _restaurantAddress = map['restaurant_address']?.toString();
      _restaurantPhone = map['restaurant_phone']?.toString();
      _restaurantGstin = map['restaurant_gstin']?.toString();
      _gstRegistrationType = map['gst_registration_type']?.toString() ?? 'none';
      _defaultGstRateValue = (map['default_gst_rate'] as num?)?.toDouble() ?? _defaultGstRate;
      _pricesIncludeTax = map['prices_include_tax'] == true;
      _stateCode = map['state_code']?.toString() ?? _defaultStateCode;
      _showBuyerGstinOnPos = map['show_buyer_gstin_on_pos'] == true;
      _serverName = map['server_name']?.toString();
      _roleName = map['role_name']?.toString();
      _userEmail = map['user_email']?.toString();
      _restaurantUpiVpa = map['restaurant_upi_vpa']?.toString();
      _isAdmin = map['is_admin'] == true;
      _isSuperAdmin = map['is_super_admin'] == true;
      _permissions
        ..clear()
        ..addAll(((map['permissions'] as List?) ?? const []).map((e) => e.toString()));
      _subscriptionComponents
        ..clear()
        ..addAll(((map['subscription_components'] as List?) ?? const []).map((e) => e.toString()));
      _initialized = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _persistCache() async {
    final uid = _userId;
    if (uid == null || uid.isEmpty) return;
    final gen = _accessLoadGen;
    // Snapshot state BEFORE awaiting preferences so concurrent account switches cannot mix data.
    final encoded = jsonEncode({
      'restaurant_id': _restaurantId,
      'restaurant_name': _restaurantName,
      'restaurant_address': _restaurantAddress,
      'restaurant_phone': _restaurantPhone,
      'restaurant_gstin': _restaurantGstin,
      'gst_registration_type': _gstRegistrationType,
      'default_gst_rate': _defaultGstRateValue,
      'prices_include_tax': _pricesIncludeTax,
      'state_code': _stateCode,
      'show_buyer_gstin_on_pos': _showBuyerGstinOnPos,
      'server_name': _serverName,
      'role_name': _roleName,
      'user_email': _userEmail,
      'restaurant_upi_vpa': _restaurantUpiVpa,
      'is_admin': _isAdmin,
      'is_super_admin': _isSuperAdmin,
      'permissions': _permissions.toList(),
      'subscription_components': _subscriptionComponents.toList(),
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (gen != _accessLoadGen) return;
      await prefs.setString(_cacheKey(uid), encoded);
    } catch (_) {}
  }

  /// Loads profile, role permissions, restaurant details, and subscription concurrently with timeouts.
  Future<void> loadUserAccess(
    String userId,
    String? restaurantId, {
    bool hasFullAccess = false,
    bool isSuperAdmin = false,
  }) async {
    final gen = ++_accessLoadGen;
    // Compare against the previously LOADED restaurant ID so switchRestaurant() cannot look like a same-outlet refresh.
    final effectiveRestId = (restaurantId != null && restaurantId.isNotEmpty)
        ? restaurantId
        : (_initialized && _userId == userId ? _loadedRestaurantId : restaurantId);
    final preservingSameContext =
        _initialized && _userId == userId && _loadedRestaurantId == effectiveRestId;
    if (!preservingSameContext) {
      _initialized = false;
      _permissions.clear();
      _subscriptionComponents.clear();
      _restaurantName = null;
      _restaurantAddress = null;
      _restaurantPhone = null;
      _resetGstFields();
      _serverName = null;
      _roleName = null;
      _userEmail = null;
      _restaurantUpiVpa = null;
    }
    _userId = userId;
    _restaurantId = effectiveRestId;
    _isAdmin = hasFullAccess || (preservingSameContext && _isAdmin);
    _isSuperAdmin = isSuperAdmin || (preservingSameContext && _isSuperAdmin);

    try {
      final initialRestId = restaurantId;

      // 1. Run profile + known-restaurant + subscription + non-admin RPCs in parallel with timeouts
      Future<Map<String, dynamic>?> fetchRestaurant(String rid) async {
        try {
          return await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurants')
                .select(
                  'id, name, upi_id, address, phone, gstin, '
                  'gst_registration_type, default_gst_rate, prices_include_tax, '
                  'state_code, show_buyer_gstin_on_pos',
                )
                .eq('id', rid)
                .maybeSingle(),
          );
        } catch (e) {
          if (_isMissingColumnError(e)) {
            return await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('restaurants')
                  .select('id, name, upi_id, address, phone, gstin')
                  .eq('id', rid)
                  .maybeSingle(),
            );
          }
          rethrow;
        }
      }

      Future<({bool ok, Map<String, dynamic>? data})> fetchSubscription(String rid) async {
        try {
          final row = await SupabaseConfig.runRead(
            () => SupabaseConfig.client
                .from('restaurant_subscriptions')
                .select('components, subscription_plans(components)')
                .eq('restaurant_id', rid)
                .eq('status', 'active')
                .maybeSingle(),
          );
          return (ok: true, data: row);
        } catch (e) {
          debugPrint('[AccessController] Subscription query note: $e');
          return (ok: false, data: null);
        }
      }

      final hasInitialRest = initialRestId != null && initialRestId.isNotEmpty;
      final results = await Future.wait<dynamic>([
        SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('profiles')
              .select('*, roles:role_id(name, has_full_access)')
              .eq('id', userId)
              .maybeSingle(),
        ).catchError((Object e) {
          debugPrint('[AccessController] Profile query note: $e');
          return null;
        }),
        hasInitialRest
            ? fetchRestaurant(initialRestId).catchError((Object e) {
                debugPrint('[AccessController] Restaurant query note: $e');
                return null;
              })
            : Future.value(null),
        hasInitialRest
            ? fetchSubscription(initialRestId)
            : Future.value((ok: false, data: null)),
        !hasFullAccess
            ? SupabaseConfig.runRead(
                () => SupabaseConfig.client.rpc(
                  'get_user_permissions',
                  params: {'p_user_id': userId},
                ),
              ).catchError((Object e) {
                debugPrint('[AccessController] get_user_permissions note: $e');
                return null;
              })
            : Future.value(null),
        !hasFullAccess
            ? SupabaseConfig.runRead(
                () => SupabaseConfig.client.rpc(
                  'get_user_components',
                  params: {'user_id': userId},
                ),
              ).catchError((Object _) => null)
            : Future.value(null),
      ]);

      if (gen != _accessLoadGen) return;

      final profile = results[0] as Map<String, dynamic>?;
      Map<String, dynamic>? rest = results[1] as Map<String, dynamic>?;
      var subResult = results[2] as ({bool ok, Map<String, dynamic>? data});
      final permResponse = results[3];
      final compResponse = results[4];

      if (profile != null) {
        final sName = profile['full_name'] ??
            profile['name'] ??
            profile['display_name'] ??
            [profile['first_name'], profile['last_name']]
                .where((e) => e != null && e.toString().trim().isNotEmpty)
                .join(' ');
        if (sName.toString().trim().isNotEmpty) {
          _serverName = sName.toString().trim();
        }
        final pEmail = profile['email']?.toString().trim();
        if (pEmail != null && pEmail.isNotEmpty) {
          _userEmail = pEmail;
        }

        final roleName = (profile['role_name_text'] ??
                profile['role'] ??
                profile['roles']?['name'] ??
                '')
            .toString()
            .toLowerCase()
            .trim();
        if (roleName.isNotEmpty) {
          _roleName = roleName;
        }
        // Authoritatively replace cached admin flags on a successful profile read.
        final profileIsSuperAdmin = roleName == 'superadmin';
        final fullAcc = profile['roles']?['has_full_access'] == true ||
            roleName == 'owner' ||
            roleName == 'admin' ||
            profileIsSuperAdmin;
        _isSuperAdmin = isSuperAdmin || profileIsSuperAdmin;
        _isAdmin = hasFullAccess || fullAcc;

        final pRestId = profile['restaurant_id']?.toString();
        if ((_restaurantId == null || _restaurantId!.isEmpty) &&
            pRestId != null &&
            pRestId.isNotEmpty) {
          _restaurantId = pRestId;
        }
      }

      // If profile revealed a restaurantId not known upfront, fetch restaurant + subscription concurrently
      if (!hasInitialRest &&
          _restaurantId != null &&
          _restaurantId!.isNotEmpty) {
        final late = await Future.wait<dynamic>([
          fetchRestaurant(_restaurantId!).catchError((_) => null),
          fetchSubscription(_restaurantId!),
        ]);
        if (gen != _accessLoadGen) return;
        rest = late[0] as Map<String, dynamic>?;
        subResult = late[1] as ({bool ok, Map<String, dynamic>? data});
      }

      if (rest != null) {
        if (rest['name'] != null && rest['name'].toString().isNotEmpty) {
          _restaurantName = rest['name'].toString();
        }
        final rawUpi = rest['upi_id']?.toString().trim();
        _restaurantUpiVpa = (rawUpi != null && rawUpi.isNotEmpty) ? rawUpi : null;
        final addr = rest['address']?.toString().trim() ?? '';
        _restaurantAddress = addr.isNotEmpty ? addr : null;
        _restaurantPhone = rest['phone']?.toString();
        final rawGstin = rest['gstin']?.toString().trim();
        _restaurantGstin =
            (rawGstin != null && rawGstin.isNotEmpty) ? rawGstin : null;
        _gstRegistrationType = _normalizeGstRegistrationType(
          rest['gst_registration_type'],
          _restaurantGstin,
        );
        final parsedRate = rest['default_gst_rate'] is num
            ? (rest['default_gst_rate'] as num).toDouble()
            : double.tryParse(rest['default_gst_rate']?.toString() ?? '');
        if (parsedRate != null && parsedRate >= 0) {
          _defaultGstRateValue = parsedRate;
        }
        if (rest['prices_include_tax'] is bool) {
          _pricesIncludeTax = rest['prices_include_tax'] as bool;
        }
        final rawState = rest['state_code']?.toString().trim() ?? '';
        if (rawState.isNotEmpty) {
          _stateCode = rawState;
        } else {
          _stateCode =
              _deriveStateCodeFromGstin(_restaurantGstin) ?? _defaultStateCode;
        }
        if (rest['show_buyer_gstin_on_pos'] is bool) {
          _showBuyerGstinOnPos = rest['show_buyer_gstin_on_pos'] as bool;
        }
      }

      if (!_isAdmin) {
        if (permResponse is List || compResponse is List) {
          _permissions.clear();
        }
        if (permResponse is List) {
          for (final row in permResponse) {
            final p = (row['permission'] ?? '').toString().toLowerCase().trim();
            if (p.isNotEmpty) _permissions.add(p);
          }
        }
        if (compResponse is List) {
          for (final row in compResponse) {
            final c =
                (row['component_name'] ?? '').toString().toLowerCase().trim();
            if (c.isNotEmpty) _permissions.add(c);
          }
        }
      }

      if (subResult.ok) {
        _subscriptionComponents.clear();
        final subResponse = subResult.data;
        if (subResponse != null) {
          final planData = subResponse['subscription_plans'];
          final planComps = (planData != null && planData['components'] is List)
              ? (planData['components'] as List)
                  .map((e) => e.toString().toLowerCase().trim())
                  .toSet()
              : <String>{};
          final customComps = (subResponse['components'] is List)
              ? (subResponse['components'] as List)
                  .map((e) => e.toString().toLowerCase().trim())
                  .toSet()
              : <String>{};

          _subscriptionComponents.addAll(planComps);
          _subscriptionComponents.addAll(customComps);
          _normalizeLegacySubscriptionKeys();
        }
      }
      _loadedRestaurantId = _restaurantId;
    } catch (e) {
      debugPrint('[AccessController] Error loading access: $e');
    } finally {
      if (gen == _accessLoadGen) {
        _initialized = true;
        await _persistCache();
        notifyListeners();
      }
    }
  }

  /// Normalizes legacy plan keys (`quickserve-pos`, bare `pos`, `quickserve.qsr_pos`)
  /// by replacing/mapping them to canonical keys so `quickserve.qsr_pos` grants
  /// `qsr-pos` without satisfying the parent `quickserve` check.
  void _normalizeLegacySubscriptionKeys() {
    final toRemove = <String>{};
    final toAdd = <String>{};
    for (final k in _subscriptionComponents) {
      if (k == 'quickserve-pos') {
        toRemove.add(k);
        toAdd.add('quickserve');
      } else if (k.startsWith('quickserve-pos.')) {
        toRemove.add(k);
        toAdd.add('quickserve.${k.substring('quickserve-pos.'.length)}');
      } else if (k == 'pos') {
        toAdd.add('qsr-pos');
      } else if (k == 'quickserve.qsr_pos') {
        toRemove.add(k);
        toAdd.add('qsr-pos');
      }
    }
    _subscriptionComponents.removeAll(toRemove);
    _subscriptionComponents.addAll(toAdd);
  }

  /// Layer 1: Subscription Gate (fail-closed; matches web `useSubscriptionAccess`)
  bool hasSubscriptionAccess(String component) {
    if (_isSuperAdmin) return true;
    if (_subscriptionComponents.isEmpty) return false;
    final c = component.toLowerCase().trim();
    if (c.isEmpty) return false;

    if (_subscriptionComponents.contains(c)) return true;

    // Walk up wildcard hierarchy (e.g. 'reports.*' grants 'reports.analytics')
    final segments = c.split('.');
    for (int i = segments.length - 1; i >= 1; i--) {
      final wildcard = '${segments.sublist(0, i).join('.')}.*';
      if (_subscriptionComponents.contains(wildcard)) return true;
    }

    return _subscriptionComponents.any((k) =>
        k == c || k.startsWith('$c.') || c.startsWith('$k.'));
  }

  /// Layer 2: Permission Guard (strict RBAC; fail-closed)
  bool hasPermission(String permission) {
    if (_isAdmin || _isSuperAdmin) return true;
    final p = permission.toLowerCase().trim();
    if (p.isEmpty) return false;

    if (_permissions.contains(p)) return true;
    return _permissions.any(
        (c) => c == p || c.startsWith('$p.') || p.startsWith('$c.'));
  }

  /// Layer 3: Feature Lock
  bool hasFeature(String featureKey) {
    if (_isSuperAdmin) return true;
    return hasSubscriptionAccess(featureKey);
  }

  /// Switches active franchise / outlet context for multi-store owners & managers.
  Future<void> switchRestaurant(
    String targetRestaurantId, {
    String? restaurantName,
  }) async {
    if (targetRestaurantId.isEmpty) return;
    _restaurantId = targetRestaurantId;
    if (restaurantName != null && restaurantName.isNotEmpty) {
      _restaurantName = restaurantName;
    }

    if (_userId != null && _userId!.isNotEmpty) {
      // loadUserAccess sets _restaurantId and calls notifyListeners() only if still the active generation.
      await loadUserAccess(
        _userId!,
        targetRestaurantId,
        hasFullAccess: _isAdmin,
        isSuperAdmin: _isSuperAdmin,
      );
    } else {
      notifyListeners();
    }
  }

  void clear() {
    _accessLoadGen++;
    final prevUserId = _userId;
    if (prevUserId != null && prevUserId.isNotEmpty) {
      unawaited(
        SharedPreferences.getInstance()
            .then((prefs) => prefs.remove('access_cache_$prevUserId'))
            .catchError((_) => false),
      );
    }
    _initialized = false;
    _isAdmin = false;
    _isSuperAdmin = false;
    _restaurantId = null;
    _loadedRestaurantId = null;
    _userId = null;
    _restaurantName = null;
    _restaurantAddress = null;
    _restaurantPhone = null;
    _resetGstFields();
    _serverName = null;
    _roleName = null;
    _userEmail = null;
    _restaurantUpiVpa = null;
    _permissions.clear();
    _subscriptionComponents.clear();
    notifyListeners();
  }
}
