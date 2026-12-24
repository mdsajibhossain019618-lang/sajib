// Spin wheel: weighted pick stays in range, wheel stops on the prize.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/game.dart';

void main() {
  test('pickSpinIndex always returns a valid segment', () {
    final rng = Random(42);
    final seen = <int>{};
    for (var i = 0; i < 5000; i++) {
      final idx = pickSpinIndex(rng);
      expect(idx, inInclusiveRange(0, kSpinPoints.length - 1));
      seen.add(idx);
    }
    expect(seen.length, kSpinPoints.length); // every prize is reachable
  });

  test('500-point segment is much rarer than 10-point', () {
    final rng = Random(7);
    var tens = 0, fiveHundreds = 0;
    for (var i = 0; i < 20000; i++) {
      final pts = kSpinPoints[pickSpinIndex(rng)];
      if (pts == 10) tens++;
      if (pts == 500) fiveHundreds++;
    }
    expect(tens, greaterThan(fiveHundreds * 5));
  });

  test('spinTargetTurns lands the chosen segment under the pointer', () {
    for (var index = 0; index < kSpinPoints.length; index++) {
      for (final current in [0.0, 5.4375, 11.9, 23.0625]) {
        final target = spinTargetTurns(current, index);
        expect(target, greaterThan(current + 3)); // several full turns
        // Segment centre fraction + rotation fraction == full turn.
        final centre = (index + 0.5) / kSpinPoints.length;
        final landed = (centre + target) % 1;
        expect(landed, closeTo(0, 1e-9));
      }
    }
  });
}
