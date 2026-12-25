// Fruit Slice Stand level rules + slice geometry (pure, tested).
import 'dart:math';

class LevelConfig {
  const LevelConfig(this.target, this.seconds, this.spawnEvery,
      this.bombChance, this.speed);
  final int target; // fruits to slice
  final int seconds;
  final double spawnEvery; // seconds between tosses
  final double bombChance; // 0..1
  final double speed; // toss velocity multiplier
}

LevelConfig levelConfig(int level) {
  final l = max(1, level);
  return LevelConfig(
    min(12 + (l - 1) * 3, 90),
    max(75 - (l - 1), 45),
    max(1.15 - (l - 1) * 0.045, 0.45),
    min(0.08 + (l - 1) * 0.012, 0.30),
    min(1.0 + (l - 1) * 0.03, 1.7),
  );
}

/// Distance from point [p] to segment [a]-[b] (all as (x,y) records).
double segmentDistance((double, double) p, (double, double) a,
    (double, double) b) {
  final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0
      ? 0.0
      : ((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  final cx = a.$1 + t * dx, cy = a.$2 + t * dy;
  return sqrt(pow(p.$1 - cx, 2) + pow(p.$2 - cy, 2));
}

bool bladeHits((double, double) centre, double radius,
        (double, double) a, (double, double) b) =>
    segmentDistance(centre, a, b) <= radius;

/// Combo multiplier: 3+ in one swipe chain pays extra.
int comboBonus(int chain) => chain >= 3 ? (chain - 2) * 5 : 0;
