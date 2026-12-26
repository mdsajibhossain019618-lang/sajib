import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_festival/kite.dart';

void main() {
  test('scaling L1 8/3, L10 14/5, caps', () {
    expect(specForLevel(1).kites, 8);
    expect(specForLevel(1).colors, 3);
    expect(specForLevel(10).kites, 14);
    expect(specForLevel(10).colors, 5);
    expect(specForLevel(500).kites, 24);
    expect(specForLevel(500).colors, 6);
  });
  test('boards solvable via FREE colour L1-60', () {
    for (var l = 1; l <= 60; l++) {
      final b = generateBoard(specForLevel(l), Random(l * 7));
      var guard = 0;
      while (!b.cleared && guard++ < 100) {
        final correct = b.remaining.where(b.isCorrect).toList();
        expect(correct, isNotEmpty, reason: 'level $l stuck');
        correct.first.gone = true;
      }
      expect(b.cleared, isTrue);
    }
  });
  test('combo and gust/untangle', () {
    expect(comboMultiplier(0), 1);
    expect(comboMultiplier(12), 5);
    final b = generateBoard(specForLevel(5), Random(3));
    expect(b.gust(3).length, 3);
    final b2 = generateBoard(specForLevel(5), Random(4));
    expect(b2.untangleOne(), isNotNull);
  });
}
