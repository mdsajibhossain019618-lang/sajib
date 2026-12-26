import 'dart:math';

import 'package:coral_castle_match/coral.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('levels 1-120 generate playable boards', () {
    for (var level = 1; level <= 120; level++) {
      final cfg = levelConfig(level);
      expect(cfg.moves, greaterThan(0));
      expect(cfg.target, greaterThan(0));
      for (var seed = 0; seed < 5; seed++) {
        final board = generateBoard(cfg.colors, Random(level * 100 + seed));
        expect(board.length, kCols * kRows);
        expect(board.every((v) => v >= 0 && v < cfg.colors), isTrue);
        expect(hasMove(board), isTrue);
        expect(largestGroup(board).length, greaterThanOrEqualTo(4));
      }
    }
  });

  test('clearing a group refills, keeps size and a move', () {
    final rng = Random(41);
    var board = generateBoard(5, rng);
    for (var move = 0; move < 60; move++) {
      final group = largestGroup(board);
      expect(group.length, greaterThanOrEqualTo(3));
      expect(groupScore(group.length), group.length * group.length * 10);
      board = clearAndRefill(board, group, 5, rng);
      expect(board.length, kCols * kRows);
      expect(hasMove(board), isTrue);
    }
  });

  test('group detection is connected same-colour only', () {
    final board = List<int>.filled(kCols * kRows, 1);
    board[0] = board[1] = board[kCols] = 0;
    board[2] = 2;
    expect(groupAt(board, 0), {0, 1, kCols});
  });

  test('shuffle keeps tiles and guarantees a move; stars scale', () {
    final rng = Random(9);
    final board = generateBoard(6, rng);
    final shuffled = shuffledBoard(board, rng);
    expect(shuffled.length, board.length);
    expect(hasMove(shuffled), isTrue);
    expect(starsFor(1000, 1000), 1);
    expect(starsFor(1300, 1000), 2);
    expect(starsFor(1700, 1000), 3);
  });

  test('greedy play can reach early level targets', () {
    for (final level in [1, 2, 3, 5, 10]) {
      final cfg = levelConfig(level);
      var wins = 0;
      for (var seed = 0; seed < 20; seed++) {
        final rng = Random(seed * 31 + level);
        var board = generateBoard(cfg.colors, rng);
        var score = 0;
        for (var m = 0; m < cfg.moves && score < cfg.target; m++) {
          final group = largestGroup(board);
          score += groupScore(group.length);
          board = clearAndRefill(board, group, cfg.colors, rng);
        }
        if (score >= cfg.target) wins++;
      }
      expect(wins, greaterThanOrEqualTo(15),
          reason: 'level $level greedy wins $wins/20');
    }
  });
}
