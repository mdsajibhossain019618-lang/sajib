// Farm Harvest Sort entry point. Backend (Firebase), AdMob TEST ads and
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
  Backend.instance.init();
  Ads.instance.init();
  FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
  PushService.instance.init();
  runApp(const FarmHarvestSortApp());
}

class FarmHarvestSortApp extends StatelessWidget {
  const FarmHarvestSortApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Farm Harvest Sort',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF12082E),
      ),
      home: const GamePage(),
    );
  }
}
