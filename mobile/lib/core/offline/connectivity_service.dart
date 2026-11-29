import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Tracks live network availability across Wi-Fi / Cellular / Ethernet
/// and notifies listeners immediately on transitions.
class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  final ValueNotifier<bool> isOnline = ValueNotifier<bool>(true);
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  VoidCallback? onReconnect;
  bool _initialized = false;

  Future<void> init({VoidCallback? onReconnectCallback}) async {
    if (onReconnectCallback != null) {
      onReconnect = onReconnectCallback;
    }
    if (_initialized) return;
    _initialized = true;

    try {
      final results = await Connectivity().checkConnectivity();
      isOnline.value = _hasNetwork(results);
      _subscription = Connectivity().onConnectivityChanged.listen((results) {
        final nextOnline = _hasNetwork(results);
        final wasOffline = !isOnline.value;
        isOnline.value = nextOnline;
        if (wasOffline && nextOnline) {
          onReconnect?.call();
        }
      });
    } catch (e) {
      debugPrint('[ConnectivityService] init fallback (online assumed): $e');
      isOnline.value = true;
    }
  }

  Future<bool> refresh() async {
    try {
      final results = await Connectivity().checkConnectivity();
      final nextOnline = _hasNetwork(results);
      final wasOffline = !isOnline.value;
      isOnline.value = nextOnline;
      if (wasOffline && nextOnline) {
        onReconnect?.call();
      }
      return nextOnline;
    } catch (_) {
      return isOnline.value;
    }
  }

  /// Marks connection transiently unreachable when a Supabase call fails due to network loss.
  void reportNetworkFailure() {
    isOnline.value = false;
  }

  void reportNetworkSuccess() {
    final wasOffline = !isOnline.value;
    isOnline.value = true;
    if (wasOffline) {
      onReconnect?.call();
    }
  }

  static bool _hasNetwork(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any((r) => r != ConnectivityResult.none);
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _initialized = false;
  }
}
