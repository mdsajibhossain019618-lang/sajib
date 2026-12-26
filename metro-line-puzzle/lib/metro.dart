import 'dart:math';

// Directions 0=N,1=E,2=S,3=W
const dirs = [(-1, 0), (0, 1), (1, 0), (0, -1)];
int opp(int d) => (d + 2) % 4;

class Tile {
  Tile(this.base, this.rot, {this.locked = false, this.onPath = false});
  final int base;
  int rot;
  final bool locked;
  final bool onPath;
  int get mask {
    var m = 0;
    for (var d = 0; d < 4; d++) {
      if (base & (1 << d) != 0) m |= 1 << ((d + rot) % 4);
    }
    return m;
  }

  bool opens(int d) => mask & (1 << d) != 0;
}

class LevelSpec {
  const LevelSpec(this.size, this.time, this.moves);
  final int size, time, moves;
}

LevelSpec specFor(int level) {
  final size = level < 4 ? 4 : level < 10 ? 5 : level < 20 ? 6 : 7;
  final time = max(45, 150 - level * 2);
  return LevelSpec(size, time, size * size * 3);
}

class MetroBoard {
  MetroBoard(this.size, this.tiles, this.start, this.end, this.path);
  final int size;
  final List<Tile> tiles;
  final int start;
  final int end;
  final List<int> path;

  (List<int>, bool) trace() {
    // DFS over connected track (handles T branches): find route to end,
    // else return furthest reachable set for progress glow.
    final reachable = <int>[];
    List<int>? solution;
    void dfs(int r, int c, int from, List<int> route, Set<String> seen) {
      if (solution != null) return;
      final idx = r * size + c;
      final tile = tiles[idx];
      if (!tile.opens(from)) return;
      if (!seen.add('$idx-$from')) return;
      route.add(idx);
      if (!reachable.contains(idx)) reachable.add(idx);
      if (idx == end && tile.opens(1)) {
        solution = List.of(route);
        return;
      }
      for (var d = 0; d < 4; d++) {
        if (d == from || !tile.opens(d)) continue;
        final nr = r + dirs[d].$1, nc = c + dirs[d].$2;
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
        dfs(nr, nc, opp(d), route, seen);
        if (solution != null) return;
      }
      route.removeLast();
    }

    dfs(start ~/ size, start % size, 3, [], {});
    return solution != null ? (solution!, true) : (reachable, false);
  }

  bool get solved => trace().$2;
}

int maskFor(Set<int> ds) => ds.fold(0, (m, d) => m | (1 << d));

MetroBoard generate(int level, Random rng) {
  final size = specFor(level).size;
  List<int>? path;
  for (var attempt = 0; attempt < 500 && path == null; attempt++) {
    final startRow = rng.nextInt(size);
    final cells = <int>[startRow * size];
    final used = <int>{cells.first};
    var r = startRow, c = 0;
    while (c < size - 1) {
      final options = <(int, int)>[];
      for (final d in [1, 0, 2]) {
        final nr = r + dirs[d].$1, nc = c + dirs[d].$2;
        if (nr < 0 || nr >= size || nc >= size) continue;
        if (used.contains(nr * size + nc)) continue;
        options.add((nr, nc));
        if (d == 1) options.add((nr, nc));
      }
      if (options.isEmpty) break;
      final pick = options[rng.nextInt(options.length)];
      r = pick.$1;
      c = pick.$2;
      cells.add(r * size + c);
      used.add(r * size + c);
      if (cells.length > size * size) break;
    }
    if (c == size - 1 && cells.length >= size) path = cells;
  }
  path ??= List.generate(size, (i) => (size ~/ 2) * size + i);
  final pathSet = path.toSet();
  final tiles = <Tile>[];
  for (var i = 0; i < size * size; i++) {
    if (pathSet.contains(i)) {
      final pos = path.indexOf(i);
      final openings = <int>{};
      openings.add(pos == 0 ? 3 : _dirBetween(i, path[pos - 1], size));
      openings.add(
          pos == path.length - 1 ? 1 : _dirBetween(i, path[pos + 1], size));
      if (level >= 6 && rng.nextDouble() < 0.18) openings.add(rng.nextInt(4));
      var rot = rng.nextInt(4);
      if (rot == 0) rot = 1 + rng.nextInt(3);
      tiles.add(Tile(maskFor(openings), rot, onPath: true));
    } else {
      final kinds = [
        maskFor({0, 2}),
        maskFor({0, 1}),
        maskFor({0, 1, 2}),
        maskFor({0, 1, 2, 3})
      ];
      tiles.add(Tile(kinds[rng.nextInt(kinds.length)], rng.nextInt(4)));
    }
  }
  final board = MetroBoard(size, tiles, path.first, path.last, path);
  if (board.solved) {
    final mid = tiles[path[path.length ~/ 2]];
    mid.rot = (mid.rot + 1) % 4;
  }
  return board;
}

int _dirBetween(int from, int to, int size) {
  final dr = to ~/ size - from ~/ size;
  final dc = to % size - from % size;
  for (var d = 0; d < 4; d++) {
    if (dirs[d].$1 == dr && dirs[d].$2 == dc) return d;
  }
  return 1;
}

bool tileCorrect(Tile t) => t.mask == t.base;
