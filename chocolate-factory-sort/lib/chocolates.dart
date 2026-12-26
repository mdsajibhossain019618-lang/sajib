// Chocolate Factory Sort pure logic: stack-sort jars of coloured chocolates.
//
// A level starts from the solved factory batch (each jar one colour, plus
// two empty jars) and is scrambled with REVERSE moves only: split a
// jar's top same-colour group and lay part of it on a jar whose
// top is a different colour (or empty). Every such scramble step is
// exactly undoable by one legal forward move, so every generated
// level is guaranteed solvable by construction — no solver needed.
import 'dart:math';

const int kCapacity = 4;
const List<String> kBrickNames = [
  'Dark',
  'Caramel',
  'White',
  'Strawberry',
  'Mint',
  'Blueberry',
  'Grape',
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
    final jars = <List<int>>[
      for (var c = 0; c < spec.colours; c++) List<int>.generate(kCapacity, (_) => c),
      <int>[],
      <int>[],
    ];
    var lastFrom = -1, lastTo = -1;
    var done = 0;
    var guard = 0;
    while (done < spec.scrambleMoves && guard++ < spec.scrambleMoves * 60) {
      final from = rng.nextInt(jars.length);
      final to = rng.nextInt(jars.length);
      if (from == to) continue;
      if (from == lastTo && to == lastFrom) continue; // no instant undo
      final src = jars[from];
      final dst = jars[to];
      if (src.isEmpty || dst.length >= kCapacity) continue;
      final colour = src.last;
      if (dst.isNotEmpty && dst.last == colour) continue;
      // Split the top group: take 1..group, but if taking the whole
      // group would leave src empty or same-colour-topped it is still
      // a valid reverse move; keep at least the forward move legal:
      // forward, the moved chocolates must land back on src (top != colour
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
      // if the jar is nothing but that group (else the chocolates could
      // not legally move back onto a different-colour top).
      if (take == group && src.length > group) {
        if (group == 1) continue;
        take = group - 1;
      }
      // Avoid trivially splitting a full uniform jar into an empty
      // jar by the whole group (that just relocates a solved jar).
      if (take == kCapacity && dst.isEmpty) continue;
      for (var i = 0; i < take; i++) {
        dst.add(src.removeLast());
      }
      lastFrom = from;
      lastTo = to;
      done++;
    }
    if (done < min(spec.scrambleMoves, 18)) continue;
    if (isWon(jars)) continue;
    // Require real mixing: at least half the colour jars mixed.
    final mixed = jars.where((t) => t.toSet().length > 1).length;
    if (mixed < max(2, spec.colours ~/ 2)) continue;
    jars.shuffle(rng);
    return jars;
  }
  // Deterministic fallback (cyclic pattern, solvable by hand).
  final n = spec.colours;
  return [
    for (var c = 0; c < n; c++) [c, c, c, (c + 1) % n],
    <int>[],
    <int>[],
  ];
}

int topGroupSize(List<int> jar) {
  if (jar.isEmpty) return 0;
  var n = 0;
  for (var i = jar.length - 1; i >= 0 && jar[i] == jar.last; i--) {
    n++;
  }
  return n;
}

bool isTowerDone(List<int> jar) =>
    jar.length == kCapacity && jar.toSet().length == 1;

bool isWon(List<List<int>> jars) =>
    jars.every((t) => t.isEmpty || isTowerDone(t));

/// How many chocolates a legal move from [from] to [to] would carry
/// (0 = illegal). A move lifts the top same-colour group (as much as
/// fits) onto an empty jar or a matching top colour.
int movableCount(List<List<int>> jars, int from, int to) {
  if (from == to) return 0;
  final src = jars[from];
  final dst = jars[to];
  if (src.isEmpty || dst.length >= kCapacity) return 0;
  if (isTowerDone(src)) return 0; // finished jars stay finished
  if (dst.isNotEmpty && dst.last != src.last) return 0;
  return min(topGroupSize(src), kCapacity - dst.length);
}

/// Apply a move; returns chocolates moved (0 if illegal, state untouched).
int applyMove(List<List<int>> jars, int from, int to) {
  final n = movableCount(jars, from, to);
  for (var i = 0; i < n; i++) {
    jars[to].add(jars[from].removeLast());
  }
  return n;
}

/// A helpful legal move (from, to), or null. Prefers completing a
/// jar, then matching onto a partial jar, then freeing a mixed
/// jar into an empty one.
(int, int)? findHint(List<List<int>> jars) {
  (int, int)? best;
  var bestScore = -1;
  for (var f = 0; f < jars.length; f++) {
    for (var t = 0; t < jars.length; t++) {
      final n = movableCount(jars, f, t);
      if (n == 0) continue;
      var score = 0;
      if (jars[t].isNotEmpty) score += 10 + n;
      if (jars[t].length + n == kCapacity) score += 50;
      if (jars[f].length == n) score += 5; // empties the source
      if (jars[t].isEmpty && jars[f].toSet().length == 1) {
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

bool hasAnyMove(List<List<int>> jars) => findHint(jars) != null;

List<List<int>> copyTowers(List<List<int>> jars) =>
    [for (final t in jars) List<int>.of(t)];
