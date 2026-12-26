import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:treasure_map_tiles/treasure.dart';

void main() {
  test('level scaling grid preview moves', () {
    expect(specForLevel(1).cols, 4);
    expect(specForLevel(1).rows, 3);
    expect(specForLevel(1).pairs, 6);
    expect(specForLevel(100).cols, 6);
    expect(specForLevel(100).rows, 6);
    expect(specForLevel(100).pairs, 18);
    expect(specForLevel(1000).previewSeconds, 1.5);
    expect(specForLevel(1).previewSeconds, 5.0);
  });
  test('deck has exact pairs', () {
    for (final lv in [1, 5, 10, 50, 200]) {
      final s = specForLevel(lv);
      final deck = buildDeck(s.pairs, Random(lv));
      expect(deck.length, s.pairs * 2);
      final counts = <int, int>{};
      for (final v in deck) { counts[v] = (counts[v] ?? 0) + 1; }
      expect(counts.values.every((c) => c == 2), isTrue);
    }
  });
  test('pair combo score hint', () {
    expect(isPair([1, 2, 1], 0, 2), isTrue);
    expect(isPair([1, 2, 1], 0, 1), isFalse);
    expect(matchScore(5), 500);
    expect(nextCombo(5, true), 5);
    expect(nextCombo(3, false), 1);
    expect(hintPair([7, 3, 7, 3], {}), [0, 2]);
    expect(hintPair([7, 3], {0, 1}), isNull);
  });
}
