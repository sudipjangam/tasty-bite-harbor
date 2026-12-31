import 'package:flutter/foundation.dart';
import '../network/supabase_config.dart';

class AccessController extends ChangeNotifier {
  static final AccessController _instance = AccessController._internal();
  factory AccessController() => _instance;
  AccessController._internal();

  bool _initialized = false;
  bool _isAdmin = false;
  bool _isSuperAdmin = false;
  String? _restaurantId;
  String? _userId;
  String? _restaurantName;
  String? _restaurantAddress;
  String? _restaurantPhone;
  String? _restaurantGstin;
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

  void updateRestaurantDetails({String? name, String? upiVpa, String? address, String? phone, String? gstin, String? server}) {
    if (name != null) _restaurantName = name;
    if (upiVpa != null) _restaurantUpiVpa = upiVpa;
    if (address != null) _restaurantAddress = address;
    if (phone != null) _restaurantPhone = phone;
    if (gstin != null) _restaurantGstin = gstin;
    if (server != null) _serverName = server;
    notifyListeners();
  }

  Future<void> loadUserAccess(
    String userId,
    String? restaurantId, {
    bool hasFullAccess = false,
    bool isSuperAdmin = false,
  }) async {
    _initialized = false;
    _permissions.clear();
    _subscriptionComponents.clear();
    _restaurantName = null;
    _restaurantAddress = null;
    _restaurantPhone = null;
    _restaurantGstin = null;
    _serverName = null;
    _roleName = null;
    _userEmail = null;
    _restaurantUpiVpa = null;
    _userId = userId;
    _restaurantId = restaurantId;
    _isAdmin = hasFullAccess;
    _isSuperAdmin = isSuperAdmin;

    try {
      // 1. Fetch User Profile to verify role and real restaurant
      try {
        final profile = await SupabaseConfig.client
            .from('profiles')
            .select('*, roles:role_id(*)')
            .eq('id', userId)
            .maybeSingle();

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

          final roleName = (profile['role_name_text'] ?? profile['role'] ?? profile['roles']?['name'] ?? '').toString().toLowerCase().trim();
          if (roleName.isNotEmpty) {
            _roleName = roleName;
          }
          if (roleName == 'superadmin') {
            _isSuperAdmin = true;
            _isAdmin = true;
          }
          final fullAcc = profile['roles']?['has_full_access'] == true ||
              roleName == 'owner' ||
              roleName == 'admin' ||
              roleName == 'superadmin';
          if (fullAcc) {
            _isAdmin = true;
          }

          final pRestId = profile['restaurant_id']?.toString();
          if ((_restaurantId == null || _restaurantId!.isEmpty) &&
              pRestId != null &&
              pRestId.isNotEmpty) {
            _restaurantId = pRestId;
          }
        }
      } catch (e) {
        debugPrint('[AccessController] Profile query note: $e');
      }

      // 2. Fetch Restaurant Name, Address, Phone, GSTIN & UPI VPA
      try {
        var restQuery = SupabaseConfig.client
            .from('restaurants')
            .select('id, name, upi_id, address, phone, gstin');

        Map<String, dynamic>? rest;
        if (_restaurantId != null && _restaurantId!.isNotEmpty) {
          rest = await restQuery.eq('id', _restaurantId!).maybeSingle();
        }

        if (rest != null) {
          if (rest['name'] != null && rest['name'].toString().isNotEmpty) {
            _restaurantName = rest['name'].toString();
          }
          if (rest['upi_id'] != null && rest['upi_id'].toString().isNotEmpty) {
            _restaurantUpiVpa = rest['upi_id'].toString();
          }
          final addr = rest['address']?.toString().trim() ?? '';
          _restaurantAddress = addr.isNotEmpty ? addr : null;
          _restaurantPhone = rest['phone']?.toString();
          _restaurantGstin = rest['gstin']?.toString();
        }
      } catch (e) {
        debugPrint('[AccessController] Restaurant query note: $e');
      }

      // 3 & 4. Fetch User Role Permissions & Components for non-admin staff
      if (!_isAdmin) {
        try {
          final permResponse = await SupabaseConfig.client.rpc(
            'get_user_permissions',
            params: {'p_user_id': userId},
          );
          if (permResponse is List) {
            for (final row in permResponse) {
              final p = (row['permission'] ?? '').toString().toLowerCase().trim();
              if (p.isNotEmpty) _permissions.add(p);
            }
          }
        } catch (e) {
          debugPrint('[AccessController] get_user_permissions note: $e');
        }

        try {
          final compResponse = await SupabaseConfig.client.rpc(
            'get_user_components',
            params: {'user_id': userId},
          );
          if (compResponse is List) {
            for (final row in compResponse) {
              final c = (row['component_name'] ?? '').toString().toLowerCase().trim();
              if (c.isNotEmpty) _permissions.add(c);
            }
          }
        } catch (_) {}
      }

      // 5. Fetch Restaurant Subscription Components if restaurantId exists
      if (_restaurantId != null && _restaurantId!.isNotEmpty) {
        try {
          final subResponse = await SupabaseConfig.client
              .from('restaurant_subscriptions')
              .select('components, subscription_plans(components)')
              .eq('restaurant_id', _restaurantId!)
              .eq('status', 'active')
              .maybeSingle();

          if (subResponse != null) {
            final planData = subResponse['subscription_plans'];
            final planComps = (planData != null && planData['components'] is List)
                ? (planData['components'] as List).map((e) => e.toString().toLowerCase().trim()).toSet()
                : <String>{};
            final customComps = (subResponse['components'] is List)
                ? (subResponse['components'] as List).map((e) => e.toString().toLowerCase().trim()).toSet()
                : <String>{};

            _subscriptionComponents.addAll(planComps);
            _subscriptionComponents.addAll(customComps);
            _normalizeLegacySubscriptionKeys();
          }
        } catch (e) {
          debugPrint('[AccessController] Subscription query note: $e');
        }
      }
    } catch (e) {
      debugPrint('[AccessController] Error loading access: $e');
    } finally {
      _initialized = true;
      notifyListeners();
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
    notifyListeners();

    if (_userId != null && _userId!.isNotEmpty) {
      await loadUserAccess(
        _userId!,
        targetRestaurantId,
        hasFullAccess: _isAdmin,
        isSuperAdmin: _isSuperAdmin,
      );
      _restaurantId = targetRestaurantId;
      notifyListeners();
    }
  }

  void clear() {
    _initialized = false;
    _isAdmin = false;
    _isSuperAdmin = false;
    _restaurantId = null;
    _userId = null;
    _restaurantName = null;
    _restaurantAddress = null;
    _restaurantPhone = null;
    _restaurantGstin = null;
    _serverName = null;
    _roleName = null;
    _userEmail = null;
    _restaurantUpiVpa = null;
    _permissions.clear();
    _subscriptionComponents.clear();
    notifyListeners();
  }
}
