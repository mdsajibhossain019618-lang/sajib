import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_bloom/mahjong.dart';
import 'package:mahjong_bloom/more_games.dart';

void main() {
  group('solvable generation', () {
    for (final level in [1, 2, 3, 5, 10, 15, 25, 50, 100]) {
      test('level $level board clears via its solution order', () {
        final board = buildBoard(level, seed: 42 + level);
        expect(board.tiles.length, board.spec.tiles);
        expect(board.solution.length, board.spec.pairs);
        // Every face appears an even number of times.
        final counts = <int, int>{};
        for (final t in board.tiles) {
          counts[t.face] = (counts[t.face] ?? 0) + 1;
        }
        for (final c in counts.values) {
          expect(c.isEven, isTrue);
        }
        // Replay the guaranteed solution: each pair must be free
        // and matching at the moment it is removed.
        for (final (ai, bi) in board.solution) {
          final a = board.tiles[ai];
          final b = board.tiles[bi];
          expect(a.face, b.face);
          expect(isFree(a, board.tiles), isTrue,
              reason: 'tile $ai not free at its solution step');
          expect(isFree(b, board.tiles), isTrue,
              reason: 'tile $bi not free at its solution step');
          a.removed = true;
          b.removed = true;
        }
        expect(board.tiles.every((t) => t.removed), isTrue);
      });
    }

    test('many seeds all solvable at level 1 and 12', () {
      for (var seed = 0; seed < 30; seed++) {
        for (final level in [1, 12]) {
          final board = buildBoard(level, seed: seed);
          for (final (ai, bi) in board.solution) {
            expect(isFree(board.tiles[ai], board.tiles), isTrue);
            expect(isFree(board.tiles[bi], board.tiles), isTrue);
            board.tiles[ai].removed = true;
            board.tiles[bi].removed = true;
          }
        }
      }
    });

    test('levels get harder: more pairs, then tighter clock', () {
      expect(specForLevel(10).pairs, greaterThan(specForLevel(1).pairs));
      expect(specForLevel(100).faceKinds,
          greaterThanOrEqualTo(specForLevel(1).faceKinds));
      final perPair1 = specForLevel(1).seconds / specForLevel(1).pairs;
      final perPair50 = specForLevel(50).seconds / specForLevel(50).pairs;
      expect(perPair50, lessThan(perPair1));
    });

    test('shuffle keeps remaining board solvable (even faces)', () {
      final board = buildBoard(6, seed: 7);
      // Remove the first 5 solution pairs, then shuffle the rest.
      for (final (ai, bi) in board.solution.take(5)) {
        board.tiles[ai].removed = true;
        board.tiles[bi].removed = true;
      }
      shuffleRemaining(board.tiles, board.spec.faceKinds, Random(3));
      final counts = <int, int>{};
      for (final t in board.tiles.where((t) => !t.removed)) {
        counts[t.face] = (counts[t.face] ?? 0) + 1;
      }
      for (final c in counts.values) {
        expect(c.isEven, isTrue);
      }
      expect(availablePairs(board.tiles), isNotEmpty);
    });
  });

  group('free tile rule', () {
    Tile t(int id, int x, int y, int z) => Tile(id, TilePos(x, y, z), 0);

    test('covered tile is not free', () {
      final bottom = t(0, 2, 1, 0);
      final top = t(1, 2, 1, 1);
      expect(isFree(bottom, [bottom, top]), isFalse);
      expect(isFree(top, [bottom, top]), isTrue);
    });

    test('both sides blocked is not free, one side open is free', () {
      final mid = t(0, 2, 0, 0);
      final left = t(1, 1, 0, 0);
      final right = t(2, 3, 0, 0);
      expect(isFree(mid, [mid, left, right]), isFalse);
      expect(isFree(mid, [mid, left]), isTrue);
      expect(isFree(mid, [mid, right]), isTrue);
      // Neighbour on another row/layer does not block the side.
      final otherRow = t(3, 1, 1, 0);
      expect(isFree(mid, [mid, otherRow, right]), isTrue);
    });

    test('removed tile is not free and stops blocking', () {
      final mid = t(0, 2, 0, 0);
      final left = t(1, 1, 0, 0)..removed = true;
      final right = t(2, 3, 0, 0);
      expect(isFree(left, [mid, left, right]), isFalse);
      expect(isFree(mid, [mid, left, right]), isTrue);
    });
  });

  group('combo scoring', () {
    test('streak grows within 4s, resets after', () {
      expect(nextCombo(1, 2.0), 2);
      expect(nextCombo(3, 4.0), 4);
      expect(nextCombo(3, 4.1), 1);
    });
    test('score scales with combo', () {
      expect(comboScore(1), 100);
      expect(comboScore(2), 150);
      expect(comboScore(5), 300);
    });
  });

  group('more games', () {
    test('bundled list has the 50 research games with store urls', () {
      final fifty = kMoreGames.where((g) => g.order >= 1).toList();
      expect(fifty.length, 50);
      expect(fifty.first.name, 'Mahjong Bloom');
      expect(fifty.last.name, 'Firework Finale');
      for (final g in fifty) {
        expect(g.storeUrl,
            'https://play.google.com/store/apps/details?id=${g.packageId}');
        expect(g.packageId, startsWith('com.sajib.'));
      }
    });

    test('remote merge replaces, adds and hides', () {
      final merged = mergeMoreGames(kMoreGames, [
        {
          'name': 'Mahjong Bloom',
          'packageId': 'com.sajib.mahjong_bloom',
          'order': 1
        },
        {'name': 'New Game', 'packageId': 'com.sajib.new_game', 'order': 99},
        {'packageId': 'com.sajib.pixel_reef', 'enabled': false},
      ]);
      expect(merged.any((g) => g.name == 'New Game'), isTrue);
      expect(merged.any((g) => g.packageId == 'com.sajib.pixel_reef'), isFalse);
    });
  });
}
