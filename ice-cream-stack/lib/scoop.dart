// Ice Cream Stack pure game logic (testable, no Flutter widgets).
//
// Mechanic: a scoop swings on a pendulum above the cone and its
// flavour cycles through every flavour in play, so the needed
// flavour always comes round again (guaranteed completable).
// Tap DROP: wrong flavour = heart loss; right flavour dropped too
// far off-centre = topple = heart loss; centred = perfect bonus.
// Score is banked by the caller AFTER the landing animation.
import 'dart:math';

enum DropResult { perfect, good, wrongFlavour, topple, ignored }

class LevelSpec {
  const LevelSpec(this.level, this.flavours, this.orders, this.scoopsPerOrder,
      this.seconds, this.swaySpeed, this.cycleSeconds);
  final int level;
  final int flavours; // flavours in play (3..7)
  final int orders; // order tickets to complete
  final int scoopsPerOrder; // scoops per ticket (3..8)
  final int seconds; // time limit
  final double swaySpeed; // pendulum radians/sec, rises with level
  final double cycleSeconds; // seconds per flavour change
  int get totalScoops => orders * scoopsPerOrder;
}

LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final flavours = min(7, 3 + (l - 1) ~/ 3);
  final orders = min(8, 3 + (l - 1) ~/ 5);
  final scoops = min(8, 3 + (l - 1) ~/ 4);
  // Waiting for the flavour cycle can take flavours*cycleSeconds in
  // the worst case; the per-scoop budget stays above that so every
  // level is comfortably completable, tightening gradually.
  final cycle = max(0.65, 0.95 - (l - 1) * 0.02);
  final perScoop = max(4.6, 7.5 - (l - 1) * 0.12);
  final seconds = (orders * scoops * perScoop).round();
  final sway = min(2.7, 1.15 + (l - 1) * 0.055);
  return LevelSpec(l, flavours, orders, scoops, seconds, sway, cycle);
}

/// Deterministic order tickets for a level: every scoop's flavour is
/// in play (and therefore cycles past the player), never more than
/// two of the same flavour in a row on one ticket.
List<List<int>> ordersForLevel(int level, LevelSpec spec) {
  final rng = Random(level * 104729 + 17);
  return List.generate(spec.orders, (_) {
    final ticket = <int>[];
    var run = 0;
    var last = -1;
    for (var i = 0; i < spec.scoopsPerOrder; i++) {
      var f = rng.nextInt(spec.flavours);
      if (f == last) {
        run++;
        if (run >= 2) {
          f = (f + 1 + rng.nextInt(spec.flavours - 1)) % spec.flavours;
          run = 0;
        }
      } else {
        run = 1;
      }
      last = f;
      ticket.add(f);
    }
    return ticket;
  });
}

class ScoopGame {
  ScoopGame(this.level)
      : spec = specForLevel(level),
        orders = ordersForLevel(level, specForLevel(level));

  final int level;
  final LevelSpec spec;
  final List<List<int>> orders;

  int orderIndex = 0; // current ticket
  int scoopIndex = 0; // next scoop needed on the ticket
  int ordersDone = 0;
  int placed = 0; // scoops successfully stacked (all tickets)
  int hearts = 3;
  int combo = 0;
  int score = 0;
  int perfectNext = 0; // Perfect Scoop charges (rewarded power-up)
  int _pending = 0; // points waiting for the landing animation
  bool _coneStale = false; // finished cone still shown; clear on next drop

  /// Flavours already stacked on the cone for the current ticket.
  final List<int> stacked = [];

  bool get won => ordersDone >= spec.orders;
  bool get lost => hearts <= 0;
  int get needed => won ? -1 : orders[orderIndex][scoopIndex];
  List<int> get ticket => won ? const [] : orders[orderIndex];
  int get pendingPoints => _pending;

  static const double perfectZone = 0.22; // |offset| <= this = perfect
  static const double toppleZone = 0.62; // |offset| > this = topple

  /// Drop a scoop of [flavour] at horizontal [offset] (-1..1, 0 =
  /// dead centre over the cone). Points are NOT added yet: call
  /// [bank] after the landing animation finishes.
  DropResult drop(int flavour, double offset) {
    if (won || lost) return DropResult.ignored;
    var f = flavour;
    var o = offset.clamp(-1.0, 1.0).toDouble();
    if (perfectNext > 0) {
      perfectNext--;
      f = needed;
      o = 0;
    }
    if (f != needed) {
      hearts--;
      combo = 0;
      return DropResult.wrongFlavour;
    }
    if (o.abs() > toppleZone) {
      hearts--;
      combo = 0;
      return DropResult.topple;
    }
    // First scoop of a fresh ticket: clear the finished cone.
    if (_coneStale) {
      stacked.clear();
      _coneStale = false;
    }
    final perfect = o.abs() <= perfectZone;
    combo = min(5, combo + 1);
    _pending = (perfect ? 30 : 15) * combo;
    stacked.add(f);
    placed++;
    scoopIndex++;
    if (scoopIndex >= spec.scoopsPerOrder) {
      _pending += 50; // ticket complete bonus
      ordersDone++;
      orderIndex++;
      scoopIndex = 0;
      _coneStale = true;
    }
    return perfect ? DropResult.perfect : DropResult.good;
  }

  /// Bank the pending points (called after the landing animation).
  int bank() {
    final pts = _pending;
    _pending = 0;
    score += pts;
    return pts;
  }

  /// Remove Scoop power-up: take the next needed scoop off the
  /// ticket (no score, combo kept). Completing a ticket this way
  /// still counts the order, without the bonus.
  bool removeScoop() {
    if (won || lost) return false;
    scoopIndex++;
    if (scoopIndex >= spec.scoopsPerOrder) {
      ordersDone++;
      orderIndex++;
      scoopIndex = 0;
      _coneStale = true;
    }
    return true;
  }

  /// Second chance (rewarded, once per level from the UI).
  void secondChance() {
    if (hearts < 2) hearts = 2;
  }

  int get stars => hearts >= 3 ? 3 : (hearts == 2 ? 2 : 1);
}
