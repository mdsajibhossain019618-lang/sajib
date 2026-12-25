// Backend event logging for the owner dashboard.
// Events go to the existing Firebase project (Firestore collection
// "prism_pop_events", tagged app=snake_escape so the one owner
// dashboard can control every app). If Firebase is unreachable or Firestore rules deny
// the write, events are queued on the phone and retried next launch, so
// no play data is lost and the game never blocks on the network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Backend {
  Backend._();
  static final Backend instance = Backend._();

  bool _ready = false;
  // Circuit breaker: after a failed write (offline), skip the network
  // for a while and queue locally instead of letting every event hang
  // on a timeout in the background during play.
  DateTime? _offlineUntil;
  bool _flushing = false;
  String _deviceId = 'unknown';
  SharedPreferences? _prefs;

  bool get ready => _ready;
  String get deviceId => _deviceId;

  // Initialise Firebase from the bundled config of the existing project.
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _deviceId = _prefs!.getString('device_id') ?? _newId();
    await _prefs!.setString('device_id', _deviceId);
    try {
      final raw = await rootBundle.loadString('assets/firebase_config.json');
      final cfg = jsonDecode(raw) as Map<String, dynamic>;
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: cfg['apiKey'] as String,
          appId: cfg['appId'] as String,
          messagingSenderId: cfg['messagingSenderId'] as String,
          projectId: cfg['projectId'] as String,
          storageBucket: cfg['storageBucket'] as String?,
        ),
      );
      _ready = true;
    } catch (_) {
      // Game must still run fully offline / without Firebase.
      _ready = false;
    }
    final first = _prefs!.getBool('installed_logged') ?? false;
    if (!first) {
      await _prefs!.setBool('installed_logged', true);
      await log('install');
    }
    await log('app_open');
    await _flushQueue();
  }

  String _newId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  // Log one dashboard event: install, app_open, game_start, game_end,
  // ad_banner, ad_interstitial, ad_rewarded, level_up.
  Future<void> log(String type, [Map<String, Object?> extra = const {}]) async {
    final event = <String, Object?>{
      'type': type,
      'deviceId': _deviceId,
      'platform': Platform.operatingSystem,
      'osVersion': Platform.operatingSystemVersion,
      'app': 'snake_escape',
      'appVersion': '1.0.1',
      'clientTime': DateTime.now().toUtc().toIso8601String(),
      ...extra,
    };
    final offline = _offlineUntil != null &&
        DateTime.now().isBefore(_offlineUntil!);
    if (_ready && !offline) {
      try {
        await FirebaseFirestore.instance
            .collection('prism_pop_events')
            .add({...event, 'serverTime': FieldValue.serverTimestamp()})
            .timeout(const Duration(seconds: 5));
        return;
      } catch (_) {
        _offlineUntil = DateTime.now().add(const Duration(seconds: 60));
        // Fall through to the offline queue below.
      }
    }
    final queue = _prefs?.getStringList('event_queue') ?? <String>[];
    queue.add(jsonEncode(event));
    // Keep the queue bounded so a long offline stretch cannot grow forever.
    if (queue.length > 500) queue.removeRange(0, queue.length - 500);
    await _prefs?.setStringList('event_queue', queue);
    // Try to flush in the background once the breaker window passes;
    // never awaited by gameplay.
    if (_ready && !_flushing) {
      unawaited(Future.delayed(const Duration(seconds: 65), _flushQueue));
    }
  }

  Future<void> _flushQueue() async {
    if (!_ready || _flushing) return;
    _flushing = true;
    try {
      await _flushQueueInner();
    } finally {
      _flushing = false;
    }
  }

  Future<void> _flushQueueInner() async {
    final queue = _prefs?.getStringList('event_queue') ?? <String>[];
    if (queue.isEmpty) return;
    final remaining = <String>[];
    for (final item in queue) {
      try {
        final event = jsonDecode(item) as Map<String, dynamic>;
        await FirebaseFirestore.instance
            .collection('prism_pop_events')
            .add({...event, 'serverTime': FieldValue.serverTimestamp()})
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        _offlineUntil = DateTime.now().add(const Duration(seconds: 60));
        remaining.add(item);
      }
    }
    await _prefs?.setStringList('event_queue', remaining);
  }
}
