import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/game.dart';

void main() {
  test('daily streak grows next day, resets after gap, same day keeps', () {
    final today = DateTime(2026, 12, 25);
    expect(nextDailyStreak('2026-12-24', 3, today), 4);
    expect(nextDailyStreak('2026-12-20', 3, today), 1);
    expect(nextDailyStreak('2026-12-25', 3, today), 3);
    expect(nextDailyStreak('', 0, today), 1);
    expect(dayKey(DateTime(2026, 1, 5)), '2026-01-05');
  });
}
