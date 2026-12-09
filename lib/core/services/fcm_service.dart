import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../constants/api_constants.dart';
import 'api_service.dart';
import 'native_bridge_service.dart';
import 'storage_service.dart';

/// Top-level background handler required by firebase_messaging.
/// Neutral push payload only contains notification type & IDs; no sensitive data is processed here.
@pragma('vm:entry-point')
Future<void> jedaFirebaseBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {}
}

class NeutralPushEvent {
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final bool openedFromTap;

  const NeutralPushEvent({
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.openedFromTap,
  });
}

/// Manages Firebase Cloud Messaging (T15b) with graceful degradation:
/// - If Firebase / Play Services is unavailable or notification permission is denied,
///   all methods fail silently and the app continues working via polling + in-app notifications.
/// - Stops sending token updates on logout.
class FcmService {
  FcmService._();
  static final FcmService instance = FcmService._();

  final StreamController<NeutralPushEvent> _eventsController =
      StreamController<NeutralPushEvent>.broadcast();
  Stream<NeutralPushEvent> get events => _eventsController.stream;

  bool _initialized = false;
  bool _firebaseReady = false;
  bool _loggedIn = false;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onOpenedSub;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(jedaFirebaseBackgroundHandler);
      _firebaseReady = true;

      _onMessageSub = FirebaseMessaging.onMessage.listen((msg) {
        _emitRemoteMessage(msg, openedFromTap: false);
      });

      _onOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        _emitRemoteMessage(msg, openedFromTap: true);
      });

      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        _emitRemoteMessage(initial, openedFromTap: true);
      }
    } catch (e) {
      // Graceful fallback: Google Play Services missing or Firebase not configured in test env
      _firebaseReady = false;
      debugPrint('FCM init skipped (polling fallback active): $e');
    }
  }

  void _emitRemoteMessage(RemoteMessage msg, {required bool openedFromTap}) {
    final type = (msg.data['type'] ?? 'general').toString();
    // Ignore silent server heartbeat probes — zero UI noise for the user
    if (type == 'jeda_probe') return;
    final title = msg.notification?.title ?? 'Jeda';
    final body = msg.notification?.body ?? 'Ada pembaruan baru di Jeda.';
    _eventsController.add(
      NeutralPushEvent(
        type: type,
        title: title,
        body: body,
        data: Map<String, dynamic>.from(msg.data),
        openedFromTap: openedFromTap,
      ),
    );
  }

  /// Registers current device FCM token + heartbeat secret after login and subscribes to token refreshes.
  Future<void> registerDeviceIfLoggedIn({
    required ApiService api,
    required StorageService storage,
    NativeBridgeService? nativeBridge,
    String appVersion = '1.0.0',
  }) async {
    final isLogged = await api.isLoggedIn();
    _loggedIn = isLogged;
    if (!isLogged) return;

    await initialize();
    final deviceId = await storage.getOrCreateDeviceId();
    final bridge = nativeBridge ?? NativeBridgeService();

    String? token;
    if (_firebaseReady) {
      try {
        await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        // ignore: deprecated_member_use
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {}
    }

    try {
      if (_loggedIn) {
        final issuedSecret = await api.registerDevice(
          deviceId: deviceId,
          fcmToken: token,
          appVersion: appVersion,
        );
        await bridge.saveHeartbeatCredentials(
          deviceId: deviceId,
          deviceSecret: issuedSecret,
          apiBaseUrl: ApiConstants.baseUrl,
        );
      }

      if (_firebaseReady) {
        await _tokenRefreshSub?.cancel();
        // ignore: deprecated_member_use
        _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
          if (!_loggedIn || newToken.isEmpty) return;
          try {
            final issuedSecret = await api.registerDevice(
              deviceId: deviceId,
              fcmToken: newToken,
              appVersion: appVersion,
            );
            await bridge.saveHeartbeatCredentials(
              deviceId: deviceId,
              deviceSecret: issuedSecret,
              apiBaseUrl: ApiConstants.baseUrl,
            );
          } catch (_) {}
        });
      }
    } catch (_) {
      // Graceful fallback: polling & in-app notifications remain functional
    }
  }

  /// Stops sending token updates and cancels background heartbeat for the logged-out account.
  Future<void> onLogout() async {
    _loggedIn = false;
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    await NativeBridgeService().clearHeartbeatCredentials();
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    await _onMessageSub?.cancel();
    await _onOpenedSub?.cancel();
    await _eventsController.close();
  }
}
