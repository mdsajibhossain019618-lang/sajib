import 'package:flutter_test/flutter_test.dart';
import 'package:rainy_day_puddles/puddles.dart';

void main() {
  test('tap adds a ring, fourth ring splashes to neighbours', () {
    final b = List<int>.filled(16, 0);
    b[5] = 3;
    final s = tapPuddle(b, 4, 5);
    expect(s, 1);
    expect(b[5], 0);
    expect(b[4], 1);
    expect(b[6], 1);
    expect(b[1], 1);
    expect(b[9], 1);
  });

  test('chain splash propagates', () {
    final b = List<int>.filled(16, 0);
    b[5] = 3;
    b[6] = 3;
    final s = tapPuddle(b, 4, 5);
    expect(s, 2);
    expect(b[5], 1); // refilled by neighbour splash
    expect(b[6], 0);
  });

  test('every level 1..120 is winnable by greedy play', () {
    for (var level = 1; level <= 120; level++) {
      final cfg = levelConfig(level);
      expect(cfg.board.length, cfg.size * cfg.size);
      expect(cfg.board.every((v) => v >= 0 && v <= 3), isTrue);
      final got = greedySplashes(List.of(cfg.board), cfg.size, cfg.taps);
      expect(got, greaterThanOrEqualTo(cfg.target),
          reason: 'level $level target ${cfg.target} greedy $got');
    }
  });

  test('levels are deterministic', () {
    expect(levelConfig(7).board, levelConfig(7).board);
    expect(levelConfig(7).target, levelConfig(7).target);
  });
}
