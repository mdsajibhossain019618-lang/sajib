import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pyramid_pairs/pyramid.dart';

void main() {
  test('boards even, solvable by greedy pair search with shuffle fallback',
      () {
    for (var level = 1; level <= 60; level++) {
      final board = generateBoard(level, Random(level * 31));
      expect(board.total.isEven, isTrue, reason: 'level $level');
      expect(board.freeTiles(), isNotEmpty);
      var guard = 0;
      while (!board.cleared && guard++ < 500) {
        final pair = board.findPair();
        if (pair == null) {
          board.shuffle(Random(guard), specForLevel(level).symbols);
          continue;
        }
        pair.$1.removed = true;
        pair.$2.removed = true;
      }
      expect(board.cleared, isTrue, reason: 'level $level stuck');
    }
  });

  test('bottom row free, upper tiles blocked at start', () {
    final board = generateBoard(1, Random(3));
    for (final t in board.tiles) {
      if (t.row == board.rows - 1) {
        expect(board.isFree(t), isTrue);
      } else {
        expect(board.isFree(t), isFalse);
      }
    }
  });

  test('level scaling grows and caps', () {
    expect(specForLevel(1).rows, 6);
    expect(specForLevel(100).rows, 9);
    expect(specForLevel(100).symbols, 12);
    expect(specForLevel(1000).tiles, specForLevel(100).tiles);
    expect(specForLevel(1).seconds, greaterThan(60));
  });

  test('shuffle keeps remaining count and pairs', () {
    final board = generateBoard(5, Random(9));
    final pair = board.findPair()!;
    pair.$1.removed = true;
    pair.$2.removed = true;
    final before = board.remaining;
    board.shuffle(Random(1), specForLevel(5).symbols);
    expect(board.remaining, before);
    final counts = <int, int>{};
    for (final t in board.tiles.where((t) => !t.removed)) {
      counts[t.symbol] = (counts[t.symbol] ?? 0) + 1;
    }
    for (final c in counts.values) {
      expect(c.isEven, isTrue);
    }
  });
}
