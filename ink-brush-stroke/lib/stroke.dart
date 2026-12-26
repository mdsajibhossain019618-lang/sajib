// Ink Brush Stroke core logic (pure Dart, unit-tested).
//
// One-stroke painting: the brush starts on the marked cell and must
// paint every paper cell exactly once, moving only up/down/left/right
// and never lifting the brush. A level is generated from a random
// self-avoiding walk, so the walk itself is always a valid solution —
// every level is guaranteed solvable.
import 'dart:math';

class Cell {
  const Cell(this.x, this.y);
  final int x;
  final int y;
  @override
  bool operator ==(Object other) => other is Cell && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => '($x,$y)';
}

class StrokeLevel {
  const StrokeLevel({
    required this.level,
    required this.cols,
    required this.rows,
    required this.paper,
    required this.solution,
  });
  final int level;
  final int cols;
  final int rows;

  /// Cells that must be painted.
  final Set<Cell> paper;

  /// One valid one-stroke path covering [paper]; solution.first is start.
  final List<Cell> solution;

  Cell get start => solution.first;
  int get cellCount => paper.length;
}

/// Difficulty curve: board and painted-cell count grow with level,
/// capped so a phone board stays readable. Unlimited levels recycle
/// the top size with fresh random shapes.
({int cols, int rows, int cells}) levelSpec(int level) {
  if (level <= 3) return (cols: 4, rows: 4, cells: 9 + level); // 10-12
  if (level <= 8) return (cols: 5, rows: 5, cells: 12 + level); // 16-20
  if (level <= 15) return (cols: 5, rows: 6, cells: 17 + level); // 26-32 -> cap below
  if (level <= 30) return (cols: 6, rows: 6, cells: 26 + (level ~/ 2));
  return (cols: 6, rows: 7, cells: 34 + min(6, (level - 30) ~/ 10));
}

StrokeLevel generateLevel(int level, {int? seed}) {
  final spec = levelSpec(level);
  final target = min(spec.cells, spec.cols * spec.rows);
  final rng = Random(seed ?? (level * 7919 + 46));
  // Retry walks until one reaches the target length; a walk that
  // traps itself early is discarded. Bounded retries keep it fast.
  List<Cell> best = const [];
  for (var attempt = 0; attempt < 400 && best.length < target; attempt++) {
    final walk = _randomWalk(spec.cols, spec.rows, target, rng);
    if (walk.length > best.length) best = walk;
  }
  return StrokeLevel(
    level: level,
    cols: spec.cols,
    rows: spec.rows,
    paper: best.toSet(),
    solution: best,
  );
}

List<Cell> _randomWalk(int cols, int rows, int target, Random rng) {
  final start = Cell(rng.nextInt(cols), rng.nextInt(rows));
  final path = <Cell>[start];
  final seen = <Cell>{start};
  while (path.length < target) {
    final head = path.last;
    final options = <Cell>[
      for (final d in const [(1, 0), (-1, 0), (0, 1), (0, -1)])
        if (head.x + d.$1 >= 0 &&
            head.x + d.$1 < cols &&
            head.y + d.$2 >= 0 &&
            head.y + d.$2 < rows &&
            !seen.contains(Cell(head.x + d.$1, head.y + d.$2)))
          Cell(head.x + d.$1, head.y + d.$2),
    ];
    if (options.isEmpty) break;
    // Prefer cells with fewer free neighbours (Warnsdorff) so the
    // walk rarely traps itself before reaching the target length.
    options.sort((a, b) => _freeNeighbours(a, cols, rows, seen)
        .compareTo(_freeNeighbours(b, cols, rows, seen)));
    final pickFrom = min(options.length, 2);
    final next = options[rng.nextInt(pickFrom)];
    path.add(next);
    seen.add(next);
  }
  return path;
}

int _freeNeighbours(Cell c, int cols, int rows, Set<Cell> seen) {
  var n = 0;
  for (final d in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
    final nx = c.x + d.$1, ny = c.y + d.$2;
    if (nx >= 0 && nx < cols && ny >= 0 && ny < rows && !seen.contains(Cell(nx, ny))) n++;
  }
  return n;
}

/// Mutable play state for one level.
class StrokeGame {
  StrokeGame(this.levelData) : path = [levelData.start];

  final StrokeLevel levelData;

  /// Painted cells in stroke order; path.last is the brush head.
  final List<Cell> path;
  int undos = 0;
  int hintsUsed = 0;

  Cell get head => path.last;
  int get painted => path.length;
  int get total => levelData.cellCount;
  bool get isComplete => painted == total;

  bool canPaint(Cell c) {
    if (!levelData.paper.contains(c) || path.contains(c)) return false;
    return (c.x - head.x).abs() + (c.y - head.y).abs() == 1;
  }

  bool paint(Cell c) {
    if (!canPaint(c)) return false;
    path.add(c);
    return true;
  }

  /// Dragging back over the previous cell lifts the last stroke step.
  bool get canUndo => path.length > 1;
  bool undo() {
    if (!canUndo) return false;
    path.removeLast();
    undos++;
    return true;
  }

  void restart() {
    path
      ..clear()
      ..add(levelData.start);
  }

  /// Legal next cells from the brush head.
  List<Cell> moves() => [
        for (final d in const [(1, 0), (-1, 0), (0, 1), (0, -1)])
          if (canPaint(Cell(head.x + d.$1, head.y + d.$2)))
            Cell(head.x + d.$1, head.y + d.$2),
      ];

  /// Stuck: brush cannot move but paper remains unpainted.
  bool get isStuck => !isComplete && moves().isEmpty;

  /// A hint cell: if the current path still follows the known
  /// solution, suggest its next cell; otherwise suggest any legal
  /// move that does not immediately strand unpainted paper.
  Cell? hint() {
    final sol = levelData.solution;
    var follows = path.length <= sol.length;
    if (follows) {
      for (var i = 0; i < path.length; i++) {
        if (path[i] != sol[i]) {
          follows = false;
          break;
        }
      }
    }
    if (follows && path.length < sol.length) return sol[path.length];
    final options = moves();
    if (options.isEmpty) return null;
    // Prefer a move from which every unpainted cell stays reachable.
    for (final o in options) {
      if (_allReachableAfter(o)) return o;
    }
    return options.first;
  }

  bool _allReachableAfter(Cell next) {
    final blocked = {...path, next};
    final remaining = levelData.paper.difference(blocked);
    if (remaining.isEmpty) return true;
    final seen = <Cell>{next};
    final stack = [next];
    while (stack.isNotEmpty) {
      final c = stack.removeLast();
      for (final d in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final n = Cell(c.x + d.$1, c.y + d.$2);
        if (levelData.paper.contains(n) && !blocked.contains(n) && seen.add(n)) {
          stack.add(n);
        }
      }
    }
    return remaining.every(seen.contains);
  }

  /// Stars: 3 for a clean stroke, fewer with undos/hints.
  int get stars {
    if (!isComplete) return 0;
    final penalty = undos + hintsUsed * 2;
    if (penalty == 0) return 3;
    if (penalty <= 4) return 2;
    return 1;
  }

  int get score => painted * 10 + (isComplete ? stars * 50 : 0);
}
