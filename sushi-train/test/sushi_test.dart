import 'dart:math';
import 'package:sushi_train/sushi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('level config scales and stays bounded 1..200', () {
    for (var l = 1; l <= 200; l++) {
      final c = levelConfig(l);
      expect(c.ordersToServe, inInclusiveRange(4, 14));
      expect(c.kindCount, inInclusiveRange(3, kSushiKinds.length));
      expect(c.itemsPerOrder, inInclusiveRange(2, 5));
      expect(c.speed, lessThanOrEqualTo(0.16));
      expect(c.spawnMs, greaterThanOrEqualTo(750));
      expect(c.hearts, 3);
    }
    expect(levelConfig(50).kindCount, greaterThan(levelConfig(1).kindCount));
    expect(levelConfig(50).speed, greaterThan(levelConfig(1).speed));
  });

  test('orders use valid kinds; serveItem removes only matches', () {
    final rng = Random(7);
    for (var l in [1, 9, 25, 80]) {
      final cfg = levelConfig(l);
      final order = generateOrder(rng, cfg);
      expect(order.length, cfg.itemsPerOrder);
      expect(order.every((k) => k >= 0 && k < cfg.kindCount), isTrue);
      final after = serveItem(order, order.first);
      expect(after!.length, order.length - 1);
    }
    expect(serveItem([0, 1], 5), isNull);
  });

  test('spawn guarantee: needed kinds appear often (level winnable)', () {
    final rng = Random(3);
    final cfg = levelConfig(30);
    var needed = 0;
    for (var i = 0; i < 2000; i++) {
      if (spawnKind(rng, cfg, [2]) == 2) needed++;
    }
    expect(needed, greaterThan(900)); // ~55% + random share
  });

  test('stars', () {
    expect(starsFor(heartsLeft: 3, mistakes: 0), 3);
    expect(starsFor(heartsLeft: 2, mistakes: 2), 2);
    expect(starsFor(heartsLeft: 1, mistakes: 5), 1);
  });
}
