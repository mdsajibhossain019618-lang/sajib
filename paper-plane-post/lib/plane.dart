// Paper Plane Post core logic (pure Dart, unit-tested).
import 'dart:math';

class LevelSpec {
  const LevelSpec(this.level, this.rings, this.speed, this.ringRadius,
      this.wind, this.seconds, this.cloudChance);
  final int level;
  final int rings; // target rings to fly through
  final double speed; // world scroll px/sec (logical)
  final double ringRadius;
  final double wind; // vertical wind strength
  final int seconds;
  final double cloudChance;
}

/// Unlimited levels, gradually harder with fair caps: more rings,
/// faster scroll, smaller rings, stronger wind, more storm clouds.
LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final rings = min(8 + (l - 1), 30);
  final speed = min(150.0 + (l - 1) * 6, 320.0);
  final radius = max(58.0 - (l - 1) * 1.2, 38.0);
  final wind = min((l - 1) * 6.0, 90.0);
  final seconds = rings * 6 + 30;
  final cloud = min(0.18 + (l - 1) * 0.02, 0.55);
  return LevelSpec(l, rings, speed, radius, wind, seconds, cloud);
}

/// True when the plane centre passes inside the ring opening.
bool throughRing(double planeY, double ringY, double radius) =>
    (planeY - ringY).abs() <= radius * 0.82;

/// Score banked AFTER the ring burst animation, combo x1..x5.
int ringScore(int combo) => 100 * combo.clamp(1, 5);

int letterScore(bool golden) => golden ? 150 : 50;

/// Next combo after a clean ring; a miss/crash resets to 1.
int nextCombo(int combo, bool clean) => clean ? min(combo + 1, 5) : 1;
