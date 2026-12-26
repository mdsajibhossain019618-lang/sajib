import 'package:bubble_tea_sort/tea.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all 90 bundled levels are solver-verified solvable', () {
    for (var level = 1; level <= kBundledLevelCount; level++) {
      final spec = levelFor(level);
      // Every flavour present has exactly kCapacity layers.
      final counts = <int, int>{};
      for (final cup in spec.cups) {
        expect(cup.length, lessThanOrEqualTo(kCapacity));
        for (final f in cup) {
          counts[f] = (counts[f] ?? 0) + 1;
        }
      }
      for (final c in counts.values) {
        expect(c, kCapacity, reason: 'level $level flavour count');
      }
      expect(isSolved(spec.cups), isFalse, reason: 'level $level pre-solved');
      final depth = solveDepth(spec.cups);
      expect(depth, isNotNull, reason: 'level $level unsolvable');
      expect(depth, spec.minMoves, reason: 'level $level min moves');
      expect(spec.moveLimit, greaterThan(spec.minMoves));
    }
  });

  test('levels past 90 recycle and stay solvable', () {
    for (final level in [91, 120, 181, 500]) {
      final spec = levelFor(level);
      expect(solveDepth(spec.cups), isNotNull, reason: 'level $level');
    }
  });

  test('pour rules: same flavour or empty only, sealed cup locked', () {
    final cups = <List<int>>[
      [0, 1, 1],
      [1],
      <int>[],
      [2, 2, 2, 2],
    ];
    expect(pourCount(cups, 0, 1), 2); // run of two 1s fits
    expect(pourCount(cups, 0, 2), 2); // into empty
    expect(pourCount(cups, 1, 0), 1);
    expect(pourCount(cups, 3, 2), 0); // sealed cup cannot pour
    expect(pourCount(cups, 2, 0), 0); // empty source
    final blocked = <List<int>>[
      [0, 1],
      [2, 2],
    ];
    expect(pourCount(blocked, 0, 1), 0); // different flavour on top
    final full = <List<int>>[
      [0, 1],
      [1, 1, 1, 1],
    ];
    expect(pourCount(full, 0, 1), 0); // target full/sealed
    expect(applyPour(cups, 0, 1), 2);
    expect(cups[0], [0]);
    expect(cups[1], [1, 1, 1]);
  });

  test('win and dead-end detection', () {
    expect(
        isSolved([
          [0, 0, 0, 0],
          [1, 1, 1, 1],
          <int>[],
        ]),
        isTrue);
    expect(
        isSolved([
          [0, 0, 0],
          [1, 1, 1, 1],
          [0],
        ]),
        isFalse);
    // No empty cup and no matching tops: stuck.
    expect(
        isDeadEnd([
          [0, 1, 0, 1],
          [1, 0, 1, 0],
        ]),
        isTrue);
    expect(
        isDeadEnd([
          [0, 1, 0, 1],
          [1, 0, 1, 0],
          <int>[],
        ]),
        isFalse);
  });

  test('hint returns a pour on a shortest solution path', () {
    final spec = levelFor(20);
    var cups = copyCups(spec.cups);
    var remaining = spec.minMoves;
    while (!isSolved(cups)) {
      final hint = hintPour(cups);
      expect(hint, isNotNull);
      expect(applyPour(cups, hint!.from, hint.to), greaterThan(0));
      remaining--;
      expect(remaining, greaterThanOrEqualTo(0));
    }
    expect(remaining, 0);
  });
}
