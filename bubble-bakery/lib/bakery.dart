// Bubble Bakery pure game logic: offset-row bubble grid, cluster
// popping, floating-bubble drops, descending rows, level scaling.
// No Flutter imports, so every rule is unit-testable.
import 'dart:math';

/// Pastry flavours (colour indices).
const kFlavourNames = [
  'Strawberry',
  'Mint',
  'Lemon',
  'Blueberry',
  'Grape',
  'Cocoa',
];

class LevelSpec {
  const LevelSpec({
    required this.level,
    required this.cols,
    required this.maxRows,
    required this.startRows,
    required this.flavours,
    required this.targetPops,
    required this.seconds,
    required this.descendEvery,
  });
  final int level;
  final int cols;

  /// Rows the board can hold before bubbles cross the danger line.
  final int maxRows;
  final int startRows;
  final int flavours;

  /// Bubbles to pop (dropped floaters count too) to win the level.
  final int targetPops;
  final int seconds;

  /// A new row descends after this many non-popping shots.
  final int descendEvery;
}

/// Unlimited levels, gradually harder: more flavours, taller start,
/// bigger target, faster descent, tighter time per pop (floored).
LevelSpec levelSpec(int level) {
  final l = max(1, level);
  final flavours = l < 3 ? 4 : (l < 8 ? 5 : 6);
  final startRows = min(5 + (l - 1) ~/ 3, 9);
  final target = min(24 + (l - 1) * 4, 140);
  final descend = max(7 - (l - 1) ~/ 4, 4);
  // ~3.4s per target pop early, tightening to a 2.2s floor.
  final perPop = max(3.4 - (l - 1) * 0.05, 2.2);
  final seconds = (target * perPop).round().clamp(60, 360);
  return LevelSpec(
    level: l,
    cols: 8,
    maxRows: 13,
    startRows: startRows,
    flavours: flavours,
    targetPops: target,
    seconds: seconds,
    descendEvery: descend,
  );
}

/// Offset-row grid. grid[row][col] = flavour index, or -1 empty.
/// Odd rows are shifted half a bubble right (classic bubble shooter).
class BakeryBoard {
  BakeryBoard(this.spec, this.grid);
  final LevelSpec spec;
  final List<List<int>> grid;

  int get rows => grid.length;
  int get cols => spec.cols;

  int get bubbleCount =>
      grid.fold(0, (sum, row) => sum + row.where((c) => c >= 0).length);

  /// Lowest occupied row index, or -1 when the board is empty.
  int get lowestRow {
    for (var r = rows - 1; r >= 0; r--) {
      if (grid[r].any((c) => c >= 0)) return r;
    }
    return -1;
  }

  bool get crossedDanger => lowestRow >= spec.maxRows - 1;

  /// Flavours currently on the board (shooter only serves these,
  /// so a shot can always match something).
  List<int> get presentFlavours {
    final seen = <int>{};
    for (final row in grid) {
      for (final c in row) {
        if (c >= 0) seen.add(c);
      }
    }
    return seen.toList()..sort();
  }
}


/// One row of horizontal colour runs of 2-3 (never a lone bubble:
/// a 1-cell remainder joins the previous run).
List<int> _runRow(int cols, int flavours, Random rng) {
  final row = List.filled(cols, -1);
  var c = 0;
  while (c < cols) {
    final remaining = cols - c;
    if (remaining == 1 && c > 0) {
      row[c] = row[c - 1];
      break;
    }
    final flavour = rng.nextInt(flavours);
    var run = min(2 + rng.nextInt(2), remaining);
    if (remaining - run == 1) run = remaining;
    for (var i = 0; i < run; i++) {
      row[c + i] = flavour;
    }
    c += run;
  }
  return row;
}

/// Build a starting board. Colours come in horizontal runs of 2-3 so
/// matches are always set up (never a random unsolvable sprinkle).
BakeryBoard buildBoard(int level, {int? seed}) {
  final spec = levelSpec(level);
  final rng = Random(seed ?? (level * 7919 + 13));
  final grid = <List<int>>[];
  for (var r = 0; r < spec.maxRows; r++) {
    if (r >= spec.startRows) {
      grid.add(List.filled(spec.cols, -1));
      continue;
    }
    grid.add(_runRow(spec.cols, spec.flavours, rng));
  }
  return BakeryBoard(spec, grid);
}

/// Neighbour cells in the offset grid (6 directions).
List<(int, int)> neighbours(int row, int col, int rows, int cols) {
  final shift = row.isOdd ? 1 : 0;
  final candidates = <(int, int)>[
    (row, col - 1),
    (row, col + 1),
    (row - 1, col - 1 + shift),
    (row - 1, col + shift),
    (row + 1, col - 1 + shift),
    (row + 1, col + shift),
  ];
  return [
    for (final (r, c) in candidates)
      if (r >= 0 && r < rows && c >= 0 && c < cols) (r, c),
  ];
}

/// Connected same-flavour cluster containing (row, col).
Set<(int, int)> clusterAt(BakeryBoard board, int row, int col) {
  final flavour = board.grid[row][col];
  if (flavour < 0) return {};
  final seen = <(int, int)>{(row, col)};
  final stack = [(row, col)];
  while (stack.isNotEmpty) {
    final (r, c) = stack.removeLast();
    for (final n in neighbours(r, c, board.rows, board.cols)) {
      if (!seen.contains(n) && board.grid[n.$1][n.$2] == flavour) {
        seen.add(n);
        stack.add(n);
      }
    }
  }
  return seen;
}

/// Bubbles no longer connected to the top row (they drop for bonus).
Set<(int, int)> floatingBubbles(BakeryBoard board) {
  final anchored = <(int, int)>{};
  final stack = <(int, int)>[];
  for (var c = 0; c < board.cols; c++) {
    if (board.grid[0][c] >= 0) {
      anchored.add((0, c));
      stack.add((0, c));
    }
  }
  while (stack.isNotEmpty) {
    final (r, c) = stack.removeLast();
    for (final n in neighbours(r, c, board.rows, board.cols)) {
      if (!anchored.contains(n) && board.grid[n.$1][n.$2] >= 0) {
        anchored.add(n);
        stack.add(n);
      }
    }
  }
  final floating = <(int, int)>{};
  for (var r = 0; r < board.rows; r++) {
    for (var c = 0; c < board.cols; c++) {
      if (board.grid[r][c] >= 0 && !anchored.contains((r, c))) {
        floating.add((r, c));
      }
    }
  }
  return floating;
}

class ShotResult {
  const ShotResult({
    required this.popped,
    required this.dropped,
    required this.placed,
  });

  /// Cluster cells popped (empty when the shot matched < 3).
  final Set<(int, int)> popped;

  /// Floating cells that dropped after the pop.
  final Set<(int, int)> dropped;

  /// True when the shot bubble stayed on the board (no pop).
  final bool placed;

  int get totalCleared => popped.length + dropped.length;
}

/// Place a shot bubble at (row, col) and resolve: cluster of 3+
/// pops, then floaters drop. [wild] (Rainbow) adopts the flavour of
/// the biggest neighbouring cluster. Mutates the board.
ShotResult resolveShot(BakeryBoard board, int row, int col, int flavour,
    {bool wild = false}) {
  var placedFlavour = flavour;
  if (wild) {
    // Pick the neighbouring flavour with the largest cluster.
    var best = -1;
    var bestSize = -1;
    for (final n in neighbours(row, col, board.rows, board.cols)) {
      final f = board.grid[n.$1][n.$2];
      if (f < 0) continue;
      final size = clusterAt(board, n.$1, n.$2).length;
      if (size > bestSize) {
        bestSize = size;
        best = f;
      }
    }
    if (best >= 0) placedFlavour = best;
  }
  board.grid[row][col] = placedFlavour;
  final cluster = clusterAt(board, row, col);
  if (cluster.length < 3) {
    return const ShotResult(popped: {}, dropped: {}, placed: true);
  }
  for (final (r, c) in cluster) {
    board.grid[r][c] = -1;
  }
  final dropped = floatingBubbles(board);
  for (final (r, c) in dropped) {
    board.grid[r][c] = -1;
  }
  return ShotResult(popped: cluster, dropped: dropped, placed: false);
}

/// Bomb shot: clears the landing cell's neighbourhood (radius 1 in
/// grid steps, plus floaters). Mutates the board.
ShotResult resolveBomb(BakeryBoard board, int row, int col) {
  final blast = <(int, int)>{(row, col)};
  for (final n in neighbours(row, col, board.rows, board.cols)) {
    blast.add(n);
  }
  final popped = <(int, int)>{};
  for (final (r, c) in blast) {
    if (board.grid[r][c] >= 0) popped.add((r, c));
    board.grid[r][c] = -1;
  }
  final dropped = floatingBubbles(board);
  for (final (r, c) in dropped) {
    board.grid[r][c] = -1;
  }
  return ShotResult(popped: popped, dropped: dropped, placed: false);
}

/// Push every row down one and add a fresh run-coloured row on top.
/// Returns true when bubbles have crossed the danger line.
bool descendRow(BakeryBoard board, {int? seed}) {
  final rng = Random(seed ?? DateTime.now().microsecondsSinceEpoch);
  for (var r = board.rows - 1; r > 0; r--) {
    board.grid[r] = List.of(board.grid[r - 1]);
  }
  board.grid[0] = _runRow(board.cols, board.spec.flavours, rng);
  return board.crossedDanger;
}

/// Second chance rescue: clear the bottom [count] occupied rows.
int clearBottomRows(BakeryBoard board, int count) {
  var cleared = 0;
  var done = 0;
  for (var r = board.rows - 1; r >= 0 && done < count; r--) {
    if (board.grid[r].any((c) => c >= 0)) {
      cleared += board.grid[r].where((c) => c >= 0).length;
      board.grid[r] = List.filled(board.cols, -1);
      done++;
    }
  }
  return cleared;
}

/// Next shooter flavour: only flavours still on the board, weighted
/// toward the most common so matches stay reachable.
int nextFlavour(BakeryBoard board, Random rng) {
  final present = board.presentFlavours;
  if (present.isEmpty) return rng.nextInt(board.spec.flavours);
  final counts = <int, int>{};
  for (final row in board.grid) {
    for (final c in row) {
      if (c >= 0) counts[c] = (counts[c] ?? 0) + 1;
    }
  }
  final total = counts.values.fold(0, (a, b) => a + b);
  var pick = rng.nextInt(total);
  for (final f in present) {
    pick -= counts[f]!;
    if (pick < 0) return f;
  }
  return present.last;
}

/// Combo streak: pop again within 4s to raise the multiplier (x5 cap).
int nextCombo(int combo, double secondsSinceLastPop) {
  if (secondsSinceLastPop > 4) return 1;
  return min(combo + 1, 5);
}

/// Score for a pop: 10 per bubble, floaters worth double, x combo.
int popScore(int popped, int dropped, int combo) =>
    (popped * 10 + dropped * 20) * combo;

/// Cell centre in board units (bubble diameter = 1, row height .87).
(double, double) cellCentre(int row, int col) =>
    (col + 0.5 + (row.isOdd ? 0.5 : 0), row * 0.87 + 0.5);

/// Nearest legal landing cell for a projectile at board-unit
/// position (x, y): an empty cell touching a bubble, or the top row.
/// Returns null when nothing is close enough yet.
(int, int)? landingCell(BakeryBoard board, double x, double y) {
  (int, int)? best;
  var bestDist = 1.05; // within ~one bubble of the centre
  for (var r = 0; r < board.rows; r++) {
    for (var c = 0; c < board.cols; c++) {
      if (board.grid[r][c] >= 0) continue;
      final touches = r == 0 ||
          neighbours(r, c, board.rows, board.cols)
              .any((n) => board.grid[n.$1][n.$2] >= 0);
      if (!touches) continue;
      final (cx, cy) = cellCentre(r, c);
      final d = sqrt(pow(cx - x, 2) + pow(cy - y, 2));
      if (d < bestDist) {
        bestDist = d;
        best = (r, c);
      }
    }
  }
  return best;
}

/// True when the projectile at (x, y) touches any bubble or the top.
bool projectileHits(BakeryBoard board, double x, double y) {
  if (y <= 0.55) return true;
  for (var r = 0; r < board.rows; r++) {
    for (var c = 0; c < board.cols; c++) {
      if (board.grid[r][c] < 0) continue;
      final (cx, cy) = cellCentre(r, c);
      if (sqrt(pow(cx - x, 2) + pow(cy - y, 2)) < 0.92) return true;
    }
  }
  return false;
}
