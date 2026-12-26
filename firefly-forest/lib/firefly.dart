// Firefly Forest core logic: watch the glowing sequence, tap it back.
import 'dart:math';

class LevelSpec {
  const LevelSpec(this.fireflies, this.sequence, this.seconds, this.stepMs);
  final int fireflies, sequence, seconds, stepMs;
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final fireflies = min(9, 6 + (l - 1) ~/ 4);
  final sequence = min(14, 3 + (l - 1) ~/ 2 + (l > 20 ? 1 : 0));
  final seconds = max(35, 75 - l);
  final stepMs = max(360, 760 - (l - 1) * 18);
  return LevelSpec(fireflies, sequence, seconds, stepMs);
}

List<int> makeSequence(int level, int count, int length, {int seed = 0}) {
  final rng = Random(level * 7919 + seed * 104729 + 24);
  final out = <int>[];
  while (out.length < length) {
    final n = rng.nextInt(count);
    if (out.isEmpty || out.last != n) out.add(n);
  }
  return out;
}

int nextCombo(int combo, bool good) => good ? min(5, combo + 1) : 1;
int tapScore(int combo) => 40 * combo;
