import 'dart:math';

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:snake_escape/game.dart';
import 'package:snake_escape/main.dart';

void main() {
  test('levels unlimited: start 10 snakes, +1 each level, thinner+shorter',
      () {
    expect(specForLevel(1).snakeCount, 10);
    expect(specForLevel(2).snakeCount, 11);
    expect(specForLevel(3).snakeCount, 12);
    expect(specForLevel(10).snakeCount, 19);
    expect(specForLevel(50).snakeCount, 59);
    expect(specForLevel(100).snakeCount, 109);
    final l1 = specForLevel(1);
    final l50 = specForLevel(50);
    final l200 = specForLevel(200);
    // Thinner every level.
    expect(specForLevel(2).thickness, lessThan(l1.thickness));
    expect(l50.thickness, lessThan(l1.thickness));
    expect(l200.thickness, lessThan(l50.thickness));
    // Shorter at higher levels.
    expect(l50.maxLen, lessThan(l1.maxLen));
    expect(l200.maxLen, lessThanOrEqualTo(l50.maxLen));
    expect(l200.minLen, lessThan(l1.minLen));
    expect(l200.grid, greaterThan(l1.grid));
  });

  test('generated boards are tangled, heads outward, solvable', () {
    for (final level in [1, 2, 5, 10, 20, 30]) {
      for (var seed = 0; seed < 4; seed++) {
        final spec = specForLevel(level);
        final snakes = generateLevel(level, Random(seed * 31 + level));
        expect(snakes.length, spec.snakeCount,
            reason: 'full count level $level seed $seed');
        for (final s in snakes) {
          expect(s.cells.length, inInclusiveRange(spec.minLen, spec.maxLen),
              reason: 'length L$level');
        }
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
