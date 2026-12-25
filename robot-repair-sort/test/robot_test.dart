import 'package:flutter_test/flutter_test.dart';
import 'package:robot_repair_sort/robot.dart';

void main() {
  test('level scaling unlimited, part kinds 3->6, target caps', () {
    expect(specForLevel(1).kinds, 3);
    expect(specForLevel(1).target, 12);
    expect(specForLevel(13).kinds, 6);
    expect(specForLevel(100).target, 60);
    expect(specForLevel(1000).seconds, greaterThan(60));
  });

  test('queue always solvable part kinds, no 4-in-a-row', () {
    for (var level = 1; level <= 99; level++) {
      final spec = specForLevel(level);
      final q = partQueue(level, 100, spec.kinds);
      expect(q.every((c) => c >= 0 && c < spec.kinds), isTrue);
      for (var i = 3; i < q.length; i++) {
        expect(
            q[i] == q[i - 1] && q[i] == q[i - 2] && q[i] == q[i - 3], isFalse);
      }
    }
  });

  test('correct sort advances, wrong loses heart, extra bin any robot', () {
    final g = RobotGame(1);
    expect(g.trySort(g.front), isTrue);
    expect(g.sorted, 1);
    final wrong = (g.front + 1) % g.spec.kinds;
    expect(g.trySort(wrong), isFalse);
    expect(g.hearts, 2);
    g.extraBinLeft = 2;
    expect(g.trySort(wrong), isTrue);
    expect(g.extraBinLeft, 1);
  });

  test('win by sorting target, score banks with combo', () {
    final g = RobotGame(1);
    while (!g.won) {
      expect(g.trySort(g.front), isTrue);
      g.bank();
    }
    expect(g.sorted, g.spec.target);
    expect(g.score, greaterThan(0));
    expect(g.combo, 5);
  });

  test('shuffle keeps upcoming kinds solvable', () {
    final g = RobotGame(5);
    g.trySort(g.front);
    final before = List.of(g.queue.sublist(g.index))..sort();
    g.shuffleUpcoming(42);
    final after = List.of(g.queue.sublist(g.index))..sort();
    expect(after, before);
    expect(g.queue.every((c) => c >= 0 && c < g.spec.kinds), isTrue);
  });
}
