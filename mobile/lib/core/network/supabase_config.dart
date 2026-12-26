import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String url = 'https://api.swadeshisolutions.co.in';
  static const String anonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiIsImlzcyI6InN1cGFiYXNlIiwiaWF0IjoxNzk2NTI5MzY1LCJleHAiOjE5NTQyMDkzNjV9.-pmTYdgR04r31iQ9VSdYP4y02EObGTDi7XAEdJkx-Ew';

  static const Duration defaultReadTimeout = Duration(seconds: 8);
  static const Duration sessionRefreshWindow = Duration(seconds: 90);
  static const Duration readRetryDelay = Duration(milliseconds: 250);

  static Future<bool>? _sessionRefreshInFlight;

  static SupabaseClient get client => Supabase.instance.client;

  static User? get currentUserOrNull {
    try {
      return Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: url,
      anonKey: anonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
  }

  /// Returns true when [error] looks like a transient socket/timeout failure
  /// (common after idle keep-alive teardown) rather than an auth/RLS/4xx error.
  static bool isTransientNetworkError(Object error) {
    if (error is TimeoutException ||
        error is SocketException ||
        error is HandshakeException ||
        error is HttpException) {
      return true;
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('timeoutexception') ||
        msg.contains('timed out') ||
        msg.contains('socketexception') ||
        msg.contains('connection closed') ||
        msg.contains('connection reset') ||
        msg.contains('broken pipe') ||
        msg.contains('clientexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection refused');
  }

  /// Runs an idempotent read operation with a timeout and a single retry on
  /// transient network/stale-socket failures. NEVER use for non-idempotent writes.
  static Future<T> runRead<T>(
    Future<T> Function() operation, {
    Duration timeout = defaultReadTimeout,
    Duration retryDelay = readRetryDelay,
  }) async {
    try {
      return await operation().timeout(timeout);
    } catch (error) {
      if (!isTransientNetworkError(error)) rethrow;
      await Future<void>.delayed(retryDelay);
      return await operation().timeout(timeout);
    }
  }

  /// Ensures the active Supabase session token is fresh and synced to Realtime.
  /// Deduplicates concurrent refresh calls; safe to call on idle wake/resume.
  static Future<bool> ensureFreshSession({
    Duration refreshWindow = sessionRefreshWindow,
  }) {
    final inFlight = _sessionRefreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _ensureFreshSessionImpl(refreshWindow).whenComplete(() {
      _sessionRefreshInFlight = null;
    });
    _sessionRefreshInFlight = future;
    return future;
  }

  static Future<bool> _ensureFreshSessionImpl(Duration refreshWindow) async {
    try {
      final auth = Supabase.instance.client.auth;
      final session = auth.currentSession;
      if (session == null) return false;

      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final expiresAt = session.expiresAt;
      final needsRefresh =
          expiresAt == null || (expiresAt - nowSeconds) <= refreshWindow.inSeconds;

      if (!needsRefresh) {
        return true;
      }

      final response = await auth
          .refreshSession()
          .timeout(const Duration(seconds: 6));
      final freshSession = response.session ?? auth.currentSession;
      if (freshSession != null) {
        await Supabase.instance.client.realtime
            .setAuth(freshSession.accessToken);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[SupabaseConfig] Session refresh note: $e');
      return false;
    }
  }
}
