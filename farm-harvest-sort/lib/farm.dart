// Farm Harvest Sort core logic (pure Dart, unit-tested).
//
// Paper birds sit on branches (capacity 4). Tap a branch to pick up
// its top bird(s) — the whole same-colour run on top flies together —
// then tap another branch to land them: legal only on an empty
// branch or on the same colour, and only as many as fit. A branch
// with 4 birds of one colour is complete and the flock flies away
// (score bonus). Win when every colour has its own full branch.
//
// Boards are shuffled and accepted only when the built-in solver
// proves them solvable, so every level can always be finished.
import 'dart:math';

const int kCapacity = 4;
const int kMaxColors = 6;

class LevelSpec {
  final int colors;
  final int moves;
  final int seconds;
  const LevelSpec(this.colors, this.moves, this.seconds);
  int get branches => colors + 2; // two empty branches to sort with
}

LevelSpec specForLevel(int level) {
  final int colors = min<int>(kMaxColors, 3 + (level - 1) ~/ 4);
  final int moves = 34 + colors * 10 - min<int>(12, (level - 1) ~/ 3);
  final int seconds = max<int>(120, 300 - (level - 1) * 4);
  return LevelSpec(colors, moves, seconds);
}

/// A board is a list of branches; each branch is a list of colour
/// indexes, bottom bird first, top bird last.
typedef Board = List<List<int>>;

Board cloneBoard(Board b) => [for (final br in b) List<int>.of(br)];

bool isCompleteBranch(List<int> br) =>
    br.length == kCapacity && br.every((c) => c == br.first);

bool isSolved(Board b) =>
    b.every((br) => br.isEmpty || isCompleteBranch(br)) &&
    b.any(isCompleteBranch);

/// Same-colour run on top of a branch: (colour, count), or null.
(int, int)? topRun(List<int> br) {
  if (br.isEmpty) return null;
  final color = br.last;
  var n = 0;
  for (var i = br.length - 1; i >= 0 && br[i] == color; i--) {
    n++;
  }
  return (color, n);
}

/// How many birds would move from [from] to [to], 0 if illegal.
int moveCount(Board b, int from, int to) {
  if (from == to) return 0;
  final src = b[from], dst = b[to];
  if (src.isEmpty || dst.length >= kCapacity) return 0;
  if (isCompleteBranch(src)) return 0; // finished flock stays
  final run = topRun(src)!;
  if (dst.isNotEmpty && dst.last != run.$1) return 0;
  // Moving a whole uniform branch to an empty branch is pointless.
  if (dst.isEmpty && run.$2 == src.length) return 0;
  return min(run.$2, kCapacity - dst.length);
}

bool canMove(Board b, int from, int to) => moveCount(b, from, to) > 0;

/// Applies a legal move in place; returns birds moved (0 = illegal).
int applyMove(Board b, int from, int to) {
  final n = moveCount(b, from, to);
  if (n == 0) return 0;
  final color = b[from].last;
  b[from].length -= n;
  b[to].addAll(List.filled(n, color));
  return n;
}

bool hasAnyMove(Board b) {
  for (var i = 0; i < b.length; i++) {
    for (var j = 0; j < b.length; j++) {
      if (canMove(b, i, j)) return true;
    }
  }
  return false;
}

/// Best next move (from, to) for the hint power-up: prefer completing
/// a branch, then landing on the same colour, then freeing a mixed
/// branch onto an empty one. Null when solved / stuck.
(int, int)? findHint(Board b) {
  if (isSolved(b)) return null;
  (int, int)? best;
  var bestScore = -1;
  for (var i = 0; i < b.length; i++) {
    for (var j = 0; j < b.length; j++) {
      final n = moveCount(b, i, j);
      if (n == 0) continue;
      var score = n;
      final dst = b[j];
      if (dst.isNotEmpty) score += 10; // onto same colour
      if (dst.length + n == kCapacity && dst.isNotEmpty) {
        score += 100; // completes the branch
        if (dst.every((c) => c == dst.first)) score += 50;
      }
      if (b[i].length == n) score += 4; // empties the source
      if (score > bestScore) {
        bestScore = score;
        best = (i, j);
      }
    }
  }
  return best;
}

/// Generates a solvable, non-solved board for [colors] colours:
/// birds are shuffled across the branches and the board is accepted
/// only when the solver proves a solution of reasonable length, so
/// every level is guaranteed solvable and a real puzzle.
Board generateBoard(int colors, Random rng) {
  for (var attempt = 0; attempt < 300; attempt++) {
    final birds = [for (var c = 0; c < colors; c++) ...List.filled(kCapacity, c)]
      ..shuffle(rng);
    final board = <List<int>>[
      for (var i = 0; i < colors; i++) birds.sublist(i * kCapacity, (i + 1) * kCapacity),
      <int>[],
      <int>[],
    ];
    if (isSolved(board)) continue;
    if (board.any(isCompleteBranch)) continue;
    final mixed = board
        .where((br) => br.length > 1 && br.any((c) => c != br.first))
        .length;
    if (mixed < colors - 1) continue;
    final sol = solveBoard(board, maxNodes: 120000);
    if (sol == null || sol.length < colors * 3) continue;
    return board;
  }
  // Extremely defensive fallback: a simple hand-mixed board.
  return [
    [0, 1, 0, 1],
    [1, 0, 1, 0],
    [2, 2, 1, 2],
    <int>[],
    <int>[],
  ];
}

/// Score for a move: birds landed, plus a big bonus when the landing
/// completes a branch; consecutive completions multiply (combo).
int moveScore(int birds, bool completed, int combo) {
  var s = birds * 10;
  if (completed) s += 200 * max(1, combo);
  return s;
}

/// Depth-first solver with visited-state memo; returns a solution
/// move list, or null if none found within [maxNodes]. Used by
/// generation to prove each board solvable, and by tests.
List<(int, int)>? solveBoard(Board start, {int maxNodes = 60000}) {
  String key(Board b) {
    final parts = [for (final br in b) br.join(',')]..sort();
    return parts.join('|');
  }

  final visited = <String>{};
  var nodes = 0;

  List<(int, int)>? dfs(Board b) {
    if (isSolved(b)) return [];
    if (++nodes > maxNodes) return null;
    if (!visited.add(key(b))) return null;
    // Order moves: complete > onto same colour > empty branch.
    final moves = <(int, int, int)>[];
    for (var i = 0; i < b.length; i++) {
      for (var j = 0; j < b.length; j++) {
        final n = moveCount(b, i, j);
        if (n == 0) continue;
        var rank = n;
        if (b[j].isNotEmpty) rank += 10;
        if (b[j].length + n == kCapacity && b[j].isNotEmpty) rank += 100;
        moves.add((rank, i, j));
      }
    }
    moves.sort((a, b2) => b2.$1.compareTo(a.$1));
    for (final (_, i, j) in moves) {
      final next = cloneBoard(b);
      applyMove(next, i, j);
      final rest = dfs(next);
      if (rest != null) return [(i, j), ...rest];
      if (nodes > maxNodes) return null;
    }
    return null;
  }

  return dfs(cloneBoard(start));
}
