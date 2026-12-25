// Candy Conveyor pure game logic (testable, no Flutter widgets).
import 'dart:math';

class LevelSpec {
  const LevelSpec(this.level, this.colors, this.target, this.seconds);
  final int level;
  final int colors; // candy flavours in play (3..6)
  final int target; // candies to sort to win
  final int seconds; // time limit
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final colors = min(6, 3 + (l - 1) ~/ 4);
  final target = min(60, 12 + (l - 1) * 2);
  // ~4.5s per candy early, tightening to ~2.2s, never impossible.
  final perCandy = max(2.2, 4.5 - (l - 1) * 0.06);
  final seconds = (target * perCandy).round();
  return LevelSpec(l, colors, target, seconds);
}

/// Deterministic candy queue for a level: every candy's flavour is
/// one of the boxes in play, so the level is always solvable, and
/// no flavour repeats more than 3 times in a row.
List<int> candyQueue(int level, int count, int colors) {
  final rng = Random(level * 7919 + 13);
  final q = <int>[];
  var run = 0;
  var last = -1;
  for (var i = 0; i < count; i++) {
    var c = rng.nextInt(colors);
    if (c == last) {
      run++;
      if (run >= 3) {
        c = (c + 1 + rng.nextInt(colors - 1)) % colors;
        run = 0;
      }
    } else {
      run = 1;
    }
    last = c;
    q.add(c);
  }
  return q;
}

class CandyGame {
  CandyGame(this.level)
      : spec = specForLevel(level),
        queue = candyQueue(
            level, specForLevel(level).target + 40, specForLevel(level).colors);

  final int level;
  final LevelSpec spec;
  final List<int> queue;
  int index = 0; // front candy position in queue
  int sorted = 0;
  int hearts = 3;
  int combo = 0;
  int score = 0;
  int goldenLeft = 0; // golden-box charges (any flavour)

  int get front => queue[index];
  List<int> get visible => queue.sublist(index, min(queue.length, index + 6));
  bool get won => sorted >= spec.target;
  bool get lost => hearts <= 0;

  /// Sort front candy into [box]. Returns points banked (0 on wrong).
  /// Score is applied by caller AFTER the fly animation via [bank].
  bool trySort(int box) {
    if (won || lost) return false;
    if (goldenLeft > 0) {
      goldenLeft--;
      _advance();
      return true;
    }
    if (box == front) {
      _advance();
      return true;
    }
    hearts--;
    combo = 0;
    return false;
  }

  void _advance() {
    index++;
    sorted++;
    combo = min(5, combo + 1);
  }

  /// Bank score for a correct sort (called after animation).
  int bank() {
    final pts = 10 * (combo < 1 ? 1 : combo);
    score += pts;
    return pts;
  }
}
