// Game-over rule: the game ends only when no tray piece fits anywhere
// AND the board is almost completely full. While room remains, the
// tray is swapped instead of ending the game early.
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

  test('no piece fits but board half empty: NOT game over', () {
    // Checkerboard holes: domino/3x3 cannot fit, but 32 cells are
    // empty, so the tray must be swapped, not game over.
    final board = boardWith([
      for (var r = 0; r < 8; r++)
        for (var c = 0; c < 8; c++)
          if ((r + c) % 2 == 0) Point(c, r),
    ]);
    expect(emptyCellCount(board), 32);
    expect(isTrulyGameOver(board, [domino, square3, domino]), isFalse);
  });

  test('no piece fits and board almost full: truly game over', () {
    // Only 8 isolated holes left (one per row, never adjacent).
    final board = boardWith([
      for (var r = 0; r < 8; r++)
        for (var c = 0; c < 8; c++)
          if (c != (r * 3) % 8) Point(c, r),
    ]);
    expect(emptyCellCount(board), 8);
    expect(anyTrayPieceFits(board, [domino, square3, domino]), isFalse);
    expect(isTrulyGameOver(board, [domino, square3, domino]), isTrue);
    // But if a piece does fit, it is never game over.
    expect(isTrulyGameOver(board, [domino, square3, single]), isFalse);
  });

  test('interstitial only when crossing level 10, 20, 30...', () {
    expect(crossedInterstitialLevel(1, 2), isFalse);
    expect(crossedInterstitialLevel(5, 6), isFalse);
    expect(crossedInterstitialLevel(9, 10), isTrue);
    expect(crossedInterstitialLevel(10, 11), isFalse);
    expect(crossedInterstitialLevel(19, 20), isTrue);
    expect(crossedInterstitialLevel(9, 11), isTrue); // big score jump
    expect(crossedInterstitialLevel(20, 20), isFalse);
  });

  test('tray playability simulates placements and line clears', () {
    final empty = boardWith([]);
    expect(trayIsPlayable(empty, [square3, square3, square3]), isTrue);
    // Board full except a 2x2 hole: only the 2x2 piece can go in, and
    // placing it completes rows/cols, freeing the board for the rest.
    final board = boardWith([
      for (var r = 0; r < 8; r++)
        for (var c = 0; c < 8; c++)
          if (!(r < 2 && c < 2)) Point(c, r),
    ]);
    final square2 = Piece(kShapes[5], 0);
    expect(trayIsPlayable(board, [square2, domino, single]), isTrue);
    // Three 3x3 pieces can never start on that board.
    expect(trayIsPlayable(board, [square3, square3, square3]), isFalse);
  });
}
