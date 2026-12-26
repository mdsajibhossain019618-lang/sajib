// Moon Bakery Merge pure game logic: 5x4 merge board, 8 pastry tiers,
// customer orders, energy-per-spawn, combo, unlimited level scaling
// with a guaranteed-winnable energy budget. No Flutter imports, so
// every rule is unit-testable.
import 'dart:math';

const kCols = 5;
const kRows = 4;
const kCells = kCols * kRows; // 20
const kMaxTier = 8;

/// Pastry tiers 1..8 (index 0 = tier 1).
const kTierNames = [
  'Moon Bun','Star Cookie','Crescent Croissant','Berry Tart','Mooncake','Galaxy Donut','Aurora Cake','Golden Moon Cake',
];

/// Tier-1-equivalent value of a pastry: merging preserves total value
/// (two tier-t pastries = one tier-(t+1) pastry), which is what makes the
/// winnable-energy proof below exact.
int pastryValue(int tier) => 1 << (tier - 1);

class LevelSpec {
  const LevelSpec({
    required this.level,
    required this.orders,
    required this.startPastries,
    required this.energy,
    required this.minSpawnsNeeded,
  });
  final int level;

  /// Customer orders: the tier each customer wants delivered.
  final List<int> orders;

  /// Tiers of the pastries already growing on the board at level start.
  final List<int> startPastries;

  /// Energy budget. One spawn (grow a new pastry) costs 1 energy.
  final int energy;

  /// Worst-case spawns needed if every spawn were only tier 1 and
  /// the player never wastes a merge. [energy] is always above this
  /// (slack shrinks as levels rise, but never below a safe floor),
  /// so every level is guaranteed winnable without any power-up.
  final int minSpawnsNeeded;

  int get orderValue => orders.fold(0, (s, t) => s + pastryValue(t));
  int get startValue => startPastries.fold(0, (s, t) => s + pastryValue(t));
}

/// Unlimited levels, gradually harder: more orders, higher-tier
/// orders, and a tighter energy slack (60% spare early, easing to a
/// 15% floor). Order tiers are capped at 6 so a level stays a
/// satisfying few minutes, never a 128-pastry grind; tiers 7-8 remain
/// reachable by merging past the orders for score.
LevelSpec levelSpec(int level) {
  final l = max<int>(1, level);
  final orderCount = 3 + min<int>(2, (l - 1) ~/ 6); // 3 -> 4 (L7) -> 5 (L13)
  final baseTier = 2 + min<int>(2, (l - 1) ~/ 10); // 2 -> 3 (L11) -> 4 (L21)
  final orders = <int>[
    for (var i = 0; i < orderCount; i++)
      min<int>(
        baseTier +
            ((i + l ~/ 3) % 2) +
            (l % 5 == 0 && i == orderCount - 1 ? 1 : 0),
        6,
      ),
  ];
  // Starting pastries are only tier 1-2, always usable toward any order
  // (orders are tier 2+), so their full value counts in the proof.
  final startCount = min<int>(4 + (l - 1) ~/ 8, 7);
  final startPastries = <int>[
    for (var i = 0; i < startCount; i++) (i + l) % 3 == 0 ? 2 : 1,
  ];
  final orderValue = orders.fold(0, (s, t) => s + pastryValue(t));
  final startValue = startPastries.fold(0, (s, t) => s + pastryValue(t));
  final minSpawns = max<int>(0, orderValue - startValue);
  final slackRate = max(0.15, 0.60 - (l - 1) * 0.01);
  final slack = max<int>(4, (minSpawns * slackRate).ceil());
  return LevelSpec(
    level: l,
    orders: orders,
    startPastries: startPastries,
    energy: minSpawns + slack,
    minSpawnsNeeded: minSpawns,
  );
}

/// The merge board: cells[row][col], 0 = empty, 1..8 = pastry tier.
class BakeryBoard {
  BakeryBoard(this.cells);
  factory BakeryBoard.empty() =>
      BakeryBoard(List.generate(kRows, (_) => List.filled(kCols, 0)));
  final List<List<int>> cells;

  int get itemCount =>
      cells.fold(0, (s, row) => s + row.where((c) => c > 0).length);
  bool get isFull => itemCount >= kCells;
  int get totalValue => cells.fold(
      0, (s, row) => s + row.where((c) => c > 0).fold(0, (a, c) => a + pastryValue(c)));

  List<(int, int)> get emptyCells => [
        for (var r = 0; r < kRows; r++)
          for (var c = 0; c < kCols; c++)
            if (cells[r][c] == 0) (r, c),
      ];

  bool hasTier(int tier) => cells.any((row) => row.contains(tier));

  /// First cell holding [tier], or null.
  (int, int)? findTier(int tier) {
    for (var r = 0; r < kRows; r++) {
      for (var c = 0; c < kCols; c++) {
        if (cells[r][c] == tier) return (r, c);
      }
    }
    return null;
  }

  /// True when two same-tier pastries below the max tier can merge.
  bool get hasMergeablePair {
    final counts = <int, int>{};
    for (final row in cells) {
      for (final c in row) {
        if (c > 0 && c < kMaxTier) counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    return counts.values.any((n) => n >= 2);
  }
}

/// Deal the starting pastries onto scattered cells (seeded per level so
/// a replay starts from the same garden; spawns stay random).
BakeryBoard buildBoard(int level, {int? seed}) {
  final spec = levelSpec(level);
  final rng = Random(seed ?? (level * 104729 + 7));
  final board = BakeryBoard.empty();
  final spots = <(int, int)>[
    for (var r = 0; r < kRows; r++)
      for (var c = 0; c < kCols; c++) (r, c),
  ]..shuffle(rng);
  for (var i = 0; i < spec.startPastries.length; i++) {
    final (r, c) = spots[i];
    board.cells[r][c] = spec.startPastries[i];
  }
  return board;
}

/// Tier of a freshly grown pastry. Mostly tier 1, sometimes tier 2
/// (tier 3 joins rarely on later levels). Every spawn is worth at
/// least 1, so bonus tiers only help the winnable budget.
int spawnTier(int level, Random rng) {
  final roll = rng.nextDouble();
  if (level >= 15 && roll < 0.10) return 3;
  if (roll < 0.35) return 2;
  return 1;
}

/// Grow a pastry in a random empty cell. Returns the cell, or null when
/// the board is full (caller must not charge energy then).
(int, int)? spawnPastry(BakeryBoard board, int tier, Random rng) {
  final empty = board.emptyCells;
  if (empty.isEmpty) return null;
  final cell = empty[rng.nextInt(empty.length)];
  board.cells[cell.$1][cell.$2] = tier;
  return cell;
}

enum MergeOutcome { merged, moved, wrongTier, maxTier, emptySource }

/// Tap/drag [from] onto [to]: same tier merges into the next tier
/// (result stays at [to]), empty [to] just moves the pastry, different
/// tiers are rejected with no penalty. Mutates the board only on
/// merged/moved. Returns the outcome and the resulting tier.
(MergeOutcome, int) mergeOrMove(
    BakeryBoard board, (int, int) from, (int, int) to) {
  if (from == to) return (MergeOutcome.wrongTier, board.cells[to.$1][to.$2]);
  final src = board.cells[from.$1][from.$2];
  final dst = board.cells[to.$1][to.$2];
  if (src == 0) return (MergeOutcome.emptySource, dst);
  if (dst == 0) {
    board.cells[to.$1][to.$2] = src;
    board.cells[from.$1][from.$2] = 0;
    return (MergeOutcome.moved, src);
  }
  if (src != dst) return (MergeOutcome.wrongTier, dst);
  if (src >= kMaxTier) return (MergeOutcome.maxTier, dst);
  board.cells[to.$1][to.$2] = src + 1;
  board.cells[from.$1][from.$2] = 0;
  return (MergeOutcome.merged, src + 1);
}

/// Deliver one order: removes a pastry of exactly [tier] if present.
/// Returns the cell it came from, or null when not deliverable.
(int, int)? deliverOrder(BakeryBoard board, int tier) {
  final cell = board.findTier(tier);
  if (cell == null) return null;
  board.cells[cell.$1][cell.$2] = 0;
  return cell;
}

/// Can merges alone (no new spawns) produce a pastry of [tier]?
/// Binary denominations: total value of pastries at or below the tier
/// reaching the tier's value is sufficient to build it.
bool canReachTier(BakeryBoard board, int tier) {
  if (board.hasTier(tier)) return true;
  var value = 0;
  for (final row in board.cells) {
    for (final c in row) {
      if (c > 0 && c < tier) value += pastryValue(c);
    }
  }
  return value >= pastryValue(tier);
}

/// True when the player is truly stuck: no energy to grow, and no
/// remaining order can be reached by merging what is on the board.
/// (A full board with a mergeable pair or a deliverable order is
/// never a loss; power-ups / second chance also rescue.)
bool isStuck(BakeryBoard board, List<int> remainingOrders, int energy) {
  if (remainingOrders.isEmpty) return false;
  if (energy > 0 && !board.isFull) return false;
  if (remainingOrders.any((t) => canReachTier(board, t))) return false;
  // Full board, energy left, but a merge frees a cell to grow into.
  if (energy > 0 && board.hasMergeablePair) return false;
  return true;
}

/// Shuffle power-up: rearrange every pastry to a new cell. If that
/// leaves no mergeable pair (the classic stuck garden), the closest
/// two tiers are nudged together so a merge is always possible.
/// Returns true when a nudge was applied.
bool shuffleBoard(BakeryBoard board, Random rng) {
  final pastries = <int>[
    for (final row in board.cells)
      for (final c in row)
        if (c > 0) c,
  ]..shuffle(rng);
  final spots = <(int, int)>[
    for (var r = 0; r < kRows; r++)
      for (var c = 0; c < kCols; c++) (r, c),
  ]..shuffle(rng);
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      board.cells[r][c] = 0;
    }
  }
  for (var i = 0; i < pastries.length; i++) {
    board.cells[spots[i].$1][spots[i].$2] = pastries[i];
  }
  if (pastries.length < 2 || board.hasMergeablePair) return false;
  // Nudge: raise the lower of the closest tier pair to match.
  final sorted = [...pastries]..sort();
  var bestGap = 99;
  var raiseFrom = -1;
  var raiseTo = -1;
  for (var i = 0; i + 1 < sorted.length; i++) {
    final gap = sorted[i + 1] - sorted[i];
    if (gap > 0 && gap < bestGap && sorted[i] < kMaxTier) {
      bestGap = gap;
      raiseFrom = sorted[i];
      raiseTo = sorted[i + 1];
    }
  }
  if (raiseFrom < 0) return false;
  final cell = board.findTier(raiseFrom)!;
  board.cells[cell.$1][cell.$2] = raiseTo;
  return true;
}

/// Second-chance rescue: clear up to [count] lowest-tier pastries to
/// free growing space. Returns how many were cleared.
int clearLowest(BakeryBoard board, int count) {
  final occupied = <(int, int, int)>[
    for (var r = 0; r < kRows; r++)
      for (var c = 0; c < kCols; c++)
        if (board.cells[r][c] > 0) (board.cells[r][c], r, c),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var cleared = 0;
  for (final (_, r, c) in occupied) {
    if (cleared >= count) break;
    board.cells[r][c] = 0;
    cleared++;
  }
  return cleared;
}

/// Combo streak: merge again within 5s to raise the multiplier
/// (x5 cap). A slow merge resets to x1.
int nextCombo(int combo, double secondsSinceLastMerge) {
  if (secondsSinceLastMerge > 5) return 1;
  return min(combo + 1, 5);
}

/// Score banked for a merge (after the pop animation): bigger pastries
/// and hotter combos pay more.
int mergeScore(int newTier, int combo) => newTier * 15 * combo;

/// Score for delivering a customer order.
int deliverScore(int tier, int combo) => tier * 50 + max(0, combo - 1) * 10;
