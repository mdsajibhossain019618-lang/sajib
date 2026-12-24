import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/game.dart';

void main() {
  test('green progress fills 10 levels then resets after ad level', () {
    expect(tenLevelProgress(1, 0), closeTo(0.1, 0.001));
    expect(tenLevelProgress(9, 0.5), closeTo(0.95, 0.001));
    expect(tenLevelProgress(10, 0), 0); // reset at ad level
    expect(tenLevelProgress(11, 0), closeTo(0.1, 0.001));
    expect(tenLevelProgress(20, 0), 0);
    expect(tenLevelProgress(25, 0), closeTo(0.5, 0.001));
  });

  test('difficulty keeps rising past level 10, unlimited', () {
    int bigWeight(int level) {
      final w = shapeWeightsForLevel(level);
      var sum = 0;
      for (var i = 0; i < w.length; i++) {
        if (kShapes[i].length >= 6) sum += w[i];
      }
      return sum;
    }

    expect(bigWeight(10), greaterThan(bigWeight(1)));
    expect(bigWeight(20), greaterThan(bigWeight(10)));
    expect(bigWeight(50), greaterThan(bigWeight(20)));
    expect(bigWeight(200), greaterThan(bigWeight(50)));
    // Small pieces never fully disappear (fairness).
    expect(shapeWeightsForLevel(200).every((w) => w >= 1), isTrue);
  });
}
