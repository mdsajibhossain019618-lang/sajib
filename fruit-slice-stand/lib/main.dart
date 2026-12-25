// Fruit Slice Stand entry. Backend/AdMob TEST/push background-e start hoy.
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
  Backend.instance.init();
  Ads.instance.init();
  FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
  PushService.instance.init();
  runApp(const FruitSliceStandApp());
}

class FruitSliceStandApp extends StatelessWidget {
  const FruitSliceStandApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fruit Slice Stand',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFF19B8E6)),
      home: const GamePage(),
    );
  }
}
