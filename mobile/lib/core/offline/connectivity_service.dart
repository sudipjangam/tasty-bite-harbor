import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Tracks live network availability across Wi-Fi / Cellular / Ethernet
/// and coordinates debounced idle-wake recovery across screens.
class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  static const Duration minBackgroundWakeDuration = Duration(seconds: 30);
  static const Duration minIdleWakeDuration = Duration(minutes: 2);
  static const Duration wakeDebounceDuration = Duration(seconds: 15);

  final ValueNotifier<bool> isOnline = ValueNotifier<bool>(true);

  /// Increments on reconnect or idle/resume wake so mounted screens can
  /// resubscribe dead realtime channels and silently refresh data.
  final ValueNotifier<int> wakeRevision = ValueNotifier<int>(0);

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  VoidCallback? onReconnect;
  Future<void> Function()? onWake;
  bool _initialized = false;
  DateTime? _lastInteractionAt;
  DateTime? _lastWakeAt;

  Future<void> init({
    VoidCallback? onReconnectCallback,
    Future<void> Function()? onWakeCallback,
  }) async {
    if (onReconnectCallback != null) {
      onReconnect = onReconnectCallback;
    }
    if (onWakeCallback != null) {
      onWake = onWakeCallback;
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
          triggerWakeRecovery(reason: 'reconnect', force: true);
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
        triggerWakeRecovery(reason: 'reconnect', force: true);
      }
      return nextOnline;
    } catch (_) {
      return isOnline.value;
    }
  }

  /// Tracks screen-on user activity. When a user taps after being idle for
  /// [minIdleWakeDuration], fires a non-blocking wake recovery signal.
  void markUserInteraction({DateTime? now}) {
    final ts = now ?? DateTime.now();
    final prev = _lastInteractionAt;
    _lastInteractionAt = ts;
    if (prev != null && ts.difference(prev) >= minIdleWakeDuration) {
      triggerWakeRecovery(reason: 'idle_tap');
    }
  }

  /// Broadcasts a debounced wake signal for session refresh, realtime
  /// resubscribe, and silent data reload.
  void triggerWakeRecovery({String reason = 'manual', bool force = false}) {
    final now = DateTime.now();
    final last = _lastWakeAt;
    if (!force &&
        last != null &&
        now.difference(last) < wakeDebounceDuration) {
      return;
    }
    _lastWakeAt = now;
    _lastInteractionAt = now;
    debugPrint('[ConnectivityService] wake recovery ($reason)');

    final wakeCb = onWake;
    if (wakeCb != null) {
      unawaited(wakeCb().catchError((Object e) {
        debugPrint('[ConnectivityService] onWake error: $e');
      }));
    }
    wakeRevision.value++;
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
      triggerWakeRecovery(reason: 'network_success', force: true);
    }
  }

  static bool _hasNetwork(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any((r) => r != ConnectivityResult.none);
  }

  @visibleForTesting
  void resetWakeStateForTest() {
    _lastInteractionAt = null;
    _lastWakeAt = null;
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _initialized = false;
  }
}
