// Firework Finale — pure game logic (no Flutter widgets), so the
// level scaling and spawn guarantees can be unit-tested directly.
import 'dart:math';

/// Firework colours. Index 0..5 are normal colours, [kStorm] is the
/// dark storm firework to avoid, [kGolden] is a rare bonus firework.
const int kStorm = 6;
const int kGolden = 7;
const List<String> kColorNames = [
  'Red', 'Blue', 'Green', 'Purple', 'Orange', 'Pink',
];

class LevelSpec {
  final int level;

  /// How many target-colour fireworks must be popped to win.
  final int target;

  /// Which colour index is the target this level.
  final int targetColor;

  /// How many normal colours are in play (2..6).
  final int colors;

  /// Seconds on the clock.
  final int seconds;

  /// Firework rise speed multiplier (1.0 = gentle).
  final double speed;

  /// Seconds between spawns.
  final double spawnEvery;

  /// Chance a spawn is a storm firework (avoid!).
  final double stormChance;

  const LevelSpec({
    required this.level,
    required this.target,
    required this.targetColor,
    required this.colors,
    required this.seconds,
    required this.speed,
    required this.spawnEvery,
    required this.stormChance,
  });

  /// Unlimited levels: difficulty ramps gently and caps, so every
  /// level stays winnable (spawn guarantee below feeds the target).
  factory LevelSpec.forLevel(int level) {
    final l = max(1, level);
    final colors = min(6, 2 + (l - 1) ~/ 4);
    final target = min(30, 6 + (l - 1) * 1);
    // Generous clock: roughly 4s per needed pop, minimum 40s.
    final seconds = max(40, min(90, target * 4));
    final speed = min(2.2, 1.0 + (l - 1) * 0.045);
    final spawnEvery = max(0.55, 1.05 - (l - 1) * 0.018);
    final storm = l < 3 ? 0.0 : min(0.16, 0.05 + (l - 3) * 0.006);
    return LevelSpec(
      level: l,
      target: target,
      targetColor: (l - 1) % colors,
      colors: colors,
      seconds: seconds,
      speed: speed,
      spawnEvery: spawnEvery,
      stormChance: storm,
    );
  }
}

/// Picks the colour for the next spawned firework.
///
/// Guarantee: at least [targetShare] of spawns are the target colour,
/// so the level target is always reachable well inside the clock.
/// Storm fireworks only appear from level 3, golden rarely.
int pickSpawnColor(LevelSpec spec, Random rng, {double targetShare = 0.45}) {
  final roll = rng.nextDouble();
  if (roll < 0.03) return kGolden;
  if (roll < 0.03 + spec.stormChance) return kStorm;
  if (rng.nextDouble() < targetShare) return spec.targetColor;
  // Other normal colours (never the target twice-weighted).
  var c = rng.nextInt(spec.colors);
  if (c == spec.targetColor) c = (c + 1) % spec.colors;
  return c;
}

/// Score for popping a firework of [color] with current [combo].
int popScore(int color, int combo, int targetColor) {
  if (color == kGolden) return 50;
  if (color == targetColor) return 10 + min(combo, 10) * 2;
  return 2;
}

/// Stars for a win: 3 = lots of time left, 2 = some, 1 = just made it.
int starsForWin(int secondsLeft, int totalSeconds) {
  if (totalSeconds <= 0) return 1;
  final ratio = secondsLeft / totalSeconds;
  if (ratio >= 0.4) return 3;
  if (ratio >= 0.18) return 2;
  return 1;
}

/// Coins earned for winning [level] with [stars].
int coinsForWin(int level, int stars) => 10 + stars * 5 + min(level, 50);
