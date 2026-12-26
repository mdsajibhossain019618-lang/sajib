// Coral Castle Match pure logic: tap a connected group of 3+ same-colour
// glowing tiles to clear them; tiles fall and new ones rain in.
// Reach the target score before moves run out. Unlimited levels.
import 'dart:math';

const int kCols = 7;
const int kRows = 8;

class LevelConfig {
  const LevelConfig(this.level, this.colors, this.moves, this.target);
  final int level;
  final int colors;
  final int moves;
  final int target;
}

LevelConfig levelConfig(int level) {
  final l = max(1, level);
  final colors = l < 4 ? 4 : (l < 12 ? 5 : 6);
  final moves = 18 + min<int>(10, l ~/ 3);
  // Target grows with level but stays reachable: a 5-tile clear is
  // 250 pts, an 8-tile clear 640, so ~120-180 pts/move average wins.
  final target = 1400 + (l - 1) * 210 + (colors - 4) * 500;
  return LevelConfig(l, colors, moves, target);
}

/// Board is row-major, length kCols*kRows, values 0..colors-1.
List<int> generateBoard(int colors, Random rng) {
  while (true) {
    final board = List<int>.generate(kCols * kRows, (_) {
      // Bias toward the previous tile so big groups form often.
      return rng.nextInt(colors);
    });
    // Plant a few same-colour clusters so the board always plays well.
    for (var c = 0; c < 5; c++) {
      final color = rng.nextInt(colors);
      var idx = rng.nextInt(board.length);
      for (var k = 0; k < 4; k++) {
        board[idx] = color;
        final r = idx ~/ kCols, col = idx % kCols;
        final dirs = <int>[
          if (r > 0) idx - kCols,
          if (r < kRows - 1) idx + kCols,
          if (col > 0) idx - 1,
          if (col < kCols - 1) idx + 1,
        ];
        idx = dirs[rng.nextInt(dirs.length)];
      }
    }
    if (largestGroup(board).length >= 4) return board;
  }
}

/// Connected same-colour group containing [index] (4-direction).
Set<int> groupAt(List<int> board, int index) {
  final color = board[index];
  final seen = <int>{index};
  final stack = [index];
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final r = i ~/ kCols, c = i % kCols;
    for (final j in <int>[
      if (r > 0) i - kCols,
      if (r < kRows - 1) i + kCols,
      if (c > 0) i - 1,
      if (c < kCols - 1) i + 1,
    ]) {
      if (board[j] == color && seen.add(j)) stack.add(j);
    }
  }
  return seen;
}

Set<int> largestGroup(List<int> board) {
  var best = <int>{};
  final visited = <int>{};
  for (var i = 0; i < board.length; i++) {
    if (visited.contains(i)) continue;
    final g = groupAt(board, i);
    visited.addAll(g);
    if (g.length > best.length) best = g;
  }
  return best;
}

bool hasMove(List<int> board) => largestGroup(board).length >= 3;

int groupScore(int size) => size * size * 10;

/// Clear [group], apply gravity per column, refill from the top.
/// Returns a new board; guarantees a playable move afterwards
/// (reshuffles colours if the refill left no group of 3+).
List<int> clearAndRefill(
    List<int> board, Set<int> group, int colors, Random rng) {
  final next = List<int>.of(board);
  for (var c = 0; c < kCols; c++) {
    final kept = <int>[
      for (var r = kRows - 1; r >= 0; r--)
        if (!group.contains(r * kCols + c)) board[r * kCols + c],
    ];
    var write = kRows - 1;
    for (final v in kept) {
      next[write * kCols + c] = v;
      write--;
    }
    while (write >= 0) {
      next[write * kCols + c] = rng.nextInt(colors);
      write--;
    }
  }
  var guard = 0;
  while (!hasMove(next) && guard++ < 40) {
    next.shuffle(rng);
  }
  if (!hasMove(next)) {
    // Force a vertical triple in column 0.
    next[0] = next[kCols] = next[2 * kCols] = 0;
  }
  return next;
}

/// Shuffle colours in place (keeps the same multiset), guaranteeing
/// a playable move.
List<int> shuffledBoard(List<int> board, Random rng) {
  final next = List<int>.of(board);
  var guard = 0;
  do {
    next.shuffle(rng);
  } while (!hasMove(next) && guard++ < 40);
  if (!hasMove(next)) next[0] = next[kCols] = next[2 * kCols] = next[0];
  return next;
}

int starsFor(int score, int target) =>
    score >= target * 1.6 ? 3 : (score >= target * 1.25 ? 2 : 1);
