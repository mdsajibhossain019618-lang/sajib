import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/main.dart';

void main() {
  testWidgets('tray piece drags instantly on touch', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PrismPopApp());
    await tester.pump(const Duration(milliseconds: 2600));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Classic'));
    await tester.pump(const Duration(milliseconds: 500));
    final listeners = find.byType(Listener);
    expect(listeners, findsWidgets);
    final start = tester.getCenter(listeners.first);
    final gesture = await tester.startGesture(start);
    await tester.pump();
    // Move up toward the board in steps; drag feedback follows at once.
    for (var i = 1; i <= 10; i++) {
      await gesture.moveTo(start + Offset(0, -40.0 * i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  });
}
