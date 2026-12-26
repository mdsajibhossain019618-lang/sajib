// Push notifications (FCM) for owner-dashboard re-engagement.
//
// What the app does:
//  - asks notification permission (Android 13+),
//  - gets the FCM token and stores it with the anonymous device id
//    and app tag: a `push_token` event in prism_pop_events (the
//    collection the dashboard already reads) plus a per-user doc in
//    prism_pop_users with best score / level, so the dashboard can
//    pick selected users or all users and personalise the message,
//  - refreshes the token whenever FCM rotates it,
//  - shows foreground messages as an in-app toast (background /
//    killed-state notification messages are shown by Android itself).
//
// What the app does NOT do: send pushes. Sending needs a trusted
// backend (Cloud Function / server with FCM credentials) behind the
// dashboard; the FCM server key must never ship inside the app.
import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'backend.dart';

/// Background/killed-state handler. Notification payloads are
/// displayed by Android automatically; nothing else to do here.
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage message) async {}

/// Toast text for a foreground push: "Title — body", with fallbacks
/// to the data payload the dashboard may send instead.
String pushToastText({
  String? title,
  String? body,
  Map<String, dynamic> data = const {},
}) {
  final t = (title ?? data['title'] as String? ?? 'Chocolate Factory Sort!').trim();
  final b = (body ?? data['body'] as String? ?? '').trim();
  return b.isEmpty ? t : '$t — $b';
}

class PushService {
  PushService._();
  static final PushService instance = PushService._();

  /// Latest foreground message, for the game screen to toast.
  final ValueNotifier<RemoteMessage?> foregroundMessage = ValueNotifier(null);

  String? _token;
  bool _started = false;
  // Last known player detail, attached to the user doc so the
  // dashboard can target by score/level.
  Map<String, Object?> _profile = const {};

  String? get token => _token;

  /// Start push setup in the background; never blocks gameplay and
  /// never throws (offline / no Play Services = game still fine).
  Future<void> init() async {
    if (_started) return;
    _started = true;
    try {
      // Backend initialises Firebase from the bundled config; wait
      // briefly for it, else fall back to the google-services app.
      for (var i = 0; i < 20 && !Backend.instance.ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      FirebaseMessaging.onMessage.listen((message) {
        foregroundMessage.value = message;
        Backend.instance.log('push_received', {
          'title': message.notification?.title ?? message.data['title'],
        });
      });
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        Backend.instance.log('push_open', {
          'title': message.notification?.title ?? message.data['title'],
        });
      });
      messaging.onTokenRefresh.listen(_saveToken);
      final token = await messaging.getToken();
      if (token != null) await _saveToken(token);
    } catch (_) {
      // Push is optional; the game must run without it.
    }
  }

  /// Update the player detail (best score, level, mode) stored with
  /// the token, e.g. after prefs load and at game end.
  Future<void> updateProfile(Map<String, Object?> profile) async {
    _profile = {..._profile, ...profile};
    if (_token != null) await _writeUserDoc(_token!);
  }

  Future<void> _saveToken(String token) async {
    _token = token;
    // Event in the collection the dashboard already reads (works
    // with the existing Firestore rules), tagged with the app.
    await Backend.instance.log('push_token', {
      'fcmToken': token,
      ..._profile,
    });
    await _writeUserDoc(token);
  }

  // Per-user doc for dashboard targeting. If Firestore rules do not
  // allow prism_pop_users yet this fails quietly and the push_token
  // event above remains the source of truth.
  Future<void> _writeUserDoc(String token) async {
    try {
      await FirebaseFirestore.instance
          .collection('prism_pop_users')
          .doc(Backend.instance.deviceId)
          .set({
        'app': 'chocolate_factory_sort',
        'appVersion': '1.0.0',
        'deviceId': Backend.instance.deviceId,
        'fcmToken': token,
        'platform': Platform.operatingSystem,
        'updatedAt': FieldValue.serverTimestamp(),
        ..._profile,
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
}
