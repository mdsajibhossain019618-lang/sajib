// Treasure Map Tiles core logic (pure Dart, unit-tested).
import 'dart:math';

class LevelSpec {
  const LevelSpec(this.cols, this.rows, this.seconds, this.previewSeconds, this.moves);
  final int cols, rows, seconds, moves;
  final double previewSeconds;
  int get pairs => cols * rows ~/ 2;
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  // 4x3 -> 4x4 -> 5x4 -> 6x4 -> 6x5 -> 6x6 cap, unlimited levels.
  final dims = l <= 2
      ? (4, 3)
      : l <= 5
          ? (4, 4)
          : l <= 9
              ? (5, 4)
              : l <= 14
                  ? (6, 4)
                  : l <= 20
                      ? (6, 5)
                      : (6, 6);
  final pairs = dims.$1 * dims.$2 ~/ 2;
  final preview = max(1.5, 5.0 - (l - 1) * 0.12);
  final int seconds = max(45, pairs * 9 - min(40, l));
  final moves = pairs * 3 + 6;
  return LevelSpec(dims.$1, dims.$2, seconds, preview, moves);
}

/// 19 treasure symbols; each level uses [pairs] of them, exactly twice.
const int kSymbolCount = 19;

List<int> buildDeck(int pairs, Random rng) {
  final symbols = List.generate(kSymbolCount, (i) => i)..shuffle(rng);
  final deck = <int>[];
  for (var i = 0; i < pairs; i++) {
    deck.add(symbols[i % kSymbolCount]);
    deck.add(symbols[i % kSymbolCount]);
  }
  deck.shuffle(rng);
  return deck;
}

bool isPair(List<int> deck, int a, int b) => a != b && deck[a] == deck[b];

int matchScore(int combo) => 100 * combo.clamp(1, 5);
int nextCombo(int combo, bool ok) => ok ? min(5, combo + 1) : 1;

/// Index pair for Hint: first unmatched symbol with its mate, or null.
List<int>? hintPair(List<int> deck, Set<int> matched) {
  for (var i = 0; i < deck.length; i++) {
    if (matched.contains(i)) continue;
    for (var j = i + 1; j < deck.length; j++) {
      if (!matched.contains(j) && deck[j] == deck[i]) return [i, j];
    }
  }
  return null;
}
