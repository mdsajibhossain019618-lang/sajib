// Robot Repair Sort pure game logic (testable, no Flutter widgets).
// Robot parts ride the lab conveyor; each robot bin needs one part
// kind (gear / battery / antenna / wheel / chip / claw).
import 'dart:math';

class LevelSpec {
  const LevelSpec(this.level, this.kinds, this.target, this.seconds);
  final int level;
  final int kinds; // part kinds / robot bins in play (3..6)
  final int target; // candies to sort to win
  final int seconds; // time limit
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final kinds = min(6, 3 + (l - 1) ~/ 4);
  final target = min(60, 12 + (l - 1) * 2);
  // ~4.5s per part early, tightening to ~2.2s, never impossible.
  final perPart = max(2.2, 4.5 - (l - 1) * 0.06);
  final seconds = (target * perPart).round();
  return LevelSpec(l, kinds, target, seconds);
}

/// Deterministic part queue for a level: every part's kind is one
/// of the robot bins in play, so the level is always solvable, and
/// no kind repeats more than 3 times in a row.
List<int> partQueue(int level, int count, int kinds) {
  final rng = Random(level * 7919 + 13);
  final q = <int>[];
  var run = 0;
  var last = -1;
  for (var i = 0; i < count; i++) {
    var c = rng.nextInt(kinds);
    if (c == last) {
      run++;
      if (run >= 3) {
        c = (c + 1 + rng.nextInt(kinds - 1)) % kinds;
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

class RobotGame {
  RobotGame(this.level)
      : spec = specForLevel(level),
        queue = partQueue(
            level, specForLevel(level).target + 40, specForLevel(level).kinds);

  final int level;
  final LevelSpec spec;
  final List<int> queue;
  int index = 0; // front part position in queue
  int sorted = 0;
  int hearts = 3;
  int combo = 0;
  int score = 0;
  int extraBinLeft = 0; // Extra Bin charges (any robot accepts)

  int get front => queue[index];
  List<int> get visible => queue.sublist(index, min(queue.length, index + 6));
  bool get won => sorted >= spec.target;
  bool get lost => hearts <= 0;

  /// Sort front part into robot bin [box]. True on correct.
  /// Score is applied by caller AFTER the fly animation via [bank].
  bool trySort(int box) {
    if (won || lost) return false;
    if (extraBinLeft > 0) {
      extraBinLeft--;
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

extension RobotGameShuffle on RobotGame {
  /// Shuffle power-up: reshuffle the upcoming parts (front part
  /// included) so a stuck run breaks up. Kinds stay in play, so the
  /// level remains solvable.
  void shuffleUpcoming(int seed) {
    final rng = Random(seed);
    final rest = queue.sublist(index);
    rest.shuffle(rng);
    queue.replaceRange(index, queue.length, rest);
  }
}
