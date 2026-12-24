// Game-over rule: when no tray piece fits anywhere, the game ends.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/game.dart';

List<List<int?>> boardWith(List<Point<int>> filled) {
  final board = List.generate(8, (_) => List<int?>.filled(8, null));
  for (final p in filled) {
    board[p.y][p.x] = 0;
  }
  return board;
}

void main() {
  final single = Piece([const Point(0, 0)], 0);
  final domino = Piece([const Point(0, 0), const Point(1, 0)], 0);
  final square3 = Piece(kShapes[15], 0); // 3x3

  test('empty board: every piece fits', () {
    final board = boardWith([]);
    expect(anyTrayPieceFits(board, [square3, domino, single]), isTrue);
  });

  test('full board: no piece fits -> game over', () {
    final board = boardWith([
      for (var r = 0; r < 8; r++)
        for (var c = 0; c < 8; c++) Point(c, r),
    ]);
    expect(anyTrayPieceFits(board, [single, domino, square3]), isFalse);
  });

  test('only isolated single holes: domino/3x3 do not fit, single does', () {
    // Fill everything except a checkerboard of single holes.
    final board = boardWith([
      for (var r = 0; r < 8; r++)
        for (var c = 0; c < 8; c++)
          if ((r + c) % 2 == 0) Point(c, r),
    ]);
    expect(pieceFitsOnBoard(board, domino), isFalse);
    expect(pieceFitsOnBoard(board, square3), isFalse);
    expect(anyTrayPieceFits(board, [domino, square3, null]), isFalse);
    expect(anyTrayPieceFits(board, [domino, square3, single]), isTrue);
  });

  test('piece flush against the wall/blocks still fits', () {
    // Bottom two rows empty, rest full: a horizontal domino fits flush.
    final board = boardWith([
      for (var r = 0; r < 6; r++)
        for (var c = 0; c < 8; c++) Point(c, r),
    ]);
    expect(canPlaceOnBoard(board, domino, 6, 0), isTrue);
    expect(canPlaceOnBoard(board, domino, 7, 6), isTrue);
    expect(canPlaceOnBoard(board, domino, 7, 7), isFalse); // out of board
    expect(pieceFitsOnBoard(board, square3), isFalse); // needs 3 rows
  });

  test('empty tray slots are ignored', () {
    final board = boardWith([]);
    expect(anyTrayPieceFits(board, [null, null, null]), isFalse);
  });
}
