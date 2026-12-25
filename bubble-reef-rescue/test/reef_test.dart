import 'dart:math';

import 'package:bubble_reef_rescue/reef.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('level scaling: colours/target up, unlimited levels', () {
    expect(specForLevel(1).colors, 3);
    expect(specForLevel(4).colors, 4);
    expect(specForLevel(7).colors, 5);
    expect(specForLevel(10).colors, 6);
    expect(specForLevel(500).colors, 6);
    expect(specForLevel(1).target, 3);
    expect(specForLevel(3).target, 4);
    expect(specForLevel(500).target, 12);
    for (var level = 1; level <= 200; level++) {
      final spec = specForLevel(level);
      expect(spec.moves, greaterThan(spec.target));
      expect(spec.seconds, greaterThan(0));
      if (level > 1) {
        expect(
            spec.colors, greaterThanOrEqualTo(specForLevel(level - 1).colors));
        expect(
            spec.target, greaterThanOrEqualTo(specForLevel(level - 1).target));
      }
    }
  });

  test('generated boards are full, playable, friends = target', () {
    for (var level = 1; level <= 60; level++) {
      final board = generateBoard(level, Random(level * 7));
      expect(board.bubbles.length, kCols * kRows);
      final cells = board.bubbles.map((b) => '${b.row},${b.col}').toSet();
      expect(cells.length, kCols * kRows);
      expect(board.hasMove, isTrue, reason: 'level $level dead board');
      expect(board.friendReachable, isTrue, reason: 'level $level');
      expect(board.friendsOnBoard, specForLevel(level).target);
      for (final b in board.bubbles) {
        expect(b.color, inInclusiveRange(0, board.colors - 1));
      }
    }
  });

  test('cluster detection is connected same-colour only', () {
    final board = generateBoard(1, Random(3));
    // Paint a known L shape of colour 0, surround with colour 1.
    for (final b in board.bubbles) {
      b.color = 1;
      b.friend = kFriendNone;
    }
    for (final (r, c) in [(9, 0), (9, 1), (9, 2), (8, 2)]) {
      board.at(r, c).color = 0;
    }
    board.at(0, 7).color = 0; // isolated, not connected
    final cluster = board.clusterOf(board.at(9, 0));
    expect(cluster.length, 4);
    expect(cluster.any((b) => b.row == 0), isFalse);
    expect(board.clusterOf(board.at(0, 7)).length, 1);
  });

  test('pop applies gravity, refills, frees trapped friends', () {
    final board = generateBoard(1, Random(5));
    for (final b in board.bubbles) {
      b.color = (b.row + b.col) % 3;
      b.friend = kFriendNone;
    }
    // Bottom-left triple with a trapped fish.
    for (var c = 0; c < 3; c++) {
      board.at(9, c).color = 0;
    }
    board.at(9, 1).friend = kFriendFish;
    final aboveBefore = board.at(8, 0).id;
    final cluster = board.clusterOf(board.at(9, 0));
    expect(cluster.length, greaterThanOrEqualTo(3));
    final freed = board.popAndRefill(cluster);
    expect(freed, 1);
    expect(board.bubbles.length, kCols * kRows);
    final cells = board.bubbles.map((b) => '${b.row},${b.col}').toSet();
    expect(cells.length, kCols * kRows);
    // The bubble that was above the popped cell sank to the bottom
    // of its column (gravity), unless it was part of the cluster.
    if (!cluster.any((b) => b.id == aboveBefore)) {
      final moved = board.bubbles.firstWhere((b) => b.id == aboveBefore);
      expect(moved.row, kRows - 1);
      expect(moved.col, 0);
    }
    expect(board.hasMove, isTrue);
  });

  test('dead board is reshuffled back to playable', () {
    final board = generateBoard(10, Random(9));
    // Checkerboard: no connected same-colour pair at all.
    for (final b in board.bubbles) {
      b.color = (b.row + b.col) % 2;
    }
    expect(board.hasMove, isFalse);
    final changed = board.ensurePlayable();
    expect(changed, isTrue);
    expect(board.hasMove, isTrue);
    expect(board.friendReachable, isTrue);
  });

  test('simulated play stays playable until target freed', () {
    for (var level in [1, 5, 12, 30]) {
      final rng = Random(level);
      final board = generateBoard(level, rng);
      final spec = specForLevel(level);
      var freed = 0;
      var moves = 0;
      while (freed < spec.target && moves < 300) {
        final cluster = board.bestCluster();
        expect(cluster, isNotNull, reason: 'level $level dead at $moves');
        freed += board.popAndRefill(cluster!);
        moves++;
        expect(board.bubbles.length, kCols * kRows);
      }
      expect(freed, greaterThanOrEqualTo(spec.target),
          reason: 'level $level not cleared in 300 hint moves');
    }
  });

  test('bomb area and rainbow colour selection', () {
    final board = generateBoard(1, Random(2));
    expect(board.bombArea(board.at(5, 4)).length, 9);
    expect(board.bombArea(board.at(0, 0)).length, 4);
    expect(board.bombArea(board.at(9, 7)).length, 4);
    final rainbow = board.allOfColor(0);
    expect(rainbow.every((b) => b.color == 0), isTrue);
    expect(rainbow, isNotEmpty);
  });

  test('cluster score grows with size and combo', () {
    expect(clusterScore(3, 1), 30);
    expect(clusterScore(5, 1), greaterThan(clusterScore(3, 1)));
    expect(clusterScore(3, 5), clusterScore(3, 1) * 5);
    expect(clusterScore(0, 3), 0);
  });
}
