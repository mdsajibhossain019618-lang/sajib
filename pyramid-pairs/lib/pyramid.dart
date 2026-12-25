// Pyramid Pairs core logic: layered pyramid tile-pair matching.
// Tiles sit in a pyramid (wide bottom row, narrow top). A tile is
// FREE when no remaining tile sits on top of it. Boards are generated
// by simulating a legal removal order and assigning matching symbols
// to consecutive removals, so every level is guaranteed solvable.
import 'dart:math';

class Tile {
  Tile(this.id, this.row, this.col, this.symbol);
  final int id;
  final int row; // 0 = top
  final int col;
  int symbol;
  bool removed = false;
}

class PyramidBoard {
  PyramidBoard(this.tiles, this.rows);
  final List<Tile> tiles;
  final int rows;
  /// Shuffle earthquake: when fewer than 2 tiles are free the board
  /// is structurally stuck, so Shuffle unlocks every remaining tile.
  bool quake = false;

  int get remaining => tiles.where((t) => !t.removed).length;
  int get total => tiles.length;
  bool get cleared => remaining == 0;

  /// Bottom row is free; a tile unlocks when both supporting tiles
  /// below it — (r+1,c) and (r+1,c+1) — have been removed, so the
  /// pyramid crumbles upward as pairs are matched.
  bool isFree(Tile t) {
    if (t.removed) return false;
    if (quake) return true;
    for (final o in tiles) {
      if (o.removed || o.row != t.row + 1) continue;
      if (o.col == t.col || o.col == t.col + 1) return false;
    }
    return true;
  }

  List<Tile> freeTiles() => [for (final t in tiles) if (isFree(t)) t];

  /// A free matching pair, or null if the player is stuck.
  (Tile, Tile)? findPair() {
    // Endgame: last two tiles, one supporting the other, same symbol
    // — they crumble together.
    if (remaining == 2) {
      final left = [for (final t in tiles) if (!t.removed) t];
      if (left[0].symbol == left[1].symbol) return (left[0], left[1]);
    }
    final free = freeTiles();
    for (var i = 0; i < free.length; i++) {
      for (var j = i + 1; j < free.length; j++) {
        if (free[i].symbol == free[j].symbol) return (free[i], free[j]);
      }
    }
    return null;
  }

  /// Reassign symbols of remaining tiles so the board is solvable
  /// again (same removal-order construction).
  void shuffle(Random rng, int symbolCount) {
    final left = [for (final t in tiles) if (!t.removed) t];
    // Guarantee at least one currently-free pair: give two free
    // tiles the same symbol, then pair up the rest by removal order.
    if (freeTiles().length < 2 && left.length > 2) quake = true;
    final free = freeTiles();
    if (free.length >= 2 && left.length >= 2) {
      free.shuffle(rng);
      final s = rng.nextInt(symbolCount);
      free[0].symbol = s;
      free[1].symbol = s;
      final rest = [for (final t in left) if (t != free[0] && t != free[1]) t];
      final order = _removalOrder(rest, rng,
          extraGone: {free[0].id, free[1].id});
      _assignPairs(order, rng, symbolCount);
      return;
    }
    final order = _removalOrder(left, rng);
    _assignPairs(order, rng, symbolCount);
  }

  /// True if [upper] cannot become free until [lower] is removed,
  /// so they must never be partners (both must be free together).
  bool _depends(Tile upper, Tile lower) {
    if (lower.row <= upper.row) return false;
    final span = lower.row - upper.row;
    return lower.col >= upper.col && lower.col <= upper.col + span;
  }

  void _assignPairs(List<Tile> order, Random rng, int symbolCount) {
    final list = List<Tile>.of(order);
    for (var i = 0; i + 1 < list.length; i += 2) {
      bool related(Tile a, Tile b) => _depends(a, b) || _depends(b, a);
      if (related(list[i], list[i + 1])) {
        // Swap partner with a later tile that is unrelated to both.
        for (var j = i + 2; j < list.length; j++) {
          if (!related(list[i], list[j])) {
            final tmp = list[i + 1];
            list[i + 1] = list[j];
            list[j] = tmp;
            break;
          }
        }
      }
      final sym = rng.nextInt(symbolCount);
      list[i].symbol = sym;
      list[i + 1].symbol = sym;
    }
  }

  List<Tile> _removalOrder(List<Tile> pool, Random rng,
      {Set<int> extraGone = const {}}) {
    final gone = <int>{
      for (final t in tiles) if (t.removed) t.id,
      ...extraGone,
    };
    final left = List<Tile>.of(pool);
    final order = <Tile>[];
    bool freeNow(Tile t) {
      for (final o in tiles) {
        if (gone.contains(o.id) || o.row != t.row + 1) continue;
        if (o.col == t.col || o.col == t.col + 1) return false;
      }
      return true;
    }

    while (left.isNotEmpty) {
      final free = [for (final t in left) if (freeNow(t)) t];
      // Bottom-up structure always has a free tile while tiles remain.
      final pick = free[rng.nextInt(free.length)];
      order.add(pick);
      gone.add(pick.id);
      left.remove(pick);
    }
    return order;
  }
}

/// Level shape: rows grow 6 -> 9, symbols 6 -> 12, time tightens.
class LevelSpec {
  const LevelSpec(this.rows, this.symbols, this.seconds);
  final int rows;
  final int symbols;
  final int seconds;
  int get tiles { var n = 0; for (var r = 0; r < rows; r++) { n += r + 2; } return n.isOdd ? n + 1 : n; }
}

LevelSpec specForLevel(int level) {
  final rows = min(6 + (level - 1) ~/ 4, 9);
  final symbols = min(6 + (level - 1) ~/ 3, 12);
  final tiles = LevelSpec(rows, symbols, 0).tiles;
  final seconds = max(90, tiles * 6 - min(level, 60) * 2);
  return LevelSpec(rows, symbols, seconds);
}

int _rawCount(int rows) { var n = 0; for (var r = 0; r < rows; r++) { n += r + 2; } return n; }

PyramidBoard generateBoard(int level, [Random? rng]) {
  final r = rng ?? Random();
  final spec = specForLevel(level);
  final tiles = <Tile>[];
  var id = 0;
  // Row r (0=top) has r+2 tiles except top row has 2, giving an even
  // total: rows=6 -> 2+3+4+5+6+7=27 -> pad bottom +1 = 28.
  for (var row = 0; row < spec.rows; row++) {
    var count = row + 2;
    if (row == spec.rows - 1 && _rawCount(spec.rows).isOdd) count += 1;
    for (var c = 0; c < count; c++) {
      tiles.add(Tile(id++, row, c, 0));
    }
  }
  final board = PyramidBoard(tiles, spec.rows);
  board.shuffle(r, spec.symbols);
  return board;
}
