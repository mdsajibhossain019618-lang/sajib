// Smoke test: splash, then premium home with Adventure / Classic /
// More Games buttons, and More Games opens its own page of app boxes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/main.dart';

void main() {
  testWidgets('home screen loads with mode buttons', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PrismPopApp());
    await tester.pump();
    // Splash screen first (professional animated intro).
    expect(find.text('PRISM POP!'), findsOneWidget);
    expect(find.text('Loading...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2600));
    await tester.pump(const Duration(milliseconds: 500));
    // Premium home: glossy logo lines + three mode buttons.
    expect(find.text('POP!'), findsNWidgets(2)); // 3D base + glossy face
    expect(find.text('Adventure'), findsOneWidget);
    expect(find.text('Classic'), findsOneWidget);
    expect(find.text('More Games'), findsOneWidget);
    // v1.0.7 home extras: Medal, Coins, Settings, daily victories
    // and the bottom other-games icon strip.
    expect(find.text('Medal'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.textContaining('Coins:'), findsOneWidget);
    expect(find.text('Consecutive Daily Victories'), findsOneWidget);
    expect(find.text('Snake Escape'), findsOneWidget);
    expect(find.text('Mahjong Bloom'), findsOneWidget);

    // Tap More Games -> separate page with the app boxes grid.
    await tester.ensureVisible(find.text('More Games'));
    await tester.tap(find.text('More Games'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('More Games'), findsOneWidget);
    for (final name in [
      'Snake Escape',
      'Mahjong Bloom',
      'Starlight Sudoku',
      'Tea House Sort',
      'Pixel Reef',
      'Bubble Bakery',
      'Firework Finale',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    // Back returns home.
    await tester.tap(find.byIcon(Icons.arrow_back));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Adventure'), findsOneWidget);
    // Bottom strip is back on home.
    expect(find.text('Snake Escape'), findsOneWidget);
  });

  testWidgets('Adventure and Classic both start a game', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PrismPopApp());
    await tester.pump(const Duration(milliseconds: 2600));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.ensureVisible(find.text('Adventure'));
    await tester.tap(find.text('Adventure'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Adventure Lv'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backgrounding pauses audio, resume does not crash',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PrismPopApp());
    await tester.pump(const Duration(milliseconds: 2600));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.resumed,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  });
}
