// Chocolate Factory Sort entry point. The game UI starts FIRST; Firebase,
// AdMob TEST ads and push start in the background afterwards, each
// fully guarded, so an init failure (offline, no Play Services,
// audio/ads error) can never stop the app from opening.
import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ads.dart';
import 'backend.dart';
import 'game.dart';
import 'push.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  runApp(const ChocolateFactorySortApp());
  unawaited(_startServices());
}

Future<void> _startServices() async {
  try {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  } catch (_) {}
  try {
    unawaited(Backend.instance.init().catchError((_) {}));
  } catch (_) {}
  try {
    unawaited(Ads.instance.init().catchError((_) {}));
  } catch (_) {}
  try {
    FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
  } catch (_) {}
  try {
    unawaited(PushService.instance.init().catchError((_) {}));
  } catch (_) {}
}

class ChocolateFactorySortApp extends StatelessWidget {
  const ChocolateFactorySortApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chocolate Factory Sort',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF2A1408),
      ),
      home: const GamePage(),
    );
  }
}
