// Bomb blast: after the rewarded ad, tapping the board clears
// exactly 5 cells in a plus shape (centre + up/down/left/right),
// including when the player taps a corner or edge cell.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/game.dart';

void main() {
  test('interior tap blasts exactly 5 plus-shaped cells', () {
    final cells = bombBlastCells(4, 4, 8);
    expect(cells.length, 5);
    expect(cells.toSet(), {
      const Point(4, 4), // centre
      const Point(4, 3), // up
      const Point(4, 5), // down
      const Point(3, 4), // left
      const Point(5, 4), // right
    });
  });

  test('corner and edge taps still blast exactly 5 cells', () {
    for (final (row, col) in [(0, 0), (0, 7), (7, 0), (7, 7), (0, 4), (4, 0)]) {
      final cells = bombBlastCells(row, col, 8);
      expect(cells.length, 5, reason: 'tap at ($row,$col)');
      expect(cells.toSet().length, 5, reason: 'no duplicates at ($row,$col)');
      for (final p in cells) {
        expect(p.x, inInclusiveRange(0, 7));
        expect(p.y, inInclusiveRange(0, 7));
      }
    }
  });

  test('blast clears only those 5 cells, neighbours survive', () {
    final board =
        List.generate(8, (_) => List<int?>.filled(8, 1)); // full board
    for (final p in bombBlastCells(3, 3, 8)) {
      board[p.y][p.x] = null;
    }
    expect(emptyCellCount(board), 5);
    // Diagonal neighbours of the centre are untouched.
    expect(board[2][2], isNotNull);
    expect(board[2][4], isNotNull);
    expect(board[4][2], isNotNull);
    expect(board[4][4], isNotNull);
  });
}
