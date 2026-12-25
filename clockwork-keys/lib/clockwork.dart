// Clockwork Keys core logic — rotate brass gear-channels so the
// golden key-flow reaches the lock. Pure Dart, unit-tested.
//
// Directions: 0 = north, 1 = east, 2 = south, 3 = west.
// A board is generated around a guaranteed solution path from the
// key (west edge) to the lock (east edge); path tiles get exactly
// the channel shape the path needs, then every rotatable tile is
// scrambled. Setting path tiles to their solution rotation always
// solves the board (verified in test/clockwork_test.dart).
import 'dart:math';

enum TileType { straight, elbow, tee }

/// Open sides of a tile type at rotation 0.
Set<int> baseConnections(TileType type) => switch (type) {
      TileType.straight => {0, 2},
      TileType.elbow => {0, 1},
      TileType.tee => {0, 1, 2},
    };

Set<int> connectionsFor(TileType type, int rotation) =>
    {for (final d in baseConnections(type)) (d + rotation) % 4};

int opposite(int dir) => (dir + 2) % 4;

/// Direction from cell a to adjacent cell b (same grid width).
int dirBetween(int a, int b, int cols) {
  if (b == a - cols) return 0;
  if (b == a + 1) return 1;
  if (b == a + cols) return 2;
  return 3;
}

class ClockTile {
  ClockTile({
    required this.type,
    required this.rotation,
    required this.solutionRotation,
    required this.onPath,
    this.locked = false,
  });

  final TileType type;
  int rotation; // 0..3, quarter turns clockwise
  final int solutionRotation;
  final bool onPath;
  final bool locked; // riveted: cannot rotate (already correct)

  Set<int> get connections => connectionsFor(type, rotation);
  bool get isCorrect => connections.containsAll(
      connectionsFor(type, solutionRotation).intersection(connections)) &&
      connections.length ==
          connectionsFor(type, solutionRotation).length &&
      connections.containsAll(connectionsFor(type, solutionRotation));
}

class LevelConfig {
  const LevelConfig(this.cols, this.rows, this.moves, this.seconds);
  final int cols;
  final int rows;
  final int moves;
  final int seconds;
}

/// Unlimited levels, gradually harder: board 4x4 -> 7x6, tighter
/// moves/time per tile as levels rise (floors keep it fair).
LevelConfig configForLevel(int level) {
  final cols = min(4 + (level - 1) ~/ 4, 7);
  final rows = min(4 + (level - 1) ~/ 6, 6);
  final tiles = cols * rows;
  final moves = max(14, (tiles * (2.2 - min(level, 60) * 0.012)).round());
  final seconds = max(45, (tiles * (4.2 - min(level, 60) * 0.03)).round());
  return LevelConfig(cols, rows, moves, seconds);
}

class ClockBoard {
  ClockBoard({
    required this.cols,
    required this.rows,
    required this.tiles,
    required this.entryRow,
    required this.exitRow,
    required this.path,
  });

  final int cols;
  final int rows;
  final List<ClockTile> tiles;
  final int entryRow;
  final int exitRow;
  final List<int> path; // solution path cell indices, key -> lock

  int idx(int col, int row) => row * cols + col;

  /// Cells reached by the golden flow from the key.
  Set<int> flow() {
    final reached = <int>{};
    final start = idx(0, entryRow);
    if (!tiles[start].connections.contains(3)) return reached;
    final queue = [start];
    reached.add(start);
    while (queue.isNotEmpty) {
      final cur = queue.removeLast();
      final col = cur % cols;
      final row = cur ~/ cols;
      for (final dir in tiles[cur].connections) {
        final nc = col + (dir == 1 ? 1 : dir == 3 ? -1 : 0);
        final nr = row + (dir == 2 ? 1 : dir == 0 ? -1 : 0);
        if (nc < 0 || nc >= cols || nr < 0 || nr >= rows) continue;
        final next = idx(nc, nr);
        if (reached.contains(next)) continue;
        if (!tiles[next].connections.contains(opposite(dir))) continue;
        reached.add(next);
        queue.add(next);
      }
    }
    return reached;
  }

  bool get solved {
    final end = idx(cols - 1, exitRow);
    return tiles[end].connections.contains(1) && flow().contains(end);
  }

  int get correctPathTiles =>
      path.where((i) => tiles[i].isCorrect).length;

  /// First path tile (from the key) that is not yet correct — hint.
  int? hintTile() {
    for (final i in path) {
      if (!tiles[i].isCorrect && !tiles[i].locked) return i;
    }
    return null;
  }

  factory ClockBoard.generate(int level, Random rng) {
    final cfg = configForLevel(level);
    final cols = cfg.cols;
    final rows = cfg.rows;

    // Solution path: walk column by column, with random vertical
    // detours inside each column, never revisiting a cell.
    final entryRow = rng.nextInt(rows);
    var row = entryRow;
    final path = <int>[row * cols];
    final visited = <int>{row * cols};
    for (var col = 0; col < cols; col++) {
      // Vertical detour within this column.
      final detours = rng.nextInt(3); // 0..2 steps
      for (var s = 0; s < detours; s++) {
        final dir = rng.nextBool() ? 1 : -1;
        final nr = row + dir;
        if (nr < 0 || nr >= rows) break;
        final cell = nr * cols + col;
        if (visited.contains(cell)) break;
        row = nr;
        path.add(cell);
        visited.add(cell);
      }
      if (col == cols - 1) break;
      final next = row * cols + col + 1;
      path.add(next);
      visited.add(next);
    }
    final exitRow = row;

    // Needed connections per path cell.
    final needed = <int, Set<int>>{};
    for (var i = 0; i < path.length; i++) {
      final cell = path[i];
      final dirs = <int>{};
      if (i == 0) {
        dirs.add(3); // from the key, west
      } else {
        dirs.add(dirBetween(cell, path[i - 1], cols));
      }
      if (i == path.length - 1) {
        dirs.add(1); // to the lock, east
      } else {
        dirs.add(dirBetween(cell, path[i + 1], cols));
      }
      needed[cell] = dirs;
    }

    ClockTile makeTile(Set<int> dirs, bool onPath) {
      // Pick a type + rotation whose connections cover [dirs].
      // Straight for opposite dirs, elbow for a corner; higher
      // levels sometimes upgrade a path tile to a tee (extra spur
      // makes the right rotation less obvious but still solvable).
      final list = dirs.toList();
      final isStraight = list.length == 2 && opposite(list[0]) == list[1];
      var type = isStraight ? TileType.straight : TileType.elbow;
      if (onPath && level >= 6 && rng.nextDouble() < 0.22) {
        type = TileType.tee;
      }
      for (var rot = 0; rot < 4; rot++) {
        if (connectionsFor(type, rot).containsAll(dirs)) {
          return ClockTile(
            type: type,
            rotation: rot,
            solutionRotation: rot,
            onPath: onPath,
          );
        }
      }
      // Fallback (should not happen): tee covers any pair at some rot.
      for (var rot = 0; rot < 4; rot++) {
        if (connectionsFor(TileType.tee, rot).containsAll(dirs)) {
          return ClockTile(
            type: TileType.tee,
            rotation: rot,
            solutionRotation: rot,
            onPath: onPath,
          );
        }
      }
      throw StateError('no tile for $dirs');
    }

    final tiles = List<ClockTile?>.filled(cols * rows, null);
    for (final cell in path) {
      tiles[cell] = makeTile(needed[cell]!, true);
    }
    // Decoys.
    for (var i = 0; i < tiles.length; i++) {
      if (tiles[i] != null) continue;
      final type = TileType.values[rng.nextInt(level >= 4 ? 3 : 2)];
      final rot = rng.nextInt(4);
      tiles[i] = ClockTile(
        type: type,
        rotation: rot,
        solutionRotation: rot,
        onPath: false,
      );
    }
    final board = ClockBoard(
      cols: cols,
      rows: rows,
      tiles: [for (final t in tiles) t!],
      entryRow: entryRow,
      exitRow: exitRow,
      path: path,
    );

    // Riveted tiles from level 5: a few path tiles stay correct and
    // locked, so the player works around fixed brass.
    if (level >= 5) {
      final candidates = [...path]..shuffle(rng);
      final lockCount = min(1 + level ~/ 12, 4);
      var locked = 0;
      for (final cell in candidates) {
        if (locked >= lockCount) break;
        final t = board.tiles[cell];
        board.tiles[cell] = ClockTile(
          type: t.type,
          rotation: t.solutionRotation,
          solutionRotation: t.solutionRotation,
          onPath: true,
          locked: true,
        );
        locked++;
      }
    }

    // Scramble every rotatable tile; guarantee not already solved
    // and at least two path tiles need turning.
    for (var attempt = 0; attempt < 60; attempt++) {
      for (final t in board.tiles) {
        if (!t.locked) t.rotation = rng.nextInt(4);
      }
      final wrongPath =
          path.where((i) => !board.tiles[i].isCorrect).length;
      if (!board.solved && wrongPath >= 2) break;
      if (attempt == 59) {
        // Force two path tiles wrong.
        var forced = 0;
        for (final i in path) {
          final t = board.tiles[i];
          if (!t.locked && forced < 2) {
            t.rotation = (t.solutionRotation + 1) % 4;
            if (!t.isCorrect) forced++;
          }
        }
      }
    }
    return board;
  }
}
