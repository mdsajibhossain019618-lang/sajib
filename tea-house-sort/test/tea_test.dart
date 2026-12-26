import 'package:flutter_test/flutter_test.dart';
import 'package:tea_house_sort/tea.dart';

void main() {
  test('level scaling: colours 3->9 cap, cups = colours+2, unlimited', () {
    expect(specForLevel(1).colors, 3);
    expect(specForLevel(1).cups, 5);
    expect(specForLevel(13).colors, 9);
    expect(specForLevel(100).colors, 9);
    expect(specForLevel(100).cups, 11);
    expect(specForLevel(1000).seconds, greaterThan(0));
    expect(specForLevel(1000).moves, greaterThan(0));
  });

  test('boards: exact units per colour, not pre-solved, levels 1-80', () {
    for (var level = 1; level <= 80; level++) {
      final spec = specForLevel(level);
      final cups = generateBoard(level);
      expect(cups.length, spec.cups, reason: 'level $level cups');
      expect(isSolved(cups), isFalse, reason: 'level $level pre-solved');
      for (var c = 0; c < spec.colors; c++) {
        final n = cups.fold(0, (a, cup) => a + cup.where((x) => x == c).length);
        expect(n, kCapacity, reason: 'level $level colour $c units');
      }
      for (final cup in cups) {
        expect(cup.length, lessThanOrEqualTo(kCapacity));
      }
      expect(hintMove(cups), isNotNull, reason: 'level $level has a move');
    }
  });

  test('pour rules: same colour / empty only, top run, capacity', () {
    expect(pourAmount([0, 1, 1], [2, 1]), 2);
    expect(pourAmount([0, 1, 1], [2, 2]), 0);
    expect(pourAmount([0, 1, 1], []), 2);
    expect(pourAmount([1, 1, 1], [1, 1, 1]), 1); // capacity caps
    expect(pourAmount([], []), 0);
    expect(pourAmount([3, 3, 3, 3], []), 0); // done cup locked
    expect(isSolved([[0, 0, 0, 0], [], [1, 1, 1, 1]]), isTrue);
    expect(isSolved([[0, 0, 0], [0], []]), isFalse);
  });

  test('combo caps x5 and score grows with combo/completion', () {
    var combo = 1;
    for (var i = 0; i < 10; i++) {
      combo = nextCombo(combo, true);
    }
    expect(combo, 5);
    expect(nextCombo(5, false), 1);
    expect(pourScore(2, 3, true), greaterThan(pourScore(2, 1, false)));
  });
}
