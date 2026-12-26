// Kite Festival core logic: tangled kites, only clear-string (free)
// kites of the FREE colour can be cut loose. Generation builds a
// guaranteed solution order first, then tangles each kite behind
// earlier kites in that order, so every level is solvable.
import 'dart:math';

class LevelSpec {
  final int level, kites, colors, seconds;
  const LevelSpec(this.level, this.kites, this.colors, this.seconds);
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final kites = min(24, 8 + ((l - 1) * 2 ~/ 3));
  final colors = min(6, 3 + (l - 1) ~/ 4);
  final per = max(4.2, 7.5 - l * 0.06);
  return LevelSpec(l, kites, colors, (kites * per).round());
}

class Kite {
  final int id;
  final int color;
  final Set<int> blockedBy;
  bool gone = false;
  Kite(this.id, this.color, this.blockedBy);
}

class KiteBoard {
  final List<Kite> kites;
  final List<int> solution; // ids in a valid cut order
  KiteBoard(this.kites, this.solution);

  List<Kite> get remaining => kites.where((k) => !k.gone).toList();
  bool isFree(Kite k) =>
      !k.gone && k.blockedBy.every((id) => kites[id].gone);
  List<Kite> get freeKites => remaining.where(isFree).toList();

  /// FREE colour: colour of the next kite in the solution order that
  /// is still present (it is always free), so a correct move exists.
  int get freeColor {
    for (final id in solution) {
      if (!kites[id].gone) return kites[id].color;
    }
    return 0;
  }

  bool isCorrect(Kite k) => isFree(k) && k.color == freeColor;
  bool get cleared => remaining.isEmpty;

  /// Untangle power-up: free one tangled kite of the FREE colour if
  /// possible, else any tangled kite. Returns freed kite or null.
  Kite? untangleOne() {
    final tangled = remaining.where((k) => !isFree(k)).toList();
    if (tangled.isEmpty) return null;
    tangled.sort((a, b) =>
        (b.color == freeColor ? 1 : 0) - (a.color == freeColor ? 1 : 0));
    final k = tangled.first;
    k.blockedBy.clear();
    return k;
  }

  /// Wind Gust: cut up to [n] correct kites in solution order.
  List<Kite> gust(int n) {
    final cut = <Kite>[];
    for (final id in solution) {
      if (cut.length >= n) break;
      final k = kites[id];
      if (!k.gone && isCorrect(k)) {
        k.gone = true;
        cut.add(k);
      }
    }
    return cut;
  }
}

KiteBoard generateBoard(LevelSpec spec, Random rng) {
  final ids = List.generate(spec.kites, (i) => i)..shuffle(rng);
  final kites = List.generate(
      spec.kites, (i) => Kite(i, rng.nextInt(spec.colors), <int>{}));
  // Tangle: kite at solution position p is blocked by 1-2 kites
  // earlier in the solution (never itself / later), keeping the
  // solution order valid. First two stay free so play starts fast.
  for (var p = 2; p < ids.length; p++) {
    final blockers = 1 + (rng.nextDouble() < 0.45 ? 1 : 0);
    for (var b = 0; b < blockers; b++) {
      kites[ids[p]].blockedBy.add(ids[rng.nextInt(p)]);
    }
  }
  return KiteBoard(kites, ids);
}

/// Combo multiplier 1..5, score banked after fly animation in UI.
int comboMultiplier(int combo) => min(5, 1 + combo ~/ 3);
int cutScore(int combo) => 100 * comboMultiplier(combo);
