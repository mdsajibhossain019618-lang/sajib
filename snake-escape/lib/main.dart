// Snake Escape entry point. Firebase backend + AdMob test ads start in
// the background; the game never waits on the network.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ads.dart';
import 'backend.dart';
import 'game.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  Backend.instance.init();
  Ads.instance.init();
  runApp(const SnakeEscapeApp());
}

class SnakeEscapeApp extends StatelessWidget {
  const SnakeEscapeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Snake Escape',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF07331F),
      ),
      home: const GamePage(),
    );
  }
}
