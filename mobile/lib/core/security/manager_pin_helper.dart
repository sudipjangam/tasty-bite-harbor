import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Shared Manager Cancel PIN hashing, secure-storage cache, offline lockout
/// tracking, and canonical preset reason lists used by Orders, QR queue, and
/// Security settings.
class ManagerPinHelper {
  static const FlutterSecureStorage storage = FlutterSecureStorage();

  static const int maxOfflineAttempts = 5;
  static const Duration offlineLockoutDuration = Duration(minutes: 5);

  static const List<String> cancelReasons = [
    'Customer changed mind',
    'Wrong items punched',
    'Duplicate bill / KOT',
    'Kitchen unable to fulfill',
    'Payment method correction',
    'Other',
  ];

  static const List<String> qrRejectReasons = [
    'Item out of stock',
    'Kitchen unable to fulfill right now',
    'Duplicate order',
    'Invalid table / room number',
    'Restaurant closing soon',
    'Other',
  ];

  static String reqKey(String restaurantId) => 'mgr_pin_require_$restaurantId';
  static String digestKey(String restaurantId) => 'mgr_pin_digest_$restaurantId';
  static String attemptsKey(String restaurantId) =>
      'mgr_pin_offline_attempts_$restaurantId';
  static String lockoutKey(String restaurantId) =>
      'mgr_pin_offline_lockout_$restaurantId';

  static String hashPin(String restaurantId, String pin) {
    final input = utf8.encode('$restaurantId:${pin.trim()}');
    var s0 = 0x6a09e667;
    var s1 = 0xbb67ae85;
    var s2 = 0x3c6ef372;
    var s3 = 0xa54ff53a;
    for (var round = 0; round < 5000; round++) {
      for (final b in input) {
        s0 = ((s0 ^ b) * 0x9e3779b9) & 0xFFFFFFFF;
        s1 = (((s1 << 5) | (s1 >> 27)) ^ s0) & 0xFFFFFFFF;
        s2 = ((s2 + s1 + round) * 0x85ebca6b) & 0xFFFFFFFF;
        s3 = (((s3 << 7) | (s3 >> 25)) ^ s2) & 0xFFFFFFFF;
      }
    }
    return [s0, s1, s2, s3]
        .map((v) => v.toRadixString(16).padLeft(8, '0'))
        .join();
  }

  /// Constant-time string comparison for digest verification.
  static bool timingSafeEqual(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static Future<void> cachePin({
    required String restaurantId,
    required String pin,
    bool? requirePin,
  }) async {
    await storage.write(
      key: digestKey(restaurantId),
      value: hashPin(restaurantId, pin),
    );
    if (requirePin != null) {
      await storage.write(
        key: reqKey(restaurantId),
        value: requirePin.toString(),
      );
    }
    await resetAttempts(restaurantId);
  }

  /// Returns remaining lockout seconds (>0 if locked out), or 0 if unlocked.
  static Future<int> remainingLockoutSeconds(String restaurantId) async {
    final raw = await storage.read(key: lockoutKey(restaurantId));
    final lockoutMs = int.tryParse(raw ?? '') ?? 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (lockoutMs <= nowMs) return 0;
    return ((lockoutMs - nowMs) / 1000).ceil();
  }

  /// Returns true while the restaurant's offline PIN verification is locked out.
  static Future<bool> isLockedOut(String restaurantId) async {
    return (await remainingLockoutSeconds(restaurantId)) > 0;
  }

  /// Increments offline failed attempts and triggers a 5-minute lockout on the
  /// 5th consecutive failure.
  static Future<({int attempts, bool lockedOut})> recordFailedAttempt(
    String restaurantId,
  ) async {
    final raw = await storage.read(key: attemptsKey(restaurantId));
    final nextAttempts = (int.tryParse(raw ?? '') ?? 0) + 1;
    await storage.write(
      key: attemptsKey(restaurantId),
      value: nextAttempts.toString(),
    );
    if (nextAttempts >= maxOfflineAttempts) {
      final untilMs = DateTime.now().millisecondsSinceEpoch +
          offlineLockoutDuration.inMilliseconds;
      await storage.write(
        key: lockoutKey(restaurantId),
        value: untilMs.toString(),
      );
      return (attempts: nextAttempts, lockedOut: true);
    }
    return (attempts: nextAttempts, lockedOut: false);
  }

  /// Clears offline failed attempt counter and lockout timestamp.
  static Future<void> resetAttempts(String restaurantId) async {
    await storage.delete(key: attemptsKey(restaurantId));
    await storage.delete(key: lockoutKey(restaurantId));
  }
}
