// Ink Brush Stroke entry point. Backend (Firebase), AdMob TEST ads and
// push start in the background; the game never waits on the network.
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ads.dart';
import 'backend.dart';
import 'game.dart';
import 'push.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Guarded background init: UI opens first; Firebase/AdMob/push
  // failing (offline etc.) must never crash the launch.
  try {
    Backend.instance.init().catchError((_) {});
  } catch (_) {}
  try {
    Ads.instance.init().catchError((_) {});
  } catch (_) {}
  try {
    FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
    PushService.instance.init().catchError((_) {});
  } catch (_) {}
  runApp(const InkBrushStrokeApp());
}

class InkBrushStrokeApp extends StatelessWidget {
  const InkBrushStrokeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ink Brush Stroke',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF7F0DC),
      ),
      home: const GamePage(),
    );
  }
}
