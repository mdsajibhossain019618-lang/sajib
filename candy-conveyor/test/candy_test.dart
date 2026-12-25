import 'package:flutter_test/flutter_test.dart';
import 'package:candy_conveyor/candy.dart';

void main() {
  test('level scaling unlimited, colours 3->6, target caps', () {
    expect(specForLevel(1).colors, 3);
    expect(specForLevel(1).target, 12);
    expect(specForLevel(13).colors, 6);
    expect(specForLevel(100).target, 60);
    expect(specForLevel(1000).seconds, greaterThan(60));
  });

  test('queue always solvable flavours, no 4-in-a-row', () {
    for (var level = 1; level <= 99; level++) {
      final spec = specForLevel(level);
      final q = candyQueue(level, 100, spec.colors);
      expect(q.every((c) => c >= 0 && c < spec.colors), isTrue);
      for (var i = 3; i < q.length; i++) {
        expect(q[i] == q[i-1] && q[i] == q[i-2] && q[i] == q[i-3], isFalse);
      }
    }
  });

  test('correct sort advances, wrong loses heart, golden any box', () {
    final g = CandyGame(1);
    expect(g.trySort(g.front), isTrue);
    expect(g.sorted, 1);
    final wrong = (g.front + 1) % g.spec.colors;
    expect(g.trySort(wrong), isFalse);
    expect(g.hearts, 2);
    g.goldenLeft = 2;
    expect(g.trySort(wrong), isTrue);
    expect(g.goldenLeft, 1);
  });

  test('win by sorting target, score banks with combo', () {
    final g = CandyGame(1);
    while (!g.won) {
      expect(g.trySort(g.front), isTrue);
      g.bank();
    }
    expect(g.sorted, g.spec.target);
    expect(g.score, greaterThan(0));
    expect(g.combo, 5);
  });
}
