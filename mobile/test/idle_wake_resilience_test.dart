import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/core/network/supabase_config.dart';
import 'package:swadeshi_pos/core/offline/connectivity_service.dart';

void main() {
  group('SupabaseConfig idle-wake read retry', () {
    test('retries once on transient socket error and succeeds', () async {
      var attempts = 0;
      final result = await SupabaseConfig.runRead<String>(
        () async {
          attempts++;
          if (attempts == 1) {
            throw const SocketException('Connection reset by peer');
          }
          return 'ok';
        },
        retryDelay: const Duration(milliseconds: 1),
      );
      expect(result, equals('ok'));
      expect(attempts, equals(2));
    });

    test('retries once on timeout and succeeds', () async {
      var attempts = 0;
      final result = await SupabaseConfig.runRead<int>(
        () async {
          attempts++;
          if (attempts == 1) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          return 42;
        },
        timeout: const Duration(milliseconds: 20),
        retryDelay: const Duration(milliseconds: 1),
      );
      expect(result, equals(42));
      expect(attempts, equals(2));
    });

    test('does not retry non-transient auth/RLS errors', () async {
      var attempts = 0;
      await expectLater(
        () => SupabaseConfig.runRead<String>(
          () async {
            attempts++;
            throw StateError('permission denied for table restaurant_tables');
          },
          retryDelay: const Duration(milliseconds: 1),
        ),
        throwsA(isA<StateError>()),
      );
      expect(attempts, equals(1));
    });

    test('isTransientNetworkError classifies common idle failures', () {
      expect(
        SupabaseConfig.isTransientNetworkError(TimeoutException('timed out')),
        isTrue,
      );
      expect(
        SupabaseConfig.isTransientNetworkError(
          Exception('ClientException: Connection closed before full header'),
        ),
        isTrue,
      );
      expect(
        SupabaseConfig.isTransientNetworkError(
          Exception('PostgrestException: permission denied'),
        ),
        isFalse,
      );
    });
  });

  group('ConnectivityService idle-wake coordination', () {
    test('triggers wake recovery after idle tap >= 2m and debounces rapid calls',
        () {
      final svc = ConnectivityService();
      svc.resetWakeStateForTest();
      final before = svc.wakeRevision.value;
      final base = DateTime(2026, 12, 26, 10, 0, 0);

      // First interaction establishes baseline without waking.
      svc.markUserInteraction(now: base);
      expect(svc.wakeRevision.value, equals(before));

      // Short gap does not wake.
      svc.markUserInteraction(now: base.add(const Duration(seconds: 45)));
      expect(svc.wakeRevision.value, equals(before));

      // Idle >= 2m wakes once.
      svc.markUserInteraction(now: base.add(const Duration(minutes: 3)));
      expect(svc.wakeRevision.value, equals(before + 1));

      // Rapid manual wake inside debounce window is ignored.
      svc.triggerWakeRecovery(reason: 'dup');
      expect(svc.wakeRevision.value, equals(before + 1));

      // Forced wake bypasses debounce.
      svc.triggerWakeRecovery(reason: 'reconnect', force: true);
      expect(svc.wakeRevision.value, equals(before + 2));
    });
  });
}
