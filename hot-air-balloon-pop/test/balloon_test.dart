import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hot_air_balloon_pop/balloon.dart';

void main() {
  test('levels 1-200 scale gently and stay winnable on paper', () {
    for (var level = 1; level <= 200; level++) {
      final spec = LevelSpec.forLevel(level);
      expect(spec.colors, inInclusiveRange(2, 6));
      expect(spec.targetColor, inInclusiveRange(0, spec.colors - 1));
      expect(spec.target, inInclusiveRange(6, 30));
      expect(spec.seconds, inInclusiveRange(40, 90));
      expect(spec.speed, lessThanOrEqualTo(2.2));
      // Expected target spawns inside the clock must exceed the goal
      // with margin (45% share, minus golden/storm rolls).
      final spawns = spec.seconds / spec.spawnEvery;
      final expectedTarget = spawns * 0.97 * (1 - spec.stormChance) * 0.45;
      expect(expectedTarget, greaterThan(spec.target * 1.15),
          reason: 'level $level must be comfortably winnable');
    }
  });

  test('spawn picker honours target share, storm only from level 3', () {
    final rng = Random(42);
    final early = LevelSpec.forLevel(1);
    var target = 0;
    for (var i = 0; i < 4000; i++) {
      final c = pickSpawnColor(early, rng);
      expect(c, isNot(kStorm));
      if (c == early.targetColor) target++;
    }
    expect(target / 4000, greaterThan(0.36));

    final late = LevelSpec.forLevel(30);
    var storms = 0;
    var goldens = 0;
    for (var i = 0; i < 4000; i++) {
      final c = pickSpawnColor(late, rng);
      if (c == kStorm) storms++;
      if (c == kGolden) goldens++;
      if (c < kStorm) expect(c, lessThan(late.colors));
    }
    expect(storms, greaterThan(0));
    expect(storms / 4000, lessThan(0.22));
    expect(goldens / 4000, lessThan(0.06));
  });

  test('scoring, stars and coins', () {
    expect(popScore(kGolden, 0, 0), 50);
    expect(popScore(0, 1, 0), 12);
    expect(popScore(1, 5, 0), 2);
    expect(starsForWin(30, 60), 3);
    expect(starsForWin(12, 60), 2);
    expect(starsForWin(3, 60), 1);
    expect(coinsForWin(1, 3), 26);
  });
}
