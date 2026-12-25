import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:pizza_topping_rush/pizza.dart';

void main() {
  test('scaling capped', () {
    for (final lv in [1, 10, 50, 200]) {
      final s = specForLevel(lv);
      expect(s.orders, inInclusiveRange(3, 12));
      expect(s.kinds, inInclusiveRange(3, 8));
      expect(s.perOrder, inInclusiveRange(4, 14));
      expect(s.seconds, greaterThanOrEqualTo(60));
    }
  });
  test('order completable by wanted toppings', () {
    final rng = Random(3);
    for (var lv = 1; lv <= 100; lv++) {
      final o = generateOrder(lv, rng);
      expect(o.totalNeed, specForLevel(lv).perOrder);
      var guard = 0;
      while (!o.complete && guard++ < 100) {
        for (final t in o.need.keys) {
          if (o.wants(t)) { o.placed[t] = (o.placed[t] ?? 0) + 1; break; }
        }
      }
      expect(o.complete, isTrue);
    }
  });
  test('wrong topping not wanted', () {
    final o = Order({0: 2});
    expect(o.wants(0), isTrue);
    expect(o.wants(1), isFalse);
    o.placed[0] = 2;
    expect(o.complete, isTrue);
    expect(o.wants(0), isFalse);
  });
}
