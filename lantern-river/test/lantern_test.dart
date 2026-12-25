import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lantern_river/lantern.dart';

/// Play a level greedily: always tap a random correct front lantern and
/// let it arrive. Returns true when the level is fully sorted
/// without ever getting stuck (no NEXT front lantern) or losing hearts.
bool simulate(LanternGame game, Random rng) {
  var guard = 0;
  while (!game.isWon && guard++ < 500) {
    final correct = game.correctLanes();
    if (correct.isEmpty) return false; // stuck: not solvable
    final lane = correct[rng.nextInt(correct.length)];
    if (game.tap(lane, 0) != TapOutcome.correct) return false;
    game.arrive(now: DateTime(2026).add(Duration(seconds: guard)));
  }
  return game.isWon && game.hearts == 3;
}

void main() {
  test('guaranteed solvable: simulation levels 1-150, several seeds', () {
    for (var level = 1; level <= 150; level++) {
      for (var seed = 0; seed < 4; seed++) {
        final game = buildLevel(level, rng: Random(level * 100 + seed));
        expect(game.lanes.length, game.spec.lanes);
        final totalInLanes =
            game.lanes.fold(0, (sum, lane) => sum + lane.length);
        expect(totalInLanes, game.spec.lanterns,
            reason: 'level $level seed $seed lantern count');
        expect(simulate(game, Random(seed * 7 + level)), isTrue,
            reason: 'level $level seed $seed must be solvable');
        expect(game.sorted, game.totalLanterns);
        expect(game.progress, 1);
      }
    }
  });

  test('correct / wrong / blocked taps and hearts', () {
    final game = buildLevel(5, rng: Random(42));
    // Blocked: second lantern in a lane with depth > 1.
    final deepLane = game.lanes.indexWhere((lane) => lane.length > 1);
    expect(deepLane, greaterThanOrEqualTo(0));
    expect(game.tap(deepLane, 1), TapOutcome.blocked);
    expect(game.hearts, 2);
    // Wrong colour front lantern (if one exists on this board).
    final wrongLane = game.lanes
        .indexWhere((lane) => lane.isNotEmpty && lane.first != game.nextColor);
    if (wrongLane >= 0) {
      expect(game.tap(wrongLane, 0), TapOutcome.wrongColor);
      expect(game.hearts, 1);
    }
    // Correct front lantern leaves the lane, score waits for arrival.
    final lane = game.correctLanes().first;
    final depthBefore = game.lanes[lane].length;
    final scoreBefore = game.score;
    expect(game.tap(lane, 0), TapOutcome.correct);
    expect(game.lanes[lane].length, depthBefore - 1);
    expect(game.score, scoreBefore, reason: 'no score before arrival');
    expect(game.inFlight, 1);
    final points = game.arrive();
    expect(points, greaterThan(0));
    expect(game.score, scoreBefore + points);
    // Ignored taps cost nothing.
    expect(game.tap(99, 0), TapOutcome.ignored);
    expect(game.tap(lane, 99), TapOutcome.ignored);
  });

  test('combo rises on quick arrivals, caps x5, resets when slow/wrong', () {
    final game = buildLevel(12, rng: Random(3));
    final t0 = DateTime(2026);
    var at = t0;
    for (var i = 0; i < 7; i++) {
      final lane = game.correctLanes().first;
      expect(game.tap(lane, 0), TapOutcome.correct);
      final points = game.arrive(now: at);
      expect(points, 100 * min(5, i + 1));
      at = at.add(const Duration(seconds: 1));
    }
    expect(game.combo, 5);
    expect(game.bestCombo, 5);
    // Slow arrival resets to x1.
    var lane = game.correctLanes().first;
    game.tap(lane, 0);
    expect(game.arrive(now: at.add(const Duration(seconds: 30))), 100);
    expect(game.combo, 1);
    // Wrong tap resets combo and costs a heart.
    lane = game.correctLanes().first;
    game.tap(lane, 0);
    game.arrive(now: at.add(const Duration(seconds: 31)));
    expect(game.combo, 2);
    final deepLane = game.lanes.indexWhere((l) => l.length > 1);
    if (deepLane >= 0) {
      game.tap(deepLane, 1);
      expect(game.combo, 0);
    }
  });

  test('level scaling: more lanterns/colours/lanes, tighter time', () {
    final l1 = levelSpec(1);
    expect(l1.lanes, 3);
    expect(l1.colors, 3);
    expect(l1.lanterns, 9);
    var prev = l1;
    for (var level = 2; level <= 200; level++) {
      final spec = levelSpec(level);
      expect(spec.lanterns, greaterThanOrEqualTo(prev.lanterns));
      expect(spec.colors, greaterThanOrEqualTo(prev.colors));
      expect(spec.lanes, greaterThanOrEqualTo(prev.lanes));
      // Time per lantern never gets more generous.
      expect(spec.seconds / spec.lanterns,
          lessThanOrEqualTo(prev.seconds / prev.lanterns + 0.35));
      prev = spec;
    }
    final late = levelSpec(100);
    expect(late.lanes, 5);
    expect(late.colors, 6);
    expect(late.lanterns, 36);
    expect(late.seconds / late.lanterns, lessThan(l1.seconds / l1.lanterns));
  });

  test('power-ups: hint, extra dock, shuffle keep level solvable', () {
    final game = buildLevel(15, rng: Random(9));
    final hint = game.hintLane();
    expect(hint, greaterThanOrEqualTo(0));
    expect(game.lanes[hint].first, game.nextColor);

    final lanesBefore = game.lanes.length;
    final carsBefore = game.lanes.fold(0, (s, l) => s + l.length);
    game.extraDock();
    expect(game.lanes.length, lanesBefore + 1);
    expect(game.lanes.fold(0, (s, l) => s + l.length), carsBefore);

    // Sort a few, then shuffle mid-level: still solvable.
    for (var i = 0; i < 5; i++) {
      game.tap(game.correctLanes().first, 0);
      game.arrive();
    }
    game.shuffle(Random(5));
    expect(game.lanes.fold(0, (s, l) => s + l.length),
        game.totalLanterns - game.sorted);
    expect(simulate(game, Random(1)), isTrue);

    game.addTime(20);
    expect(game.secondsLeft, greaterThan(20));
  });

  test('timer, lose, second chance once, win stars/coins', () {
    final game = buildLevel(1, rng: Random(2));
    game.secondsLeft = 2;
    expect(game.tick(), isFalse);
    expect(game.tick(), isTrue);
    expect(game.isLost, isTrue);
    expect(game.secondChance(), isTrue);
    expect(game.hearts, greaterThanOrEqualTo(2));
    expect(game.secondsLeft, greaterThanOrEqualTo(30));
    expect(game.isLost, isFalse);
    expect(game.secondChance(), isFalse, reason: 'only once per level');
    expect(simulate(game, Random(4)), isTrue);
    expect(game.stars, inInclusiveRange(1, 3));
    expect(game.coinsEarned, greaterThan(0));
  });
}
