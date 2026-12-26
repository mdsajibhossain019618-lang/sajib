// Castle Brick Sort pure logic: stack-sort towers of coloured bricks.
//
// A level starts from the solved castle (each tower one colour, plus
// two empty towers) and is scrambled with REVERSE moves only: split a
// tower's top same-colour group and lay part of it on a tower whose
// top is a different colour (or empty). Every such scramble step is
// exactly undoable by one legal forward move, so every generated
// level is guaranteed solvable by construction — no solver needed.
import 'dart:math';

const int kCapacity = 4;
const List<String> kBrickNames = [
  'Ruby',
  'Sapphire',
  'Emerald',
  'Amber',
  'Amethyst',
  'Turquoise',
  'Rose Quartz',
];

class LevelSpec {
  const LevelSpec(this.level, this.colours, this.scrambleMoves, this.moveLimit);
  final int level;
  final int colours;
  final int scrambleMoves;
  final int moveLimit;
}

LevelSpec specForLevel(int level) {
  final colours = min(7, 4 + (level - 1) ~/ 6); // 4 -> 7 colours
  final scramble = min(46, 10 + level); // deeper scramble as levels rise
  // Generous but finite: about 3x the scramble depth plus slack, so a
  // careful player always finishes and careless play can still lose.
  final limit = scramble * 3 + 24;
  return LevelSpec(level, colours, scramble, limit);
}

/// Towers bottom-to-top; each entry is a colour index.
List<List<int>> generateLevel(int level) {
  final spec = specForLevel(level);
  final rng = Random(0xCA571E + level * 7919);
  for (var attempt = 0; attempt < 200; attempt++) {
    final towers = <List<int>>[
      for (var c = 0; c < spec.colours; c++) List<int>.generate(kCapacity, (_) => c),
      <int>[],
      <int>[],
    ];
    var lastFrom = -1, lastTo = -1;
    var done = 0;
    var guard = 0;
    while (done < spec.scrambleMoves && guard++ < spec.scrambleMoves * 60) {
      final from = rng.nextInt(towers.length);
      final to = rng.nextInt(towers.length);
      if (from == to) continue;
      if (from == lastTo && to == lastFrom) continue; // no instant undo
      final src = towers[from];
      final dst = towers[to];
      if (src.isEmpty || dst.length >= kCapacity) continue;
      final colour = src.last;
      if (dst.isNotEmpty && dst.last == colour) continue;
      // Split the top group: take 1..group, but if taking the whole
      // group would leave src empty or same-colour-topped it is still
      // a valid reverse move; keep at least the forward move legal:
      // forward, the moved bricks must land back on src (top != colour
      // or empty) — guaranteed by the dst check above in reverse.
      var group = 0;
      for (var i = src.length - 1; i >= 0 && src[i] == colour; i--) {
        group++;
      }
      final space = kCapacity - dst.length;
      final maxTake = min(group, space);
      // Prefer partial splits for a richer scramble.
      var take = maxTake == 1 ? 1 : 1 + rng.nextInt(maxTake);
      // Undo legality: taking the WHOLE top group is only reversible
      // if the tower is nothing but that group (else the bricks could
      // not legally move back onto a different-colour top).
      if (take == group && src.length > group) {
        if (group == 1) continue;
        take = group - 1;
      }
      // Avoid trivially splitting a full uniform tower into an empty
      // tower by the whole group (that just relocates a solved tower).
      if (take == kCapacity && dst.isEmpty) continue;
      for (var i = 0; i < take; i++) {
        dst.add(src.removeLast());
      }
      lastFrom = from;
      lastTo = to;
      done++;
    }
    if (done < min(spec.scrambleMoves, 18)) continue;
    if (isWon(towers)) continue;
    // Require real mixing: at least half the colour towers mixed.
    final mixed = towers.where((t) => t.toSet().length > 1).length;
    if (mixed < max(2, spec.colours ~/ 2)) continue;
    towers.shuffle(rng);
    return towers;
  }
  // Deterministic fallback (cyclic pattern, solvable by hand).
  final n = spec.colours;
  return [
    for (var c = 0; c < n; c++) [c, c, c, (c + 1) % n],
    <int>[],
    <int>[],
  ];
}

int topGroupSize(List<int> tower) {
  if (tower.isEmpty) return 0;
  var n = 0;
  for (var i = tower.length - 1; i >= 0 && tower[i] == tower.last; i--) {
    n++;
  }
  return n;
}

bool isTowerDone(List<int> tower) =>
    tower.length == kCapacity && tower.toSet().length == 1;

bool isWon(List<List<int>> towers) =>
    towers.every((t) => t.isEmpty || isTowerDone(t));

/// How many bricks a legal move from [from] to [to] would carry
/// (0 = illegal). A move lifts the top same-colour group (as much as
/// fits) onto an empty tower or a matching top colour.
int movableCount(List<List<int>> towers, int from, int to) {
  if (from == to) return 0;
  final src = towers[from];
  final dst = towers[to];
  if (src.isEmpty || dst.length >= kCapacity) return 0;
  if (isTowerDone(src)) return 0; // finished towers stay finished
  if (dst.isNotEmpty && dst.last != src.last) return 0;
  return min(topGroupSize(src), kCapacity - dst.length);
}

/// Apply a move; returns bricks moved (0 if illegal, state untouched).
int applyMove(List<List<int>> towers, int from, int to) {
  final n = movableCount(towers, from, to);
  for (var i = 0; i < n; i++) {
    towers[to].add(towers[from].removeLast());
  }
  return n;
}

/// A helpful legal move (from, to), or null. Prefers completing a
/// tower, then matching onto a partial tower, then freeing a mixed
/// tower into an empty one.
(int, int)? findHint(List<List<int>> towers) {
  (int, int)? best;
  var bestScore = -1;
  for (var f = 0; f < towers.length; f++) {
    for (var t = 0; t < towers.length; t++) {
      final n = movableCount(towers, f, t);
      if (n == 0) continue;
      var score = 0;
      if (towers[t].isNotEmpty) score += 10 + n;
      if (towers[t].length + n == kCapacity) score += 50;
      if (towers[f].length == n) score += 5; // empties the source
      if (towers[t].isEmpty && towers[f].toSet().length == 1) {
        score -= 20; // pointless relocation
      }
      if (score > bestScore) {
        bestScore = score;
        best = (f, t);
      }
    }
  }
  return bestScore < 0 ? null : best;
}

bool hasAnyMove(List<List<int>> towers) => findHint(towers) != null;

List<List<int>> copyTowers(List<List<int>> towers) =>
    [for (final t in towers) List<int>.of(t)];
