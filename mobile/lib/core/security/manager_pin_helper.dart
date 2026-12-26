import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Shared Manager Cancel PIN hashing & secure-storage cache helper
/// used by both OrdersScreen (verification/offline lockout) and
/// SecurityScreen (owner PIN configuration & policy sync).
class ManagerPinHelper {
  static const FlutterSecureStorage storage = FlutterSecureStorage();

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
    await storage.delete(key: attemptsKey(restaurantId));
    await storage.delete(key: lockoutKey(restaurantId));
  }
}
