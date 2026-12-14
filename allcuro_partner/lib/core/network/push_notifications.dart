import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';

/// Firebase Cloud Messaging for the partner app (setup: PUSH_SETUP.md).
///
/// Everything here is a no-op until Firebase is configured: without
/// `android/app/google-services.json` / `ios/Runner/GoogleService-Info.plist`
/// [Firebase.initializeApp] fails, [init] catches it and push stays off. The
/// in-app inbox (Realtime) works either way.
///
/// Uses the classic FCM registration token (getToken / onTokenRefresh /
/// deleteToken) with the FCM HTTP v1 API. firebase_messaging 17 marks these
/// deprecated in favour of register()/onRegistered (Installation IDs for
/// direct send); move over once the server side supports that.
///
/// The device token is stored with `register_push_token` (supabase/push.sql)
/// while signed in; on sign-out it is removed. Each row inserted into
/// `public.notifications` for this account (audience 'partner') is then sent
/// to the phone by the `push` Edge Function.
class PushNotifications {
  PushNotifications._();

  static const _app = 'partner';

  static bool _enabled = false;
  static String? _token;
  static StreamSubscription<AuthState>? _authSub;
  static StreamSubscription<String>? _refreshSub;

  /// Called with the message's `data` when the user taps a push. Set by the
  /// app widget (it knows the router); taps that come before are kept.
  static void Function(Map<String, dynamic> data)? _onOpen;
  static Map<String, dynamic>? _pendingOpen;

  static bool get isEnabled => _enabled;

  static set onOpen(void Function(Map<String, dynamic> data)? handler) {
    _onOpen = handler;
    final pending = _pendingOpen;
    if (handler != null && pending != null) {
      _pendingOpen = null;
      handler(pending);
    }
  }

  /// Call once from `main()` after Supabase is initialised. Never throws.
  static Future<void> init() async {
    if (kIsWeb || _enabled) return; // the partner portal has its own (allcuro_web/src/lib/push.ts)
    final client = supabaseOrNull;
    if (client == null) return;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    } catch (e) {
      debugPrint('[push] off — Firebase is not configured for this build ($e)');
      return;
    }
    _enabled = true;
    final messaging = FirebaseMessaging.instance;

    // While the app is open the in-app snackbar (Realtime) already shows the
    // notification, so iOS shouldn't show a banner as well.
    unawaited(
      messaging
          .setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false)
          .catchError((_) {}),
    );

    FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m.data));
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) _open(initial.data);
    } catch (_) {}

    // ignore: deprecated_member_use
    _refreshSub = messaging.onTokenRefresh.listen((t) {
      if (client.auth.currentUser != null) unawaited(_register(t));
    });

    // Already signed in (app restart) → make sure the token is stored.
    if (client.auth.currentUser != null) unawaited(_syncToken(askPermission: true));
    _authSub = client.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.signedIn) {
        // Supabase calls inside this callback can deadlock the auth lock.
        Future<void>.delayed(Duration.zero, () => _syncToken(askPermission: true));
      }
    });
  }

  /// Removes this device's token from the account. Call BEFORE signing out
  /// (the RPC needs the session). Never throws.
  static Future<void> unregister() async {
    if (!_enabled) return;
    final token = _token;
    _token = null;
    try {
      if (token != null) {
        await supabaseOrNull?.rpc('unregister_push_token', params: {'p_token': token});
      }
    } catch (e) {
      debugPrint('[push] token not removed: $e');
    }
    try {
      // A new token is issued on the next sign-in; the old one stops working,
      // so even a failed RPC above can't push to the next person on this phone.
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> _syncToken({required bool askPermission}) async {
    if (!_enabled) return;
    try {
      final messaging = FirebaseMessaging.instance;
      if (askPermission) {
        final settings = await messaging.requestPermission();
        if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      }
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null) await _register(token);
    } catch (e) {
      debugPrint('[push] token not registered: $e');
    }
  }

  static Future<void> _register(String token) async {
    try {
      await supabaseOrNull?.rpc(
        'register_push_token',
        params: {'p_token': token, 'p_platform': _platform, 'p_app': _app},
      );
      _token = token;
    } catch (e) {
      debugPrint('[push] token not registered: $e');
    }
  }

  static String get _platform => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  static void _open(Map<String, dynamic> data) {
    final handler = _onOpen;
    if (handler == null) {
      _pendingOpen = data;
    } else {
      handler(data);
    }
  }

  @visibleForTesting
  static Future<void> dispose() async {
    await _authSub?.cancel();
    await _refreshSub?.cancel();
  }
}
