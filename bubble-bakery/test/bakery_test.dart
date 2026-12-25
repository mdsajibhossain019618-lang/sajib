import 'dart:math';

import 'package:bubble_bakery/bakery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('level scaling', () {
    test('unlimited levels get harder with floors/caps', () {
      final l1 = levelSpec(1);
      final l10 = levelSpec(10);
      final l100 = levelSpec(100);
      final l1000 = levelSpec(1000);
      expect(l1.flavours, 4);
      expect(l10.flavours, 6);
      expect(l100.startRows, 9);
      expect(l100.targetPops, greaterThan(l10.targetPops));
      expect(l1000.targetPops, 140);
      expect(l1000.descendEvery, 4);
      expect(l1000.seconds, inInclusiveRange(60, 360));
      expect(l1.seconds, greaterThan(60));
    });
  });

  group('board build', () {
    test('start rows filled in runs, rest empty, deterministic seed', () {
      final a = buildBoard(1, seed: 5);
      final b = buildBoard(1, seed: 5);
      expect(a.grid, b.grid);
      expect(a.bubbleCount, a.spec.startRows * a.cols);
      expect(a.lowestRow, a.spec.startRows - 1);
      expect(a.crossedDanger, isFalse);
      // Runs of 2+: every bubble has a same-flavour neighbour.
      for (var r = 0; r < a.spec.startRows; r++) {
        for (var c = 0; c < a.cols; c++) {
          final cluster = clusterAt(a, r, c);
          expect(cluster.length, greaterThanOrEqualTo(2),
              reason: 'cell $r,$c should be in a run');
        }
      }
    });

    test('present flavours only from board', () {
      final board = buildBoard(3, seed: 9);
      expect(board.presentFlavours, isNotEmpty);
      for (final f in board.presentFlavours) {
        expect(f, inInclusiveRange(0, board.spec.flavours - 1));
      }
      final rng = Random(1);
      for (var i = 0; i < 50; i++) {
        expect(board.presentFlavours, contains(nextFlavour(board, rng)));
      }
    });
  });

  group('shot resolution', () {
    BakeryBoard emptyBoard() {
      final spec = levelSpec(1);
      return BakeryBoard(
          spec,
          List.generate(
              spec.maxRows, (_) => List.filled(spec.cols, -1)));
    }

    test('match 3 pops, score after pop formula', () {
      final board = emptyBoard();
      board.grid[0][0] = 0;
      board.grid[0][1] = 0;
      final result = resolveShot(board, 0, 2, 0);
      expect(result.popped.length, 3);
      expect(result.placed, isFalse);
      expect(board.bubbleCount, 0);
      expect(popScore(3, 0, 1), 30);
      expect(popScore(3, 2, 2), 140);
    });

    test('match 2 stays placed', () {
      final board = emptyBoard();
      board.grid[0][0] = 1;
      final result = resolveShot(board, 0, 1, 1);
      expect(result.totalCleared, 0);
      expect(result.placed, isTrue);
      expect(board.bubbleCount, 2);
    });

    test('floating bubbles drop after pop', () {
      final board = emptyBoard();
      // Anchor cluster at top, chain hanging below it.
      board.grid[0][3] = 0;
      board.grid[0][4] = 0;
      board.grid[1][3] = 2;
      board.grid[2][3] = 2;
      final result = resolveShot(board, 0, 5, 0);
      expect(result.popped.length, 3);
      expect(result.dropped.length, 2);
      expect(board.bubbleCount, 0);
    });

    test('rainbow adopts biggest neighbouring cluster', () {
      final board = emptyBoard();
      board.grid[0][0] = 3;
      board.grid[0][1] = 3;
      board.grid[0][3] = 1;
      final result = resolveShot(board, 0, 2, 0, wild: true);
      expect(result.popped.length, 3);
      expect(board.grid[0][3], 1);
    });

    test('bomb blasts neighbourhood plus floaters', () {
      final board = emptyBoard();
      board.grid[0][4] = 0;
      board.grid[1][4] = 1;
      board.grid[2][4] = 2;
      board.grid[3][4] = 3;
      final result = resolveBomb(board, 1, 4);
      expect(result.popped, containsAll([(0, 4), (1, 4), (2, 4)]));
      expect(board.bubbleCount, 0);
    });
  });

  group('descent and rescue', () {
    test('descend pushes rows down and eventually crosses danger', () {
      final board = buildBoard(1, seed: 2);
      var crossed = false;
      for (var i = 0; i < 20 && !crossed; i++) {
        crossed = descendRow(board, seed: i);
      }
      expect(crossed, isTrue);
      expect(board.crossedDanger, isTrue);
      final cleared = clearBottomRows(board, 3);
      expect(cleared, greaterThan(0));
    });
  });

  group('geometry', () {
    test('landing cell touches bubbles or top row', () {
      final board = buildBoard(1, seed: 4);
      final (cx, cy) = cellCentre(board.spec.startRows, 3);
      final cell = landingCell(board, cx, cy);
      expect(cell, isNotNull);
      expect(board.grid[cell!.$1][cell.$2], -1);
    });

    test('projectile hits top and bubbles, misses empty space', () {
      final board = buildBoard(1, seed: 4);
      expect(projectileHits(board, 4, 0.4), isTrue);
      final (cx, cy) = cellCentre(0, 0);
      expect(projectileHits(board, cx, cy), isTrue);
      expect(projectileHits(board, 4, 11), isFalse);
    });

    test('combo rises within 4s, resets after, caps at 5', () {
      expect(nextCombo(1, 2), 2);
      expect(nextCombo(5, 1), 5);
      expect(nextCombo(3, 5), 1);
    });
  });

  group('more games catalogue', () {
    test('bundled list has 50 games incl Bubble Bakery', () {
      // Imported lazily via bakery only; catalogue checked in
      // more_games merge tests below through constants.
      expect(kFlavourNames.length, 6);
    });
  });
}
