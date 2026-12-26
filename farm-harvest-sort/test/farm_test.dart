import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:farm_harvest_sort/farm.dart';

void main() {
  test('level scaling: colours 3->6, moves/time tighten', () {
    expect(specForLevel(1).colors, 3);
    expect(specForLevel(5).colors, 4);
    expect(specForLevel(9).colors, 5);
    expect(specForLevel(13).colors, 6);
    expect(specForLevel(99).colors, 6);
    expect(specForLevel(99).seconds, lessThan(specForLevel(1).seconds));
    expect(specForLevel(1).branches, 5);
  });

  test('generated boards solvable L1-99, counts exact, not solved', () {
    for (final level in [1, 3, 5, 9, 13, 25, 60, 99]) {
      final spec = specForLevel(level);
      for (var seed = 0; seed < 4; seed++) {
        final board = generateBoard(spec.colors, Random(seed * 31 + level));
        expect(board.length, spec.branches);
        expect(isSolved(board), isFalse);
        expect(board.any(isCompleteBranch), isFalse);
        final counts = <int, int>{};
        for (final br in board) {
          expect(br.length, lessThanOrEqualTo(kCapacity));
          for (final c in br) {
            counts[c] = (counts[c] ?? 0) + 1;
          }
        }
        for (var c = 0; c < spec.colors; c++) {
          expect(counts[c], kCapacity, reason: 'colour $c count');
        }
        final sol = solveBoard(board);
        expect(sol, isNotNull, reason: 'L$level seed$seed solvable');
        expect(sol!.length, lessThanOrEqualTo(spec.moves));
        // Replay the solution: every move legal, ends solved.
        final replay = cloneBoard(board);
        for (final (from, to) in sol) {
          expect(applyMove(replay, from, to), greaterThan(0));
        }
        expect(isSolved(replay), isTrue);
      }
    }
  });

  test('move rules: run flies together, capacity, same colour only', () {
    final board = <List<int>>[
      [0, 1, 1],
      [2, 1],
      [0, 0, 0],
      <int>[],
    ];
    expect(moveCount(board, 0, 1), 2); // both 1s land on the 1
    expect(moveCount(board, 0, 2), 0); // wrong colour on top
    expect(moveCount(board, 0, 3), 2); // empty branch ok
    expect(moveCount(board, 2, 3), 0); // uniform -> empty pointless
    expect(applyMove(board, 0, 1), 2);
    expect(board[0], [0]);
    expect(board[1], [2, 1, 1, 1]);
    // Capacity: only what fits moves.
    final tight = <List<int>>[
      [1, 1, 1],
      [0, 1, 1, 1],
      <int>[],
    ];
    // branch 1 is full
    expect(moveCount(tight, 0, 1), 0);
    final tight2 = <List<int>>[
      [1, 1, 1],
      [0, 0, 1],
      <int>[],
    ];
    expect(moveCount(tight2, 0, 1), 1);
    expect(applyMove(tight2, 0, 1), 1);
    expect(tight2[0], [1, 1]);
  });

  test('complete branch locked, solved detection, hint prefers complete',
      () {
    final board = <List<int>>[
      [0, 0, 0, 0],
      [1, 1, 1],
      [2, 2, 1],
      <int>[],
    ];
    expect(isCompleteBranch(board[0]), isTrue);
    expect(moveCount(board, 0, 3), 0);
    expect(isSolved(board), isFalse);
    final hint = findHint(board);
    expect(hint, (2, 1)); // completes the 1s
    applyMove(board, 2, 1);
    expect(isCompleteBranch(board[1]), isTrue);
    final solved = <List<int>>[
      [0, 0, 0, 0],
      [1, 1, 1, 1],
      <int>[],
      <int>[],
    ];
    expect(isSolved(solved), isTrue);
    expect(findHint(solved), isNull);
  });

  test('score: completion bonus and combo multiply', () {
    expect(moveScore(2, false, 0), 20);
    expect(moveScore(1, true, 1), 210);
    expect(moveScore(1, true, 3), 610);
  });
}
