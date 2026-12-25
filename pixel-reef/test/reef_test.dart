import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_reef/more_games.dart';
import 'package:pixel_reef/push.dart';
import 'package:pixel_reef/reef.dart';

void main() {
  group('levels', () {
    test('unlimited levels get bigger, more colours, then cap fairly', () {
      final l1 = specForLevel(1);
      final l10 = specForLevel(10);
      final l50 = specForLevel(50);
      final l500 = specForLevel(500);
      expect(l1.cols, 8);
      expect(l1.rows, 10);
      expect(l1.colors, 3);
      expect(l10.cols, greaterThan(l1.cols));
      expect(l10.colors, greaterThan(l1.colors));
      expect(l50.cols, 12);
      expect(l50.rows, 14);
      expect(l50.colors, 6);
      // Capped difficulty, still a valid spec forever.
      expect(l500.cols, l50.cols);
      expect(l500.seconds, greaterThan(0));
      expect(l500.scene, inInclusiveRange(0, 5));
    });

    test('every scene is used in rotation', () {
      final scenes = {for (var l = 1; l <= 6; l++) specForLevel(l).scene};
      expect(scenes.length, 6);
    });
  });

  group('board playability guarantee', () {
    test('front shooter colour always has a group, to the very end', () {
      for (final level in [1, 2, 3, 5, 9, 10, 17, 25, 40, 99]) {
        for (final seed in [1, 42, 777]) {
          final board = buildBoard(level, seed: seed);
          final queue = List.of(board.queue);
          expect(queue.length, board.totalGroups,
              reason: 'one shooter per group, level $level seed $seed');
          // Simulate perfect play: always fire the front shooter at a
          // matching group. This must clear the whole picture.
          var guard = 0;
          while (board.remaining > 0) {
            expect(queue, isNotEmpty);
            final front = queue.first;
            final groups =
                allGroups(board.cells, board.spec.cols, board.spec.rows);
            final match = groups.where((g) => g.$1 == front).toList();
            expect(match, isNotEmpty,
                reason:
                    'level $level seed $seed: front colour $front has no group');
            for (final i in match.first.$2) {
              board.cells[i].cleared = true;
            }
            queue.removeAt(0);
            expect(++guard, lessThan(500));
          }
          expect(queue, isEmpty);
          expect(board.clearedCount, board.spec.pixels);
        }
      }
    });

    test('murky colours stay within the level colour count', () {
      for (final level in [1, 4, 12, 30]) {
        final board = buildBoard(level, seed: 5);
        for (final c in board.cells) {
          expect(c.murky, inInclusiveRange(0, board.spec.colors - 1));
          expect(c.picture, inInclusiveRange(0, 14));
        }
        expect(board.seconds, greaterThanOrEqualTo(45));
      }
    });

    test('picture actually contains the creature and reef', () {
      // Across scenes, revealed pictures use creature/reef colours,
      // not just water.
      for (var level = 1; level <= 6; level++) {
        final board = buildBoard(level, seed: 3);
        final pics = board.cells.map((c) => c.picture).toSet();
        expect(pics.contains(Pic.sand), isTrue, reason: 'level $level sand');
        expect(pics.length, greaterThanOrEqualTo(6),
            reason: 'level $level picture variety: $pics');
      }
    });
  });

  group('groups and power-ups', () {
    test('flood group is connected and same colour', () {
      final board = buildBoard(3, seed: 9);
      final group =
          floodGroup(board.cells, board.spec.cols, board.spec.rows, 0);
      expect(group, contains(0));
      for (final i in group) {
        expect(board.cells[i].murky, board.cells[0].murky);
      }
      board.cells[0].cleared = true;
      expect(floodGroup(board.cells, board.spec.cols, board.spec.rows, 0),
          isEmpty);
    });

    test('recolor merges a colour into the front and stays playable', () {
      final board = buildBoard(8, seed: 21);
      final front = board.queue.first;
      final target = recolorTarget(board.cells, front);
      expect(target, isNot(-1));
      expect(target, isNot(front));
      for (final c in board.cells) {
        if (!c.cleared && c.murky == target) c.murky = front;
      }
      expect(
          board.cells.where((c) => !c.cleared && c.murky == target), isEmpty);
      final queue = queueFromGroups(
          allGroups(board.cells, board.spec.cols, board.spec.rows), Random(1),
          frontFirst: front);
      expect(queue.first, front);
      // Still fully clearable by front-matching play.
      var guard = 0;
      while (board.remaining > 0 && guard++ < 500) {
        final groups = allGroups(board.cells, board.spec.cols, board.spec.rows);
        final match = groups.where((g) => g.$1 == queue.first).toList();
        expect(match, isNotEmpty);
        for (final i in match.first.$2) {
          board.cells[i].cleared = true;
        }
        queue.removeAt(0);
      }
      expect(board.remaining, 0);
    });

    test('combo grows within 4s and resets after', () {
      expect(nextCombo(0, 99), 1);
      expect(nextCombo(1, 2.0), 2);
      expect(nextCombo(3, 4.0), 4);
      expect(nextCombo(3, 4.1), 1);
      expect(nextCombo(9, 1.0), 9);
      expect(comboScore(5, 1), 50);
      expect(comboScore(5, 3), 150);
    });
  });

  group('more games', () {
    test('bundled fallback is exactly the 50 research games', () {
      expect(kMoreGames.length, 50);
      expect(kMoreGames.first.name, 'Mahjong Bloom');
      expect(kMoreGames[1].name, 'Pixel Reef');
      expect(kMoreGames[1].packageId, 'com.sajib.pixel_reef');
      expect(kMoreGames.last.name, 'Firework Finale');
      final packages = kMoreGames.map((g) => g.packageId).toSet();
      expect(packages.length, 50);
      for (final g in kMoreGames) {
        expect(g.storeUrl,
            'https://play.google.com/store/apps/details?id=${g.packageId}');
      }
    });

    test('all 50 boxes have a distinct logo symbol', () {
      final symbols = kMoreGames.map((g) => moreGameSymbol(g)).toSet();
      expect(symbols.length, 50);
    });

    test('remote list merges over bundled, enabled=false hides', () {
      final merged = mergeMoreGames(kMoreGames, [
        {
          'name': 'Pixel Reef Deluxe',
          'packageId': 'com.sajib.pixel_reef',
          'iconEmoji': '🐠',
          'color': '#22C8E8',
          'order': 2,
          'enabled': true,
        },
        {
          'name': 'Bubble Bakery',
          'packageId': 'com.sajib.bubble_bakery',
          'enabled': false,
        },
        {
          'name': 'Brand New Game',
          'packageId': 'com.sajib.brand_new_game',
          'order': 51,
          'enabled': true,
        },
      ]);
      expect(merged.length, 50); // -1 hidden +1 new
      expect(
          merged.firstWhere((g) => g.packageId == 'com.sajib.pixel_reef').name,
          'Pixel Reef Deluxe');
      expect(
          merged.any((g) => g.packageId == 'com.sajib.bubble_bakery'), isFalse);
      expect(merged.last.name, 'Brand New Game');
      // Empty remote = bundled fallback unchanged (offline).
      expect(mergeMoreGames(kMoreGames, []).length, 50);
    });
  });

  group('push', () {
    test('foreground toast text falls back to data payload', () {
      expect(pushToastText(title: 'Hi', body: 'Play now'), 'Hi — Play now');
      expect(pushToastText(data: {'title': 'T', 'body': 'B'}), 'T — B');
      expect(pushToastText(), 'Pixel Reef!');
    });
  });
}
