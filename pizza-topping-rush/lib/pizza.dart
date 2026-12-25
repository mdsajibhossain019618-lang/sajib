// Pizza Topping Rush core logic: order-ticket topping matching.
// Each order asks for exact topping counts; tap tray toppings to
// place them on the pizza, then BAKE. Wrong topping = heart loss.
import 'dart:math';

class Topping {
  const Topping(this.name, this.emoji);
  final String name;
  final String emoji;
}

const kToppings = <Topping>[
  Topping('Pepperoni', 'pepperoni'),
  Topping('Mushroom', 'mushroom'),
  Topping('Pepper', 'pepper'),
  Topping('Onion', 'onion'),
  Topping('Olive', 'olive'),
  Topping('Basil', 'basil'),
  Topping('Corn', 'corn'),
  Topping('Chili', 'chili'),
];

class Order {
  Order(this.need);
  final Map<int, int> need; // topping index -> count needed
  final Map<int, int> placed = {};
  int get totalNeed => need.values.fold(0, (a, b) => a + b);
  int get totalPlaced => placed.values.fold(0, (a, b) => a + b);
  bool get complete =>
      need.entries.every((e) => (placed[e.key] ?? 0) >= e.value);
  bool wants(int t) => (placed[t] ?? 0) < (need[t] ?? 0);
  int remainingOf(int t) => max(0, (need[t] ?? 0) - (placed[t] ?? 0));
}

class LevelSpec {
  const LevelSpec(this.orders, this.kinds, this.perOrder, this.seconds);
  final int orders;
  final int kinds;
  final int perOrder; // toppings per pizza
  final int seconds;
}

LevelSpec specForLevel(int level) {
  final orders = min(3 + (level - 1) ~/ 3, 12);
  final kinds = min(3 + (level - 1) ~/ 4, kToppings.length);
  final perOrder = min(4 + (level - 1) ~/ 2, 14);
  final seconds = max<int>(60, orders * perOrder * 4 - min(level, 50));
  return LevelSpec(orders, kinds, perOrder, seconds);
}

Order generateOrder(int level, Random rng) {
  final spec = specForLevel(level);
  final need = <int, int>{};
  for (var i = 0; i < spec.perOrder; i++) {
    final t = rng.nextInt(spec.kinds);
    need[t] = (need[t] ?? 0) + 1;
  }
  return Order(need);
}
