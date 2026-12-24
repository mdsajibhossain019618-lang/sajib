// Prism Pop entry point. Backend (Firebase) and AdMob test ads start in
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
  runApp(const PrismPopApp());
}

class PrismPopApp extends StatelessWidget {
  const PrismPopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Prism Pop',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF241B57),
      ),
      home: const GamePage(),
    );
  }
}
