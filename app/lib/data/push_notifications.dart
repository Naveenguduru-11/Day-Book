import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Optional FCM bridge. The base app uses local reminders and does not need
/// Firebase credentials. Register onToken with your trusted backend if enabling
/// remote notifications; never put a Firebase service-account key in the app.
class PushNotifications {
  StreamSubscription<RemoteMessage>? _foreground;
  StreamSubscription<RemoteMessage>? _opened;
  StreamSubscription<String>? _tokens;

  Future<void> initialize({required FirebaseOptions options,
      required Future<void> Function(String token) onToken,
      required void Function(String? taskId) onOpen,
      required void Function() onRefresh,
      String? webVapidKey}) async {
    if (!kIsWeb && ![TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS]
        .contains(defaultTargetPlatform)) return;
    await Firebase.initializeApp(options: options);
    final messaging = FirebaseMessaging.instance;
    final permission = await messaging.requestPermission();
    if (permission.authorizationStatus == AuthorizationStatus.denied) return;
    final token = await messaging.getToken(vapidKey: webVapidKey);
    if (token != null) await onToken(token);
    _tokens = messaging.onTokenRefresh.listen((token) => unawaited(onToken(token)));
    _foreground = FirebaseMessaging.onMessage.listen((_) => onRefresh());
    _opened = FirebaseMessaging.onMessageOpenedApp.listen((message) =>
      onOpen(message.data['taskId'] as String?));
    final initial = await messaging.getInitialMessage();
    if (initial != null) onOpen(initial.data['taskId'] as String?);
  }
  Future<void> dispose() async {
    await _foreground?.cancel(); await _opened?.cancel(); await _tokens?.cancel();
  }
}
