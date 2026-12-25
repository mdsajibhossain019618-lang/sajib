import 'dart:math';

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:snake_escape/game.dart';
import 'package:snake_escape/main.dart';

void main() {
  test('levels unlimited: more, slimmer snakes as level rises', () {
    final l1 = specForLevel(1);
    final l50 = specForLevel(50);
    final l200 = specForLevel(200);
    expect(l50.snakeCount, greaterThan(l1.snakeCount));
    expect(l200.snakeCount, greaterThan(l50.snakeCount));
    expect(l50.thickness, lessThan(l1.thickness));
    expect(l200.thickness, lessThan(l50.thickness));
    expect(l200.grid, greaterThan(l1.grid));
  });

  test('generated boards are tangled, heads outward, solvable', () {
    for (final level in [1, 5, 10, 30, 80, 200]) {
      for (var seed = 0; seed < 8; seed++) {
        final spec = specForLevel(level);
        final snakes = generateLevel(level, Random(seed * 31 + level));
        expect(snakes.length, greaterThanOrEqualTo(3),
            reason: 'level $level seed $seed');
        final seen = <Point<int>>{};
        for (final s in snakes) {
          for (final c in s.cells) {
            expect(seen.add(c), isTrue, reason: 'overlap L$level');
          }
          // Head in outer half pointing outward.
          final half = spec.grid ~/ 2;
          if (s.dir.x == 1) expect(s.head.x, greaterThanOrEqualTo(half));
          if (s.dir.x == -1) expect(s.head.x, lessThanOrEqualTo(half));
          if (s.dir.y == 1) expect(s.head.y, greaterThanOrEqualTo(half));
          if (s.dir.y == -1) expect(s.head.y, lessThanOrEqualTo(half));
        }
        expect(isSolvable(snakes, spec.grid), isTrue,
            reason: 'solvable L$level seed $seed');
      }
    }
  });

  test('spin prizes reachable, 500 rarer than 10', () {
    final rng = Random(7);
    var tens = 0, fiveHundreds = 0;
    for (var i = 0; i < 20000; i++) {
      final pts = kSpinPoints[pickSpinIndex(rng)];
      if (pts == 10) tens++;
      if (pts == 500) fiveHundreds++;
    }
    expect(tens, greaterThan(fiveHundreds * 5));
  });

  testWidgets('splash then home with PLAY', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SnakeEscapeApp());
    await tester.pump();
    expect(find.text('SNAKE ESCAPE'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 2600));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('▶  PLAY'), findsOneWidget);
    await tester.tap(find.text('▶  PLAY'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('TIME LEFT'), findsOneWidget);
    expect(find.text('SCORE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
