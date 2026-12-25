import 'package:flutter_test/flutter_test.dart';
import 'package:fruit_slice_stand/fruit.dart';

void main() {
  test('level scaling unlimited and capped', () {
    expect(levelConfig(1).target, 12);
    expect(levelConfig(10).target, greaterThan(levelConfig(1).target));
    expect(levelConfig(999).target, 90);
    expect(levelConfig(999).bombChance, lessThanOrEqualTo(0.30));
    expect(levelConfig(999).seconds, greaterThanOrEqualTo(45));
    expect(levelConfig(999).spawnEvery, greaterThanOrEqualTo(0.45));
  });
  test('blade hit geometry', () {
    expect(bladeHits((50, 50), 30, (0, 50), (100, 50)), isTrue);
    expect(bladeHits((50, 50), 30, (0, 0), (100, 0)), isFalse);
    expect(segmentDistance((50, 50), (0, 50), (100, 50)), 0);
  });
  test('combo bonus', () {
    expect(comboBonus(2), 0);
    expect(comboBonus(3), 5);
    expect(comboBonus(5), 15);
  });
}
