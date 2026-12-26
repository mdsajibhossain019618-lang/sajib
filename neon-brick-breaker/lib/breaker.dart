// Neon Brick Breaker core logic (pure Dart, unit-tested).
import 'dart:math';

class LevelSpec {
  const LevelSpec(this.rows, this.cols, this.speed, this.seconds, this.maxHp);
  final int rows, cols, seconds, maxHp;
  final double speed;
  int get bricks => rows * cols;
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  return LevelSpec(
    min(4 + (l - 1) ~/ 3, 8),
    7,
    min(255.0 + (l - 1) * 7, 430),
    max(75, 150 - (l - 1) * 2),
    min(1 + (l - 1) ~/ 4, 4),
  );
}

/// Brick HP pattern: tougher bricks appear gradually, capped by spec.
int brickHp(int level, int row, int col) {
  final spec = specForLevel(level);
  if (spec.maxHp == 1) return 1;
  final v = (row * 3 + col * 2 + level) % 7;
  if (v == 0) return spec.maxHp;
  if (v <= 2) return min(2, spec.maxHp);
  return 1;
}

int brickScore(int combo) => 50 * combo.clamp(1, 5);
int nextCombo(int combo, bool broke) =>
    broke ? min(combo + 1, 5) : 1;

/// Paddle bounce: offset -1..1 across paddle -> angle factor.
double bounceVx(double offset, double speed) =>
    offset.clamp(-1, 1) * speed * 0.82;
