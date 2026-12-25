import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:starlight_sudoku/sudoku.dart';

void main() {
  test('difficulty scaling L1, L10, floor', () {
    expect(difficultyForLevel(1).clues, 66);
    expect(difficultyForLevel(1).seconds, 330);
    expect(difficultyForLevel(10).clues, 48);
    expect(difficultyForLevel(10).seconds, 222);
    expect(difficultyForLevel(100).clues, 27);
    expect(difficultyForLevel(100).seconds, 180);
    expect(difficultyForLevel(9999).clues, 27);
  });

  test('generated puzzles have unique solution matching givens', () {
    for (final level in [1, 5, 10, 20]) {
      final p = generatePuzzle(level, rng: Random(level * 7));
      expect(countSolutions(p.givens), 1, reason: 'level $level unique');
      for (var i = 0; i < 81; i++) {
        if (p.givens[i] != 0) expect(p.givens[i], p.solution[i]);
        expect(p.solution[i], inInclusiveRange(1, 9));
      }
      // Solution itself is a valid sudoku.
      for (var i = 0; i < 81; i++) {
        final peers = peersOf(i);
        for (final q in peers) {
          expect(p.solution[i] == p.solution[q], isFalse);
        }
      }
      expect(p.clueCount, lessThanOrEqualTo(difficultyForLevel(level).clues + 6));
    }
  });

  test('hard level generation stays unique', () {
    final p = generatePuzzle(50, rng: Random(99));
    expect(countSolutions(p.givens), 1);
    expect(p.clueCount, lessThan(45));
  });

  test('peers and completion', () {
    expect(peersOf(40).length, 20);
    expect(peersOf(0).contains(1), isTrue);
    expect(peersOf(0).contains(40), isFalse);
    final p = generatePuzzle(1, rng: Random(3));
    expect(isComplete(p.solution, p.solution), isTrue);
    expect(isComplete(p.givens, p.solution), isFalse);
  });
}
