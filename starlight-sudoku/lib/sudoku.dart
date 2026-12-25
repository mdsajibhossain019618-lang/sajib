// Starlight Sudoku core logic: unique-solution puzzle generation,
// difficulty scaling for unlimited levels, and move validation.
// Pure Dart (no Flutter) so it is unit-testable.
import 'dart:math';

class SudokuPuzzle {
  SudokuPuzzle(this.givens, this.solution, this.level);
  final List<int> givens; // 81 cells, 0 = empty
  final List<int> solution; // 81 cells, 1..9
  final int level;
  int get clueCount => givens.where((v) => v != 0).length;
}

/// Difficulty for a level: clues shrink 66 -> 27 floor, time shrinks
/// 5:30 -> 3:00 floor. Unlimited levels keep the floor difficulty
/// with fresh puzzles.
({int clues, int seconds}) difficultyForLevel(int level) {
  final l = max(1, level);
  final clues = max(27, 66 - ((l - 1) * 2));
  // L1 330s, L10 222s, then -6s/level to a 180s floor.
  final seconds = max(180, 330 - (l - 1) * 12);
  return (clues: clues, seconds: seconds);
}

bool _valid(List<int> g, int idx, int v) {
  final r = idx ~/ 9, c = idx % 9;
  for (var i = 0; i < 9; i++) {
    if (g[r * 9 + i] == v || g[i * 9 + c] == v) return false;
  }
  final br = r - r % 3, bc = c - c % 3;
  for (var dr = 0; dr < 3; dr++) {
    for (var dc = 0; dc < 3; dc++) {
      if (g[(br + dr) * 9 + bc + dc] == v) return false;
    }
  }
  return true;
}

/// Count solutions up to [cap] (early exit). Used to guarantee the
/// generated puzzle has exactly one solution.
int countSolutions(List<int> grid, {int cap = 2}) {
  final g = List<int>.of(grid);
  var count = 0;
  bool solve() {
    // MRV: pick empty cell with fewest candidates.
    var best = -1;
    var bestCands = <int>[];
    for (var i = 0; i < 81; i++) {
      if (g[i] != 0) continue;
      final cands = [for (var v = 1; v <= 9; v++) if (_valid(g, i, v)) v];
      if (cands.isEmpty) return false;
      if (best == -1 || cands.length < bestCands.length) {
        best = i;
        bestCands = cands;
        if (cands.length == 1) break;
      }
    }
    if (best == -1) {
      count++;
      return count >= cap;
    }
    for (final v in bestCands) {
      g[best] = v;
      if (solve()) return true;
      g[best] = 0;
    }
    return false;
  }

  solve();
  return count;
}

List<int> _fullSolution(Random rng) {
  final g = List<int>.filled(81, 0);
  bool fill(int idx) {
    if (idx == 81) return true;
    if (g[idx] != 0) return fill(idx + 1);
    final vals = [1, 2, 3, 4, 5, 6, 7, 8, 9]..shuffle(rng);
    for (final v in vals) {
      if (_valid(g, idx, v)) {
        g[idx] = v;
        if (fill(idx + 1)) return true;
        g[idx] = 0;
      }
    }
    return false;
  }

  fill(0);
  return g;
}

/// Generate a puzzle for [level] with a guaranteed unique solution.
/// Cells are removed in random order; a removal is kept only while
/// the puzzle still has exactly one solution.
SudokuPuzzle generatePuzzle(int level, {Random? rng}) {
  final r = rng ?? Random();
  final solution = _fullSolution(r);
  final givens = List<int>.of(solution);
  final target = difficultyForLevel(level).clues;
  final order = List<int>.generate(81, (i) => i)..shuffle(r);
  var clues = 81;
  for (final idx in order) {
    if (clues <= target) break;
    final saved = givens[idx];
    givens[idx] = 0;
    if (countSolutions(givens) == 1) {
      clues--;
    } else {
      givens[idx] = saved;
    }
  }
  // Second pass for hard levels if the first pass stalled above the
  // target (different order often frees a few more cells).
  if (clues > target) {
    final order2 = List<int>.generate(81, (i) => i)..shuffle(r);
    for (final idx in order2) {
      if (clues <= target) break;
      if (givens[idx] == 0) continue;
      final saved = givens[idx];
      givens[idx] = 0;
      if (countSolutions(givens) == 1) {
        clues--;
      } else {
        givens[idx] = saved;
      }
    }
  }
  return SudokuPuzzle(givens, solution, level);
}

/// Cells sharing a row/column/box with [idx] (for highlight).
Set<int> peersOf(int idx) {
  final r = idx ~/ 9, c = idx % 9;
  final peers = <int>{};
  for (var i = 0; i < 9; i++) {
    peers.add(r * 9 + i);
    peers.add(i * 9 + c);
  }
  final br = r - r % 3, bc = c - c % 3;
  for (var dr = 0; dr < 3; dr++) {
    for (var dc = 0; dc < 3; dc++) {
      peers.add((br + dr) * 9 + bc + dc);
    }
  }
  peers.remove(idx);
  return peers;
}

/// True when every cell equals the solution.
bool isComplete(List<int> board, List<int> solution) {
  for (var i = 0; i < 81; i++) {
    if (board[i] != solution[i]) return false;
  }
  return true;
}
