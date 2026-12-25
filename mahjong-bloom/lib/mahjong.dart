// Mahjong Bloom core logic (pure Dart, unit-tested).
//
// Board: layered tiles on an integer grid. A tile is FREE when no tile
// sits on top of it and its left OR right side is open. Only free
// tiles can be matched in pairs.
//
// Guaranteed solvable: faces are assigned by REVERSE pair placement —
// repeatedly pick two currently-free tiles, give them the same face
// and remove them from the working set. Playing those pairs back in
// the same order always clears the board, so every level is solvable.
import 'dart:math';

class TilePos {
  const TilePos(this.x, this.y, this.z);
  final int x;
  final int y;
  final int z; // layer, 0 = bottom
  @override
  bool operator ==(Object other) =>
      other is TilePos && x == other.x && y == other.y && z == other.z;
  @override
  int get hashCode => Object.hash(x, y, z);
  @override
  String toString() => '($x,$y,$z)';
}

class Tile {
  Tile(this.id, this.pos, this.face);
  final int id;
  final TilePos pos;
  int face;
  bool removed = false;
}

/// Face symbols (garden theme) + accent colour index per face.
const List<String> kFaces = [
  '🌸',
  '🌺',
  '🌻',
  '🌷',
  '🍀',
  '🎋',
  '🦋',
  '🐝',
  '🍑',
  '🍇',
  '🍓',
  '🍒',
  '🌙',
  '⭐',
  '💎',
  '🔔',
  '🏮',
  '🎐',
  '🍋',
  '🍊',
  '🥝',
  '🫐',
  '🌿',
  '🪷',
];

class LevelSpec {
  const LevelSpec(this.level, this.cols, this.rows, this.pairs, this.faceKinds,
      this.seconds);
  final int level;
  final int cols;
  final int rows;
  final int pairs;
  final int faceKinds;
  final int seconds;
  int get tiles => pairs * 2;
}

/// Levels get harder: more tiles/pairs, more face kinds, less time
/// per pair. Board size caps for phone screens; after that face
/// variety and the clock keep tightening. Unlimited levels.
LevelSpec specForLevel(int level) {
  final l = max(1, level);
  // (cols, rows, pairs) tiers
  const tiers = [
    (8, 4, 20), // 40 tiles
    (8, 5, 29), // 58
    (9, 6, 46), // 92
    (10, 6, 52), // 104
    (10, 7, 66), // 132
  ];
  final tier = tiers[min(tiers.length - 1, (l - 1) ~/ 3)];
  // Within a tier, grow a little every level via extra top tiles.
  final extra = l <= 15 ? (l - 1) % 3 * 2 : 4;
  final pairs = tier.$3 + extra;
  final faceKinds = min(kFaces.length, 8 + l);
  final perPair = max(4.2, 8.0 - l * 0.12);
  final seconds = (pairs * perPair).round();
  return LevelSpec(l, tier.$1, tier.$2, pairs, faceKinds, seconds);
}

/// Layered layout positions: full base rectangle, then inset
/// rectangles stacked on top, until [count] positions exist.
List<TilePos> layoutPositions(int cols, int rows, int count) {
  final out = <TilePos>[];
  var z = 0;
  while (out.length < count) {
    final insetX = z;
    final w = cols - insetX * 2;
    // Height shrinks every two layers so the mound stays broad.
    final h = max(1, rows - 2 * ((z + 1) ~/ 2));
    final insetY = (rows - h) ~/ 2;
    if (w <= 0) break;
    final layer = <TilePos>[
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++) TilePos(insetX + x, insetY + y, z),
    ];
    // Take from the centre outwards for partial top layers so the
    // stack looks like a garden mound, not a corner pile.
    layer.sort((a, b) {
      double d(TilePos p) =>
          pow(p.x - (cols - 1) / 2, 2).toDouble() +
          pow(p.y - (rows - 1) / 2, 2).toDouble();
      return d(a).compareTo(d(b));
    });
    for (final p in layer) {
      if (out.length >= count) break;
      out.add(p);
    }
    z++;
    if (z > 6) break;
  }
  return out;
}

/// Is [t] free among [tiles] (ignoring removed)? Free = nothing on
/// top, and left or right neighbour slot empty.
bool isFree(Tile t, Iterable<Tile> tiles) {
  if (t.removed) return false;
  var leftBlocked = false;
  var rightBlocked = false;
  for (final o in tiles) {
    if (o.removed || identical(o, t)) continue;
    if (o.pos.z > t.pos.z && o.pos.x == t.pos.x && o.pos.y == t.pos.y) {
      return false; // covered from above
    }
    if (o.pos.z == t.pos.z && o.pos.y == t.pos.y) {
      if (o.pos.x == t.pos.x - 1) leftBlocked = true;
      if (o.pos.x == t.pos.x + 1) rightBlocked = true;
    }
  }
  return !leftBlocked || !rightBlocked;
}

/// All currently matchable free pairs (same face, both free).
List<(Tile, Tile)> availablePairs(List<Tile> tiles) {
  final free = tiles.where((t) => isFree(t, tiles)).toList();
  final pairs = <(Tile, Tile)>[];
  for (var i = 0; i < free.length; i++) {
    for (var j = i + 1; j < free.length; j++) {
      if (free[i].face == free[j].face) pairs.add((free[i], free[j]));
    }
  }
  return pairs;
}

/// Assign faces to [positions] by reverse pair placement.
/// Returns face per position index, plus the guaranteed solution
/// order (pairs of indices). Retries internally if a random walk
/// paints itself into a corner.
({List<int> faces, List<(int, int)> solution}) assignFaces(
    List<TilePos> positions, int faceKinds, Random rng) {
  assert(positions.length.isEven);
  for (var attempt = 0; attempt < 200; attempt++) {
    final work = [
      for (var i = 0; i < positions.length; i++) Tile(i, positions[i], -1)
    ];
    final faces = List<int>.filled(positions.length, -1);
    final solution = <(int, int)>[];
    var pairIndex = 0;
    var stuck = false;
    while (work.any((t) => !t.removed)) {
      final free = work.where((t) => isFree(t, work)).toList();
      if (free.length < 2) {
        stuck = true;
        break;
      }
      free.shuffle(rng);
      // Prefer pairs that are not stacked on each other and spread
      // across the board, for a nicer puzzle.
      var a = free[0];
      var b = free[1];
      for (final cand in free.skip(1)) {
        if ((cand.pos.x - a.pos.x).abs() + (cand.pos.y - a.pos.y).abs() >= 2) {
          b = cand;
          break;
        }
      }
      final face = pairIndex % faceKinds;
      faces[a.id] = face;
      faces[b.id] = face;
      a.removed = true;
      b.removed = true;
      solution.add((a.id, b.id));
      pairIndex++;
    }
    if (!stuck) {
      // Shuffle which face kind each pair got so kinds are not in a
      // predictable order across the board.
      final perm = List.generate(faceKinds, (i) => i)..shuffle(rng);
      return (
        faces: [for (final f in faces) perm[f]],
        solution: solution,
      );
    }
  }
  throw StateError('Could not generate a solvable board');
}

/// Build a fresh board for [level].
({List<Tile> tiles, LevelSpec spec, List<(int, int)> solution}) buildBoard(
    int level,
    {int? seed}) {
  final spec = specForLevel(level);
  final rng =
      Random(seed ?? (level * 7919 + DateTime.now().microsecondsSinceEpoch));
  final positions = layoutPositions(spec.cols, spec.rows, spec.tiles);
  final assigned = assignFaces(positions, spec.faceKinds, rng);
  final tiles = [
    for (var i = 0; i < positions.length; i++)
      Tile(i, positions[i], assigned.faces[i])
  ];
  return (tiles: tiles, spec: spec, solution: assigned.solution);
}

/// Re-assign faces of the remaining tiles (shuffle power-up),
/// keeping the board guaranteed solvable from here.
void shuffleRemaining(List<Tile> tiles, int faceKinds, Random rng) {
  final remaining = tiles.where((t) => !t.removed).toList();
  if (remaining.length < 2) return;
  final assigned =
      assignFaces([for (final t in remaining) t.pos], faceKinds, rng);
  for (var i = 0; i < remaining.length; i++) {
    remaining[i].face = assigned.faces[i];
  }
}

/// Combo scoring: quick successive matches multiply. [combo] is the
/// current streak (1 = first match). Score lands after the vanish
/// animation in the UI; this is the pure amount.
int comboScore(int combo) => 100 + (max(1, combo) - 1) * 50;

/// Next combo streak given seconds since the last match.
int nextCombo(int combo, double secondsSinceLast) =>
    secondsSinceLast <= 4.0 ? combo + 1 : 1;
