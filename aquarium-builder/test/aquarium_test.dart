import 'dart:math';

import 'package:aquarium_builder/aquarium.dart';
import 'package:flutter_test/flutter_test.dart';

AquariumBoard boardWith(Map<(int, int), int> gems) {
  final board = AquariumBoard.empty();
  gems.forEach((cell, tier) => board.cells[cell.$1][cell.$2] = tier);
  return board;
}

void main() {
  group('merge logic', () {
    test('same tier merges into next tier, value preserved', () {
      final board = boardWith({(0, 0): 2, (1, 3): 2});
      final before = board.totalValue;
      final (outcome, tier) = mergeOrMove(board, (0, 0), (1, 3));
      expect(outcome, MergeOutcome.merged);
      expect(tier, 3);
      expect(board.cells[0][0], 0);
      expect(board.cells[1][3], 3);
      expect(board.totalValue, before);
      expect(board.itemCount, 1);
    });

    test('wrong tier is rejected with no penalty', () {
      final board = boardWith({(0, 0): 1, (0, 1): 3});
      final (outcome, _) = mergeOrMove(board, (0, 0), (0, 1));
      expect(outcome, MergeOutcome.wrongTier);
      expect(board.cells[0][0], 1);
      expect(board.cells[0][1], 3);
    });

    test('drag onto empty cell moves the gem', () {
      final board = boardWith({(2, 2): 4});
      final (outcome, tier) = mergeOrMove(board, (2, 2), (3, 4));
      expect(outcome, MergeOutcome.moved);
      expect(tier, 4);
      expect(board.cells[2][2], 0);
      expect(board.cells[3][4], 4);
    });

    test('tier 8 Crown Diamond cannot merge further', () {
      final board = boardWith({(0, 0): 8, (0, 1): 8});
      final (outcome, _) = mergeOrMove(board, (0, 0), (0, 1));
      expect(outcome, MergeOutcome.maxTier);
      expect(board.itemCount, 2);
    });

    test('full chain: 128 tier-1 gems worth merges to one tier 8', () {
      // Value proof of the 8-tier ladder.
      expect(aquariumValue(8), 128);
      expect(kTierNames.length, 8);
    });
  });

  group('orders', () {
    test('deliver removes exactly the requested tier', () {
      final board = boardWith({(0, 0): 2, (0, 1): 3, (0, 2): 3});
      expect(deliverOrder(board, 3), isNotNull);
      expect(board.itemCount, 2);
      expect(board.hasTier(3), isTrue); // second tier-3 remains
      expect(deliverOrder(board, 5), isNull); // not on board
      expect(board.itemCount, 2); // nothing lost
    });

    test('canReachTier via merges only', () {
      final board = boardWith({(0, 0): 1, (0, 1): 1, (0, 2): 2});
      expect(canReachTier(board, 3), isTrue); // 1+1+2 = tier 3 value
      expect(canReachTier(board, 4), isFalse);
      final withBig = boardWith({(0, 0): 5, (0, 1): 1});
      expect(canReachTier(withBig, 3), isFalse); // tier 5 cannot split
    });
  });

  group('energy / winnable scaling', () {
    test('every level 1-99 has energy above worst-case need', () {
      for (var level = 1; level <= 99; level++) {
        final spec = levelSpec(level);
        expect(spec.energy, greaterThan(spec.minSpawnsNeeded),
            reason: 'level $level');
        expect(spec.orders.length, inInclusiveRange(3, 5));
        expect(spec.orders.every((t) => t >= 2 && t <= 6), isTrue,
            reason: 'level $level orders ${spec.orders}');
        expect(spec.startAquariums.every((t) => t == 1 || t == 2), isTrue);
      }
    });

    test('levels 1-99 are winnable with worst-case tier-1 spawns', () {
      // Greedy optimal play: deliver when possible, merge the lowest
      // useful pair, otherwise grow a tier-1 gem (worst-case spawn).
      for (var level = 1; level <= 99; level++) {
        final spec = levelSpec(level);
        final board = buildBoard(level);
        final orders = [...spec.orders];
        var energy = spec.energy;
        var steps = 0;
        while (orders.isNotEmpty && steps++ < 5000) {
          final di = orders.indexWhere((t) => board.hasTier(t));
          if (di >= 0) {
            deliverOrder(board, orders.removeAt(di));
            continue;
          }
          var merged = false;
          for (var tier = 1; tier < kMaxTier && !merged; tier++) {
            if (!orders.any((t) => t > tier)) continue;
            final cells = [
              for (var r = 0; r < kRows; r++)
                for (var c = 0; c < kCols; c++)
                  if (board.cells[r][c] == tier) (r, c),
            ];
            if (cells.length >= 2) {
              mergeOrMove(board, cells[0], cells[1]);
              merged = true;
            }
          }
          if (merged) continue;
          expect(energy, greaterThan(0),
              reason: 'level $level ran out of energy');
          expect(board.isFull, isFalse,
              reason: 'level $level board jammed');
          energy--;
          spawnAquarium(board, 1, Random(level + steps));
        }
        expect(orders, isEmpty, reason: 'level $level not completed');
      }
    });

    test('difficulty grows: more/bigger orders later', () {
      expect(levelSpec(1).orders, [2, 3, 2]);
      expect(levelSpec(13).orders.length, 5);
      final early = levelSpec(1).orderValue;
      final late = levelSpec(50).orderValue;
      expect(late, greaterThan(early * 3));
    });

    test('spawn tier is always at least 1 (budget-safe)', () {
      final rng = Random(3);
      for (var level in [1, 10, 15, 50, 99]) {
        for (var i = 0; i < 200; i++) {
          expect(spawnTier(level, rng), inInclusiveRange(1, 3));
        }
      }
    });

    test('spawn on full board returns null (no energy charged)', () {
      final board = AquariumBoard(
          List.generate(kRows, (_) => List.filled(kCols, 1)));
      expect(board.isFull, isTrue);
      expect(spawnAquarium(board, 1, Random(1)), isNull);
    });
  });

  group('stuck / fairness', () {
    test('not stuck while energy and space remain', () {
      final board = boardWith({(0, 0): 1});
      expect(isStuck(board, [3], 5), isFalse);
    });

    test('not stuck at zero energy if an order is reachable', () {
      final board = boardWith({(0, 0): 2, (0, 1): 2});
      expect(isStuck(board, [3], 0), isFalse); // merge 2+2 -> 3
      expect(isStuck(board, [4], 0), isTrue);
    });

    test('full board with a mergeable pair is not a loss', () {
      final cells = List.generate(kRows, (_) => List.filled(kCols, 1));
      final board = AquariumBoard(cells);
      expect(isStuck(board, [6], 3), isFalse);
    });

    test('full board, no pair, no deliverable order is stuck', () {
      // 20 distinct-ish tiers with no pair below max: use tiers
      // 1..8 then 8s (max tier pairs cannot merge).
      final flat = [1, 2, 3, 4, 5, 6, 7, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8];
      final board = AquariumBoard([
        for (var r = 0; r < kRows; r++)
          flat.sublist(r * kCols, (r + 1) * kCols),
      ]);
      expect(board.hasMergeablePair, isFalse);
      expect(isStuck(board, [6], 5), isFalse); // tier 6 deliverable
      final noOrder = AquariumBoard([
        for (var r = 0; r < kRows; r++)
          [8, 8, 8, 8, 8],
      ]);
      expect(isStuck(noOrder, [3], 5), isTrue);
    });
  });

  group('power-up logic', () {
    test('shuffle keeps gems and guarantees a mergeable pair', () {
      final board = boardWith({(0, 0): 1, (0, 1): 3, (1, 0): 5});
      final nudged = shuffleBoard(board, Random(7));
      expect(board.itemCount, 3);
      expect(board.hasMergeablePair, isTrue);
      expect(nudged, isTrue);
    });

    test('shuffle with an existing pair does not change tiers', () {
      final board = boardWith({(0, 0): 2, (0, 1): 2, (1, 0): 5});
      final before = board.totalValue;
      final nudged = shuffleBoard(board, Random(7));
      expect(nudged, isFalse);
      expect(board.totalValue, before);
      expect(board.itemCount, 3);
    });

    test('second chance clears lowest gems first', () {
      final board = boardWith({(0, 0): 1, (0, 1): 1, (0, 2): 4, (0, 3): 2});
      expect(clearLowest(board, 3), 3);
      expect(board.itemCount, 1);
      expect(board.hasTier(4), isTrue);
    });
  });

  group('combo and score', () {
    test('combo rises within 5s, resets after, caps at x5', () {
      expect(nextCombo(1, 2), 2);
      expect(nextCombo(4, 2), 5);
      expect(nextCombo(5, 2), 5);
      expect(nextCombo(3, 6), 1);
    });

    test('merge and deliver scores scale with tier and combo', () {
      expect(mergeScore(3, 1), 45);
      expect(mergeScore(3, 4), 180);
      expect(deliverScore(4, 1), 200);
      expect(deliverScore(4, 3), 220);
    });
  });

  test('starting board holds exactly the spec gems', () {
    for (var level in [1, 7, 25, 99]) {
      final board = buildBoard(level);
      expect(board.itemCount, levelSpec(level).startAquariums.length);
      expect(board.totalValue, levelSpec(level).startValue);
    }
  });
}
