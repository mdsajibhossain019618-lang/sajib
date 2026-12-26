// Honeycomb Harvest pure game logic: 7x8 hex board (odd-r offset
// coordinates), tap a connected same-colour chain of 3+ to harvest,
// gravity + refill, dead-board reshuffle, unlimited levels with
// 3 -> 6 colours. No Flutter imports, so every rule is unit-testable.
import 'dart:math';

const kCols = 7;
const kRows = 8;
const kCells = kCols * kRows; // 56
const kMinChain = 3;
const kRainbow = 99; // wildcard comb cell (Rainbow Comb power-up)
const kEmpty = -1;

/// Honey flavours (index = cell colour). Colours unlock 3 -> 6.
const kColourNames = [
  'Amber Honey',
  'Berry Jam',
  'Mint Nectar',
  'Bluebell Dew',
  'Plum Syrup',
  'Poppy Red',
];

typedef Cell = (int row, int col);

class LevelSpec {
  const LevelSpec({
    required this.level,
    required this.colours,
    required this.moves,
    required this.seconds,
    required this.jarTarget,
  });
  final int level;
  final int colours; // 3..6
  final int moves;
  final int seconds;

  /// Honey cells to harvest to fill the jar and win.
  final int jarTarget;
}

/// Unlimited levels, gradually harder: a new colour every 4 levels
/// (3 at L1, 4 at L5, 5 at L9, 6 at L13+), a bigger jar, a tighter
/// harvest-per-move average and less time per move.
///
/// Guaranteed playable/winnable: the board is always generated (and
/// reshuffled after a harvest) with at least one chain of 3+, and
/// jarTarget / moves stays below 3, so harvesting even the smallest
/// legal chain on every move fills the jar before moves run out.
/// Power-ups are never required.
LevelSpec levelSpec(int level) {
  final l = max<int>(1, level);
  final colours = 3 + min<int>(3, (l - 1) ~/ 4);
  final jarTarget = 24 + min<int>(48, (l - 1) * 2); // 24 -> 72 cap
  // Average cells needed per move: 2.2 early, easing up to 2.9.
  final avgNeeded = 2.2 + min<double>(0.7, (l - 1) * 0.03);
  final moves = (jarTarget / avgNeeded).ceil();
  // Seconds per move: 14 early, tightening to an 8s floor.
  final secPerMove = 14.0 - min<double>(6.0, (l - 1) * 0.25);
  final seconds = (moves * secPerMove).round();
  return LevelSpec(
    level: l,
    colours: colours,
    moves: moves,
    seconds: seconds,
    jarTarget: jarTarget,
  );
}

/// Hex neighbours in odd-r offset coordinates, via axial conversion
/// (q = col - (row - (row&1)) / 2, r = row) so the six directions
/// are exact for both even and odd rows.
List<Cell> neighbours(Cell cell) {
  final (row, col) = cell;
  final q = col - (row - (row & 1)) ~/ 2;
  const dirs = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)];
  final out = <Cell>[];
  for (final (dq, dr) in dirs) {
    final nq = q + dq;
    final nr = row + dr;
    final ncol = nq + (nr - (nr & 1)) ~/ 2;
    if (nr >= 0 && nr < kRows && ncol >= 0 && ncol < kCols) {
      out.add((nr, ncol));
    }
  }
  return out;
}

class HoneyBoard {
  HoneyBoard(this.colours, this.cells);
  final int colours;

  /// cells[row][col]: colour 0..colours-1, kRainbow, or kEmpty
  /// (only transiently, between pop and refill).
  final List<List<int>> cells;

  int at(Cell c) => cells[c.$1][c.$2];
  void set(Cell c, int v) => cells[c.$1][c.$2] = v;

  HoneyBoard clone() =>
      HoneyBoard(colours, [for (final row in cells) List<int>.of(row)]);
}

/// Connected same-colour chain containing [start] (flood fill over
/// hex neighbours). Rainbow wildcard cells join any chain they touch;
/// tapping a rainbow itself harvests the largest chain touching it
/// plus the rainbow cell(s) connected to that chain.
Set<Cell> chainAt(HoneyBoard board, Cell start) {
  final value = board.at(start);
  if (value == kEmpty) return {};
  if (value == kRainbow) {
    // Largest neighbouring colour chain wins.
    Set<Cell> best = {};
    final seenColours = <int>{};
    for (final n in neighbours(start)) {
      final v = board.at(n);
      if (v == kEmpty || v == kRainbow || seenColours.contains(v)) continue;
      seenColours.add(v);
      final chain = chainAt(board, n);
      if (chain.length > best.length) best = chain;
    }
    if (best.isEmpty) return {start};
    return {...best, start};
  }
  final chain = <Cell>{start};
  final stack = <Cell>[start];
  while (stack.isNotEmpty) {
    final c = stack.removeLast();
    for (final n in neighbours(c)) {
      if (chain.contains(n)) continue;
      final v = board.at(n);
      if (v == value || v == kRainbow) {
        chain.add(n);
        stack.add(n);
      }
    }
  }
  return chain;
}

/// Largest harvestable chain on the board (empty if dead board).
Set<Cell> largestChain(HoneyBoard board) {
  var best = <Cell>{};
  final seen = <Cell>{};
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      final cell = (r, c);
      if (seen.contains(cell) || board.at(cell) == kEmpty) continue;
      final chain = chainAt(board, cell);
      // Only mark same-colour members seen; a rainbow can belong to
      // several candidate chains, so leave it for other colours.
      for (final m in chain) {
        if (board.at(m) != kRainbow) seen.add(m);
      }
      if (chain.length > best.length) best = chain;
    }
  }
  return best;
}

bool hasMove(HoneyBoard board) => largestChain(board).length >= kMinChain;

/// Fresh board for [level], guaranteed to contain a chain of 3+.
HoneyBoard buildBoard(int level, Random rng) {
  final spec = levelSpec(level);
  final board = HoneyBoard(spec.colours, [
    for (var r = 0; r < kRows; r++)
      [for (var c = 0; c < kCols; c++) rng.nextInt(spec.colours)],
  ]);
  ensurePlayable(board, rng);
  return board;
}

/// If the board is dead (no chain of 3+), reshuffle the existing
/// cells until playable; if shuffling alone cannot fix it (e.g. a
/// near-monochrome spread), plant a guaranteed chain. Returns true
/// when a reshuffle/plant actually happened.
bool ensurePlayable(HoneyBoard board, Random rng) {
  if (hasMove(board)) return false;
  final values = [
    for (var r = 0; r < kRows; r++)
      for (var c = 0; c < kCols; c++)
        if (board.cells[r][c] != kEmpty) board.cells[r][c],
  ];
  for (var attempt = 0; attempt < 60; attempt++) {
    values.shuffle(rng);
    var i = 0;
    for (var r = 0; r < kRows; r++) {
      for (var c = 0; c < kCols; c++) {
        if (board.cells[r][c] != kEmpty) board.cells[r][c] = values[i++];
      }
    }
    if (hasMove(board)) return true;
  }
  // Plant a horizontal chain of 3 on the bottom row (adjacent in
  // odd-r coordinates) so the player can always move.
  final colour = rng.nextInt(board.colours);
  final startCol = rng.nextInt(kCols - 2);
  for (var i = 0; i < 3; i++) {
    board.cells[kRows - 1][startCol + i] = colour;
  }
  return true;
}

/// Player Shuffle power-up: shuffle all cells, then guarantee a move.
void shuffleBoard(HoneyBoard board, Random rng) {
  final values = [
    for (var r = 0; r < kRows; r++)
      for (var c = 0; c < kCols; c++) board.cells[r][c],
  ]..shuffle(rng);
  var i = 0;
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      board.cells[r][c] = values[i++];
    }
  }
  ensurePlayable(board, rng);
}

/// Remove [cells], let each column fall (gravity) and refill the top
/// with fresh random colours. Rainbow cells fall like any other.
void harvestAndRefill(HoneyBoard board, Set<Cell> cells, Random rng) {
  for (final c in cells) {
    board.set(c, kEmpty);
  }
  for (var col = 0; col < kCols; col++) {
    final kept = <int>[
      for (var r = kRows - 1; r >= 0; r--)
        if (board.cells[r][col] != kEmpty) board.cells[r][col],
    ];
    var write = kRows - 1;
    for (final v in kept) {
      board.cells[write--][col] = v;
    }
    while (write >= 0) {
      board.cells[write--][col] = rng.nextInt(board.colours);
    }
  }
}

/// Bee Bomb blast: the tapped cell plus all hex neighbours.
Set<Cell> bombCells(HoneyBoard board, Cell centre) => {
      centre,
      ...neighbours(centre),
    }.where((c) => board.at(c) != kEmpty).toSet();

/// Score for one harvest: 10 per cell times the combo multiplier
/// (x1..x5), plus a bonus for long chains.
int harvestScore(int cellCount, int combo) {
  final mult = combo.clamp(1, 5);
  final longBonus = cellCount > kMinChain
      ? (cellCount - kMinChain) * (cellCount - kMinChain) * 5
      : 0;
  return cellCount * 10 * mult + longBonus;
}
