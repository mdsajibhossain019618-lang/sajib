// Toy Train Sort pure logic: stack-sort sidings of coloured wagons.
//
// A level starts from the solved train yard (each siding one colour, plus
// two empty sidings) and is scrambled with REVERSE moves only: split a
// siding's top same-colour group and lay part of it on a siding whose
// top is a different colour (or empty). Every such scramble step is
// exactly undoable by one legal forward move, so every generated
// level is guaranteed solvable by construction — no solver needed.
import 'dart:math';

const int kCapacity = 4;
const List<String> kWagonNames = [
  'Red',
  'Blue',
  'Green',
  'Orange',
  'Purple',
  'Teal',
  'Pink',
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

/// Sidings bottom-to-top; each entry is a colour index.
List<List<int>> generateLevel(int level) {
  final spec = specForLevel(level);
  final rng = Random(0xCA571E + level * 7919);
  for (var attempt = 0; attempt < 200; attempt++) {
    final sidings = <List<int>>[
      for (var c = 0; c < spec.colours; c++) List<int>.generate(kCapacity, (_) => c),
      <int>[],
      <int>[],
    ];
    var lastFrom = -1, lastTo = -1;
    var done = 0;
    var guard = 0;
    while (done < spec.scrambleMoves && guard++ < spec.scrambleMoves * 60) {
      final from = rng.nextInt(sidings.length);
      final to = rng.nextInt(sidings.length);
      if (from == to) continue;
      if (from == lastTo && to == lastFrom) continue; // no instant undo
      final src = sidings[from];
      final dst = sidings[to];
      if (src.isEmpty || dst.length >= kCapacity) continue;
      final colour = src.last;
      if (dst.isNotEmpty && dst.last == colour) continue;
      // Split the top group: take 1..group, but if taking the whole
      // group would leave src empty or same-colour-topped it is still
      // a valid reverse move; keep at least the forward move legal:
      // forward, the moved wagons must land back on src (top != colour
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
      // if the siding is nothing but that group (else the wagons could
      // not legally move back onto a different-colour top).
      if (take == group && src.length > group) {
        if (group == 1) continue;
        take = group - 1;
      }
      // Avoid trivially splitting a full uniform siding into an empty
      // siding by the whole group (that just relocates a solved siding).
      if (take == kCapacity && dst.isEmpty) continue;
      for (var i = 0; i < take; i++) {
        dst.add(src.removeLast());
      }
      lastFrom = from;
      lastTo = to;
      done++;
    }
    if (done < min(spec.scrambleMoves, 18)) continue;
    if (isWon(sidings)) continue;
    // Require real mixing: at least half the colour sidings mixed.
    final mixed = sidings.where((t) => t.toSet().length > 1).length;
    if (mixed < max(2, spec.colours ~/ 2)) continue;
    sidings.shuffle(rng);
    return sidings;
  }
  // Deterministic fallback (cyclic pattern, solvable by hand).
  final n = spec.colours;
  return [
    for (var c = 0; c < n; c++) [c, c, c, (c + 1) % n],
    <int>[],
    <int>[],
  ];
}

int topGroupSize(List<int> siding) {
  if (siding.isEmpty) return 0;
  var n = 0;
  for (var i = siding.length - 1; i >= 0 && siding[i] == siding.last; i--) {
    n++;
  }
  return n;
}

bool isSidingDone(List<int> siding) =>
    siding.length == kCapacity && siding.toSet().length == 1;

bool isWon(List<List<int>> sidings) =>
    sidings.every((t) => t.isEmpty || isSidingDone(t));

/// How many wagons a legal move from [from] to [to] would carry
/// (0 = illegal). A move lifts the top same-colour group (as much as
/// fits) onto an empty siding or a matching top colour.
int movableCount(List<List<int>> sidings, int from, int to) {
  if (from == to) return 0;
  final src = sidings[from];
  final dst = sidings[to];
  if (src.isEmpty || dst.length >= kCapacity) return 0;
  if (isSidingDone(src)) return 0; // finished sidings stay finished
  if (dst.isNotEmpty && dst.last != src.last) return 0;
  return min(topGroupSize(src), kCapacity - dst.length);
}

/// Apply a move; returns wagons moved (0 if illegal, state untouched).
int applyMove(List<List<int>> sidings, int from, int to) {
  final n = movableCount(sidings, from, to);
  for (var i = 0; i < n; i++) {
    sidings[to].add(sidings[from].removeLast());
  }
  return n;
}

/// A helpful legal move (from, to), or null. Prefers completing a
/// siding, then matching onto a partial siding, then freeing a mixed
/// siding into an empty one.
(int, int)? findHint(List<List<int>> sidings) {
  (int, int)? best;
  var bestScore = -1;
  for (var f = 0; f < sidings.length; f++) {
    for (var t = 0; t < sidings.length; t++) {
      final n = movableCount(sidings, f, t);
      if (n == 0) continue;
      var score = 0;
      if (sidings[t].isNotEmpty) score += 10 + n;
      if (sidings[t].length + n == kCapacity) score += 50;
      if (sidings[f].length == n) score += 5; // empties the source
      if (sidings[t].isEmpty && sidings[f].toSet().length == 1) {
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

bool hasAnyMove(List<List<int>> sidings) => findHint(sidings) != null;

List<List<int>> copySidings(List<List<int>> sidings) =>
    [for (final t in sidings) List<int>.of(t)];
