// Safari Photo Snap level logic (pure Dart, unit-tested).
//
// Each level hides a set of target animals in a savanna grid full of
// decoy animals. The player taps a tile to snap a photo: a target is
// collected, anything else wastes one film shot. Collect every target
// before the film runs out to win. Generation is deterministic per
// level and always places exactly the promised number of targets, so
// every level is winnable.
import 'dart:math';

class Animal {
  const Animal(this.name, this.emoji, this.color);
  final String name;
  final String emoji;
  final int color; // ARGB disc colour behind the animal
}

const List<Animal> kAnimals = [
  Animal('Lion', '🦁', 0xFFF6B73C),
  Animal('Elephant', '🐘', 0xFF9DB2CE),
  Animal('Giraffe', '🦒', 0xFFF2C14E),
  Animal('Zebra', '🦓', 0xFFE8E4DA),
  Animal('Hippo', '🦛', 0xFFB08CC6),
  Animal('Rhino', '🦏', 0xFFA8B5A0),
  Animal('Monkey', '🐒', 0xFFC98A5A),
  Animal('Flamingo', '🦩', 0xFFF49AC1),
  Animal('Cheetah', '🐆', 0xFFE8B04B),
  Animal('Buffalo', '🐃', 0xFF8A7B68),
  Animal('Crocodile', '🐊', 0xFF7FB069),
  Animal('Ostrich', '🦤', 0xFFD9C7A7),
  Animal('Parrot', '🦜', 0xFF5FB878),
  Animal('Turtle', '🐢', 0xFF6FA287),
  Animal('Fox', '🦊', 0xFFE07A3F),
  Animal('Owl', '🦉', 0xFFA67C52),
];

class SafariLevel {
  const SafariLevel({
    required this.level,
    required this.cols,
    required this.rows,
    required this.tiles,
    required this.targets,
    required this.film,
  });

  final int level;
  final int cols;
  final int rows;

  /// Animal index per tile, row-major, length cols*rows.
  final List<int> tiles;

  /// animalIndex -> how many photos of it the player must snap.
  final Map<int, int> targets;

  /// Total photo shots allowed (targets + spare film).
  final int film;

  int get targetTotal => targets.values.fold(0, (a, b) => a + b);
}

/// Difficulty curve: grid, target kinds and spare film scale with the
/// level, then recycle with tighter film so levels never end.
SafariLevel generateLevel(int level) {
  final rng = Random(39000 + level * 7919);
  final cycle = (level - 1) ~/ 60; // every 60 levels film gets tighter
  final step = (level - 1) % 60;

  final cols = step < 6 ? 4 : (step < 24 ? 5 : 6);
  final rows = step < 6 ? 5 : (step < 24 ? 6 : 7);
  final kinds = step < 4 ? 1 : (step < 14 ? 2 : (step < 34 ? 3 : 4));
  final perKind = 2 + (step ~/ 12); // 2..6 photos per kind
  final spare = max(2, 7 - (step ~/ 10) - cycle);

  // Pick distinct target kinds.
  final pool = List<int>.generate(kAnimals.length, (i) => i)..shuffle(rng);
  final targetKinds = pool.take(kinds).toList();
  final targets = <int, int>{for (final k in targetKinds) k: perKind};
  final targetTotal = kinds * perKind;

  final total = cols * rows;
  final tiles = List<int>.filled(total, 0);
  // Decoys: any animal except targets, so a tapped target is always
  // a real find and the promised counts are exact.
  final decoys = pool.skip(kinds).toList();
  for (var i = 0; i < total; i++) {
    tiles[i] = decoys[rng.nextInt(decoys.length)];
  }
  // Place targets on distinct random tiles.
  final spots = List<int>.generate(total, (i) => i)..shuffle(rng);
  var at = 0;
  for (final kind in targetKinds) {
    for (var n = 0; n < perKind; n++) {
      tiles[spots[at++]] = kind;
    }
  }

  return SafariLevel(
    level: level,
    cols: cols,
    rows: rows,
    tiles: tiles,
    targets: targets,
    film: targetTotal + spare,
  );
}

/// Stars for a win: 3 if no film wasted, 2 if a little, else 1.
int starsFor({required int filmLeft, required int spare}) {
  if (filmLeft >= spare) return 3;
  if (filmLeft >= (spare / 2).ceil()) return 2;
  return 1;
}
