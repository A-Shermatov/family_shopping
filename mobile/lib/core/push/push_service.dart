import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../providers.dart';
import 'shade.dart';

/// What to open when the user taps a notification.
class PushTarget {
  const PushTarget({required this.type, this.circleId});

  final String type;
  final int? circleId;

  static PushTarget fromData(Map<String, dynamic> data) =>
      PushTarget(type: data['type']?.toString() ?? '', circleId: int.tryParse(data['circle_id']?.toString() ?? ''));
}

/// Firebase Cloud Messaging: permission, token registration on the API,
/// in-app banners in the foreground and navigation when a push is tapped.
///
/// If Firebase is not configured for the build (no google-services.json /
/// GoogleService-Info.plist), everything here quietly does nothing.
class PushService {
  PushService(this._client);

  final ApiClient Function() _client;
  ApiClient get _api => _client();
  bool _available = false;
  String? _token;
  StreamSubscription<String>? _tokenSub;

  /// Taps on notifications; the router listens and navigates.
  final taps = StreamController<PushTarget>.broadcast();

  /// A push arrived while the app is open: data probably changed, sync now.
  final foreground = StreamController<void>.broadcast();

  static Future<bool> initFirebase() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_backgroundHandler);
      return true;
    } catch (e) {
      debugPrint('Firebase is not configured, push notifications are off: $e');
      return false;
    }
  }

  Future<void> start({required bool firebaseReady}) async {
    _available = firebaseReady;
    if (!_available) return;
    final messaging = FirebaseMessaging.instance;

    FirebaseMessaging.onMessage.listen((message) {
      // The list was looked at on another phone: take its notifications away here too.
      if (_dismiss(message)) return;
      foreground.add(null);
      // New items while the app is open: the list itself updates, a banner would only repeat it.
      if (message.data['type'] == 'items_added') return;
      final n = message.notification;
      if (n != null) showMessage([n.title, n.body].whereType<String>().join(': '));
    });
    FirebaseMessaging.onMessageOpenedApp.listen((m) => taps.add(PushTarget.fromData(m.data)));
    final initial = await messaging.getInitialMessage();
    if (initial != null) {
      // Let the router finish its first build before navigating.
      Future<void>.delayed(const Duration(milliseconds: 600), () => taps.add(PushTarget.fromData(initial.data)));
    }
  }

  /// Call after login: asks for permission and registers this phone's token for the account.
  Future<void> registerDevice() async {
    if (!_available) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      _token = await messaging.getToken();
      if (_token != null) await _send(_token!);
      await _tokenSub?.cancel();
      _tokenSub = messaging.onTokenRefresh.listen((token) {
        _token = token;
        _send(token);
      });
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  Future<void> _send(String token) async {
    try {
      await _api.post<Map<String, dynamic>>('/me/devices', {'token': token, 'platform': Platform.isIOS ? 'ios' : 'android'});
    } catch (e) {
      debugPrint('Could not register push token: $e');
    }
  }

  /// Call before logout so this phone stops getting the account's pushes.
  Future<void> unregisterDevice() async {
    await _tokenSub?.cancel();
    _tokenSub = null;
    final token = _token;
    if (!_available || token == null) return;
    try {
      await _api.post<Map<String, dynamic>>('/me/devices/unregister', {'token': token});
    } catch (_) {
      // The server drops dead tokens by itself.
    }
  }
}

/// A silent «dismiss» push: the shared list of that circle was seen on one of my phones.
bool _dismiss(RemoteMessage message) {
  if (message.data['type'] != 'dismiss') return false;
  final circleId = int.tryParse(message.data['circle_id']?.toString() ?? '');
  if (circleId != null) unawaited(clearCircleNotifications(circleId));
  return true;
}

@pragma('vm:entry-point')
Future<void> _backgroundHandler(RemoteMessage message) async {
  // Notification messages are shown by the system. Silent «dismiss» ones arrive here
  // while the app is closed; this isolate needs the plugins registered first.
  if (message.data['type'] != 'dismiss') return;
  DartPluginRegistrant.ensureInitialized();
  final circleId = int.tryParse(message.data['circle_id']?.toString() ?? '');
  if (circleId != null) await clearCircleNotifications(circleId);
}

final firebaseReadyProvider = Provider<bool>((ref) => false);

final pushServiceProvider = Provider<PushService>((ref) {
  final service = PushService(() => ref.read(apiClientProvider));
  service.start(firebaseReady: ref.watch(firebaseReadyProvider));
  ref.onDispose(service.taps.close);
  return service;
});
