// Sushi Train level logic (pure Dart, unit-tested).
// Conveyor belt-e plate ashe; customer order-er sushi tap kore serve.
import 'dart:math';

class SushiKind {
  const SushiKind(this.name, this.emoji, this.topColor, this.accent);
  final String name;
  final String emoji;
  final int topColor; // ARGB
  final int accent;
}

const kSushiKinds = <SushiKind>[
  SushiKind('Salmon Nigiri', '🍣', 0xFFFF8A65, 0xFFFF5722),
  SushiKind('Tuna Nigiri', '🐟', 0xFFE53935, 0xFFB71C1C),
  SushiKind('Shrimp', '🍤', 0xFFFFB74D, 0xFFF57C00),
  SushiKind('Rice Ball', '🍙', 0xFF37474F, 0xFF102027),
  SushiKind('Egg Tamago', '🍳', 0xFFFFD54F, 0xFFFFA000),
  SushiKind('Octopus', '🐙', 0xFFBA68C8, 0xFF7B1FA2),
  SushiKind('Crab Roll', '🦀', 0xFFFF7043, 0xFFD84315),
  SushiKind('Squid', '🦑', 0xFFF8BBD0, 0xFFEC407A),
];

class SushiLevel {
  const SushiLevel({
    required this.level,
    required this.ordersToServe,
    required this.kindCount,
    required this.itemsPerOrder,
    required this.speed, // belt fraction per second
    required this.spawnMs,
    required this.hearts,
  });
  final int level;
  final int ordersToServe;
  final int kindCount;
  final int itemsPerOrder;
  final double speed;
  final int spawnMs;
  final int hearts;
}

/// Unlimited level, dhire dhire kothin: beshi order, beshi rokom,
/// belt druto. Kintu spawn guarantee thakay prottek level jeta jay.
SushiLevel levelConfig(int level) {
  final l = max(1, level);
  final tier = (l - 1) ~/ 10; // proti 10 level-e ek dhap
  return SushiLevel(
    level: l,
    ordersToServe: min(4 + tier + (l % 3), 14),
    kindCount: min(3 + tier, kSushiKinds.length),
    itemsPerOrder: min(2 + (tier ~/ 2) + (l % 2), 5),
    speed: min(0.055 + tier * 0.012 + (l % 10) * 0.002, 0.16),
    spawnMs: max(1500 - tier * 130, 750),
    hearts: 3,
  );
}

/// Customer order: kind index-er list (repeat thakte pare).
List<int> generateOrder(Random rng, SushiLevel cfg) =>
    List.generate(cfg.itemsPerOrder, (_) => rng.nextInt(cfg.kindCount));

/// Plate spawn: 55% somoy order-e lagbe emon sushi, nahole random.
/// Tai dorkari plate belt-e astey thake — level kokhono atke na.
int spawnKind(Random rng, SushiLevel cfg, List<int> remainingOrder) {
  if (remainingOrder.isNotEmpty && rng.nextDouble() < 0.55) {
    return remainingOrder[rng.nextInt(remainingOrder.length)];
  }
  return rng.nextInt(cfg.kindCount);
}

/// Order theke ekta item serve hole baki list; na mille null.
List<int>? serveItem(List<int> remainingOrder, int kind) {
  final i = remainingOrder.indexOf(kind);
  if (i < 0) return null;
  return [...remainingOrder]..removeAt(i);
}

int starsFor({required int heartsLeft, required int mistakes}) {
  if (mistakes == 0 && heartsLeft >= 3) return 3;
  if (mistakes <= 2) return 2;
  return 1;
}
