// Rose Garden Pairs core logic: memory-match deck generation and
// level scaling. Pure Dart so it is unit-testable without Flutter.
import 'dart:math';

class LevelConfig {
  const LevelConfig({
    required this.level,
    required this.pairs,
    required this.cols,
    required this.moves,
    required this.previewMs,
  });
  final int level;
  final int pairs; // number of rose pairs on the board
  final int cols;
  final int moves; // pair-attempts allowed
  final int previewMs; // cards shown face-up at level start
  int get cards => pairs * 2;
  int get rows => cards ~/ cols;
}

/// Unlimited levels. Board grows 4 -> 6 -> 8 -> 10 -> 12 pairs,
/// preview shrinks and the move allowance tightens, but a player
/// with perfect memory always finishes in `pairs` attempts, far
/// inside the limit, so every level is guaranteed winnable.
LevelConfig levelConfig(int level) {
  final l = max(1, level);
  final tier = min(4, (l - 1) ~/ 6); // new board size every 6 levels
  final pairs = 4 + tier * 2;
  final cols = pairs <= 8 ? 4 : (pairs == 10 ? 5 : 6);
  // Generous early, tighter later, never below pairs + 6.
  final slack = max(6, 14 - (l - 1) ~/ 4);
  final moves = pairs * 2 + slack;
  final previewMs = max(900, 2600 - (l - 1) * 60);
  return LevelConfig(
    level: l,
    pairs: pairs,
    cols: cols,
    moves: moves,
    previewMs: previewMs,
  );
}

/// A shuffled deck: each rose id 0..pairs-1 appears exactly twice.
/// The two copies are never dealt side by side horizontally on the
/// first shuffle attempt (a few retries), so no free pair is given.
List<int> generateDeck(int pairs, int cols, Random rng) {
  final deck = <int>[for (var i = 0; i < pairs; i++) ...[i, i]];
  for (var attempt = 0; attempt < 12; attempt++) {
    deck.shuffle(rng);
    var adjacent = false;
    for (var i = 0; i < deck.length - 1; i++) {
      if ((i + 1) % cols != 0 && deck[i] == deck[i + 1]) {
        adjacent = true;
        break;
      }
    }
    if (!adjacent) break;
  }
  return deck;
}

bool isMatch(List<int> deck, int a, int b) =>
    a != b && a >= 0 && b >= 0 && a < deck.length && b < deck.length &&
    deck[a] == deck[b];

/// Score for a matched pair; consecutive matches build a combo.
int pairScore(int combo) => 100 + max(0, combo - 1) * 50;

/// 3 stars for finishing with plenty of moves spare.
int starsFor(int movesLeft, int movesLimit) {
  if (movesLimit <= 0) return 1;
  final ratio = movesLeft / movesLimit;
  if (ratio >= 0.45) return 3;
  if (ratio >= 0.22) return 2;
  return 1;
}

/// Indices of one unmatched pair (for the rewarded Hint power-up),
/// or an empty set when everything is matched.
Set<int> hintPair(List<int> deck, Set<int> matched) {
  final firstSeen = <int, int>{};
  for (var i = 0; i < deck.length; i++) {
    if (matched.contains(i)) continue;
    final prev = firstSeen[deck[i]];
    if (prev != null) return {prev, i};
    firstSeen[deck[i]] = i;
  }
  return {};
}
