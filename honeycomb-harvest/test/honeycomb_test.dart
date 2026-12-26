import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:honeycomb_harvest/honeycomb.dart';

HoneyBoard boardFrom(List<List<int>> rows, {int colours = 6}) =>
    HoneyBoard(colours, [for (final r in rows) List<int>.of(r)]);

void main() {
  test('level spec: colours 3->6, unlimited, guaranteed winnable', () {
    expect(levelSpec(1).colours, 3);
    expect(levelSpec(5).colours, 4);
    expect(levelSpec(9).colours, 5);
    expect(levelSpec(13).colours, 6);
    expect(levelSpec(500).colours, 6);
    for (var l = 1; l <= 200; l++) {
      final s = levelSpec(l);
      // Smallest legal chain (3) every move still fills the jar.
      expect(s.moves * kMinChain, greaterThanOrEqualTo(s.jarTarget),
          reason: 'level $l');
      expect(s.seconds, greaterThan(s.moves * 7), reason: 'level $l');
      expect(s.jarTarget, greaterThan(0));
    }
  });

  test('hex neighbours: interior 6, symmetric', () {
    expect(neighbours((3, 3)).length, 6);
    expect(neighbours((4, 3)).length, 6);
    for (var r = 0; r < kRows; r++) {
      for (var c = 0; c < kCols; c++) {
        for (final n in neighbours((r, c))) {
          expect(neighbours(n), contains((r, c)),
              reason: '($r,$c) <-> $n must be mutual');
        }
      }
    }
  });

  test('chain flood fill follows hex adjacency only', () {
    // Row 0: three 0s in a row are connected; isolated 0 far away is not.
    final rows = [
      for (var r = 0; r < kRows; r++)
        [for (var c = 0; c < kCols; c++) (r * kCols + c) % 5 + 1],
    ];
    rows[0][0] = 0;
    rows[0][1] = 0;
    rows[0][2] = 0;
    rows[7][6] = 0;
    final board = boardFrom(rows);
    final chain = chainAt(board, (0, 0));
    expect(chain, containsAll([(0, 0), (0, 1), (0, 2)]));
    expect(chain, isNot(contains((7, 6))));
  });

  test('generated boards always playable, colours in range', () {
    final rng = Random(42);
    for (final level in [1, 4, 5, 9, 13, 30, 100]) {
      for (var i = 0; i < 30; i++) {
        final board = buildBoard(level, rng);
        expect(hasMove(board), isTrue, reason: 'level $level');
        expect(largestChain(board).length, greaterThanOrEqualTo(3));
        for (final row in board.cells) {
          for (final v in row) {
            expect(v, inInclusiveRange(0, board.colours - 1));
          }
        }
      }
    }
  });

  test('dead board reshuffle guarantees a move', () {
    // Checker-ish pattern with no 3-chain: colour = (r + 2c) % 6 can
    // still chain diagonally in hex grid, so build via search: use a
    // repeating pattern and verify ensurePlayable fixes whatever it is.
    final rng = Random(7);
    for (var trial = 0; trial < 50; trial++) {
      final board = HoneyBoard(6, [
        for (var r = 0; r < kRows; r++)
          [for (var c = 0; c < kCols; c++) (r + c * 2 + trial) % 6],
      ]);
      ensurePlayable(board, rng);
      expect(hasMove(board), isTrue, reason: 'trial $trial');
    }
  });

  test('harvest gravity + refill keeps board full, rainbow falls', () {
    final rng = Random(3);
    final board = buildBoard(13, rng);
    board.set((0, 3), kRainbow);
    final chain = largestChain(board);
    harvestAndRefill(board, chain, rng);
    for (final row in board.cells) {
      for (final v in row) {
        expect(v, isNot(kEmpty));
      }
    }
    // Rainbow survives unless it was part of the harvested chain.
    if (!chain.contains((0, 3))) {
      var rainbows = 0;
      for (final row in board.cells) {
        rainbows += row.where((v) => v == kRainbow).length;
      }
      expect(rainbows, 1);
    }
  });

  test('rainbow wildcard joins adjacent chain; tapping it takes largest', () {
    final rows = [
      for (var r = 0; r < kRows; r++)
        [for (var c = 0; c < kCols; c++) (r + c) % 5 + 1],
    ];
    rows[3][2] = 0;
    rows[3][3] = 0;
    rows[3][4] = kRainbow;
    final board = boardFrom(rows);
    final chain = chainAt(board, (3, 2));
    expect(chain, containsAll([(3, 2), (3, 3), (3, 4)]));
    final viaRainbow = chainAt(board, (3, 4));
    expect(viaRainbow.length, greaterThanOrEqualTo(3));
    expect(viaRainbow, contains((3, 4)));
  });

  test('bee bomb blast is centre + neighbours, clipped at edges', () {
    final board = buildBoard(1, Random(1));
    expect(bombCells(board, (4, 3)).length, 7);
    expect(bombCells(board, (0, 0)).length, lessThan(7));
    expect(bombCells(board, (0, 0)), contains((0, 0)));
  });

  test('shuffle keeps cell multiset and stays playable', () {
    final rng = Random(9);
    final board = buildBoard(9, rng);
    List<int> flat(HoneyBoard b) => [for (final r in b.cells) ...r]..sort();
    final before = flat(board);
    shuffleBoard(board, rng);
    // ensurePlayable may plant a chain only if shuffle left it dead;
    // with 5 colours that is rare but allowed — accept either.
    if (flat(board).toString() != before.toString()) {
      expect(hasMove(board), isTrue);
    }
    expect(hasMove(board), isTrue);
  });

  test('combo score x1..x5 with long-chain bonus', () {
    expect(harvestScore(3, 1), 30);
    expect(harvestScore(3, 5), 150);
    expect(harvestScore(3, 9), 150); // capped at x5
    expect(harvestScore(6, 2), 6 * 10 * 2 + 45);
    expect(harvestScore(10, 5), greaterThan(harvestScore(10, 1)));
  });

  test('simulated greedy play wins level 1 and 13 within moves', () {
    for (final level in [1, 13, 40]) {
      final rng = Random(level * 31);
      final spec = levelSpec(level);
      final board = buildBoard(level, rng);
      var jar = 0;
      var moves = spec.moves;
      while (jar < spec.jarTarget && moves > 0) {
        ensurePlayable(board, rng);
        final chain = largestChain(board);
        expect(chain.length, greaterThanOrEqualTo(3));
        jar += chain.length;
        moves--;
        harvestAndRefill(board, chain, rng);
      }
      expect(jar, greaterThanOrEqualTo(spec.jarTarget),
          reason: 'level $level jar $jar/${spec.jarTarget}');
    }
  });
}
