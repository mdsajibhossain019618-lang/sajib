import 'dart:math';

import 'package:clockwork_keys/clockwork.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('levels 1-200 generated boards are solvable and not pre-solved', () {
    for (var level = 1; level <= 200; level++) {
      final board = ClockBoard.generate(level, Random(level * 31 + 7));
      expect(board.solved, isFalse, reason: 'level $level pre-solved');
      expect(board.path.length, greaterThanOrEqualTo(board.cols));
      // Apply the solution rotations: flow must reach the lock.
      for (final tile in board.tiles) {
        tile.rotation = tile.solutionRotation;
      }
      expect(board.solved, isTrue, reason: 'level $level unsolvable');
      expect(board.flow().containsAll(board.path), isTrue);
    }
  });

  test('scramble leaves at least two path tiles wrong', () {
    for (var level = 1; level <= 60; level++) {
      final board = ClockBoard.generate(level, Random(level * 17));
      final wrong =
          board.path.where((i) => !board.tiles[i].isCorrect).length;
      expect(wrong, greaterThanOrEqualTo(2), reason: 'level $level');
    }
  });

  test('hint tile is a wrong, rotatable path tile', () {
    final board = ClockBoard.generate(9, Random(42));
    final hint = board.hintTile();
    expect(hint, isNotNull);
    expect(board.tiles[hint!].onPath, isTrue);
    expect(board.tiles[hint].isCorrect, isFalse);
    expect(board.tiles[hint].locked, isFalse);
  });

  test('riveted tiles appear from level 5 and are already correct', () {
    final board = ClockBoard.generate(20, Random(3));
    final locked = board.tiles.where((t) => t.locked).toList();
    expect(locked, isNotEmpty);
    for (final tile in locked) {
      expect(tile.isCorrect, isTrue);
      expect(tile.onPath, isTrue);
    }
  });

  test('difficulty scales: board grows, moves/time stay fair', () {
    final l1 = configForLevel(1);
    final l20 = configForLevel(20);
    final l200 = configForLevel(200);
    expect(l1.cols, 4);
    expect(l20.cols, greaterThan(l1.cols));
    expect(l200.cols, 7);
    expect(l200.rows, 6);
    expect(l200.moves, greaterThanOrEqualTo(14));
    expect(l200.seconds, greaterThanOrEqualTo(45));
  });

  test('flow only travels through matching openings', () {
    final board = ClockBoard.generate(1, Random(11));
    // Break the entry tile: flow must be empty.
    final entry = board.tiles[board.entryRow * board.cols];
    entry.rotation = (entry.solutionRotation + 1) % 4;
    if (!entry.connections.contains(3)) {
      expect(board.flow(), isEmpty);
      expect(board.solved, isFalse);
    }
  });
}
