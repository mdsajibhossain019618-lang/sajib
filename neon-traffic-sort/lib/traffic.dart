// Neon Traffic Sort pure game logic: neon cars queue in lanes, the
// NEXT garage colour is shown, tap an unblocked front car of that
// colour to send it to its garage. Blocked (behind another car) or
// wrong-colour taps cost a heart. No Flutter imports: unit-testable.
import 'dart:math';

/// Car colour indices (UI maps these to neon paint + garage).
const List<String> kColorNames = [
  'Cyan',
  'Amber',
  'Magenta',
  'Lime',
  'Violet',
  'Coral',
];

class LevelSpec {
  const LevelSpec({
    required this.level,
    required this.lanes,
    required this.colors,
    required this.cars,
    required this.seconds,
  });
  final int level;
  final int lanes;
  final int colors;
  final int cars;
  final int seconds;

  /// Deepest lane the board can show for this spec.
  int get maxDepth => (cars + lanes - 1) ~/ lanes;
}

/// Unlimited levels, gradually harder: more lanes (3->5), more
/// colours (3->6), more cars (9->36, deeper blocking), and tighter
/// time per car (5.0s -> ~2.2s). Everything caps so very high
/// levels stay playable on a phone screen.
LevelSpec levelSpec(int level) {
  final l = max(1, level);
  final lanes = l < 4 ? 3 : (l < 10 ? 4 : 5);
  final colors = l < 3 ? 3 : (l < 7 ? 4 : (l < 14 ? 5 : 6));
  final cars = min(36, 9 + (l - 1) * 2);
  final perCar = max(2.2, 5.0 - (l - 1) * 0.12);
  final seconds = max(20, (cars * perCar).round());
  return LevelSpec(
      level: l, lanes: lanes, colors: colors, cars: cars, seconds: seconds);
}

enum TapOutcome { correct, wrongColor, blocked, ignored }

class TrafficGame {
  TrafficGame._(this.spec, this.lanes, this.nextOrder, this.counts)
      : hearts = 3,
        secondsLeft = spec.seconds;

  final LevelSpec spec;

  /// Lanes of car colour indices, front car first (index 0 is the
  /// unblocked car nearest the garages; later indices are blocked
  /// behind it).
  final List<List<int>> lanes;

  /// Garage order: colours are sorted one garage at a time, so the
  /// NEXT colour is nextOrder[garageIndex] until its count is done.
  final List<int> nextOrder;

  /// Total cars per colour in nextOrder order.
  final List<int> counts;

  int garageIndex = 0;
  int sortedInGarage = 0;
  int sorted = 0;
  int hearts;
  int score = 0;
  int combo = 0;
  int bestCombo = 0;
  int secondsLeft;
  bool secondChanceUsed = false;
  bool extraLaneUsed = false;

  /// Cars sent but not yet arrived at the garage. Score/combo land
  /// only in [arrive], after the arrival animation in the UI.
  int _inFlight = 0;
  DateTime? _lastArrivalAt;

  int get totalCars => spec.cars;
  bool get isWon => sorted >= totalCars;
  bool get isLost => hearts <= 0 || secondsLeft <= 0;
  bool get isOver => isWon || isLost;
  int get inFlight => _inFlight;

  /// NEXT colour to sort, or -1 when everything is sorted.
  int get nextColor =>
      garageIndex < nextOrder.length ? nextOrder[garageIndex] : -1;

  /// Cars of the NEXT colour still to send (including in flight).
  int get nextRemaining => garageIndex < counts.length
      ? counts[garageIndex] - sortedInGarage - _inFlight
      : 0;

  double get progress => totalCars == 0 ? 1 : sorted / totalCars;

  /// True when [lane]/[index] is the unblocked front car.
  bool isFront(int lane, int index) =>
      lane >= 0 && lane < lanes.length && index == 0 && lanes[lane].isNotEmpty;

  /// Lane indices whose front car matches the NEXT colour.
  List<int> correctLanes() => [
        for (var l = 0; l < lanes.length; l++)
          if (lanes[l].isNotEmpty && lanes[l].first == nextColor) l,
      ];

  /// Hint power-up: a lane with a correct front car, or -1.
  int hintLane() {
    final lanesOk = correctLanes();
    return lanesOk.isEmpty ? -1 : lanesOk.first;
  }

  /// Tap the car at [lane]/[index] (index 0 = front).
  ///
  /// Correct: the car leaves its lane immediately (unblocking the
  /// car behind) but score/combo are only applied in [arrive].
  /// Wrong colour front car, or any blocked car: lose a heart and
  /// the combo resets. Taps after game over / on empty spots are
  /// ignored (no penalty).
  TapOutcome tap(int lane, int index) {
    if (isOver || nextColor < 0) return TapOutcome.ignored;
    if (lane < 0 || lane >= lanes.length) return TapOutcome.ignored;
    if (index < 0 || index >= lanes[lane].length) return TapOutcome.ignored;
    if (index > 0) {
      _penalty();
      return TapOutcome.blocked;
    }
    if (lanes[lane].first != nextColor) {
      _penalty();
      return TapOutcome.wrongColor;
    }
    lanes[lane].removeAt(0);
    _inFlight++;
    return TapOutcome.correct;
  }

  void _penalty() {
    hearts = max(0, hearts - 1);
    combo = 0;
    _lastArrivalAt = null;
  }

  /// A sent car reached its garage: now score + combo land.
  /// Quick consecutive arrivals (within 4s) raise the multiplier,
  /// capped at x5. Returns points earned (0 if nothing in flight).
  int arrive({DateTime? now}) {
    if (_inFlight <= 0) return 0;
    _inFlight--;
    sorted++;
    sortedInGarage++;
    final at = now ?? DateTime.now();
    final quick = _lastArrivalAt != null &&
        at.difference(_lastArrivalAt!) <= const Duration(seconds: 4);
    combo = quick ? min(5, combo + 1) : 1;
    bestCombo = max(bestCombo, combo);
    _lastArrivalAt = at;
    final points = 100 * combo;
    score += points;
    if (garageIndex < counts.length && sortedInGarage >= counts[garageIndex]) {
      garageIndex++;
      sortedInGarage = 0;
    }
    return points;
  }

  /// One timer second. Returns true when time just ran out.
  bool tick() {
    if (isOver) return false;
    secondsLeft = max(0, secondsLeft - 1);
    return secondsLeft == 0;
  }

  void addTime(int seconds) => secondsLeft += seconds;

  /// Extra Lane power-up: opens a new lane and moves one blocking
  /// front car into it (a wrong-colour front if there is one, else
  /// the front of the deepest lane), revealing the car behind it.
  /// The moved car stays a front car, so solvability is preserved.
  /// Returns the source lane, or -1 if there was nothing to move.
  int extraLane() {
    var source = -1;
    for (var l = 0; l < lanes.length; l++) {
      if (lanes[l].isNotEmpty && lanes[l].first != nextColor) {
        if (source < 0 || lanes[l].length > lanes[source].length) source = l;
      }
    }
    if (source < 0) {
      for (var l = 0; l < lanes.length; l++) {
        if (lanes[l].length > 1 &&
            (source < 0 || lanes[l].length > lanes[source].length)) {
          source = l;
        }
      }
    }
    lanes.add([]);
    extraLaneUsed = true;
    if (source < 0) return -1;
    lanes.last.add(lanes[source].removeAt(0));
    return source;
  }

  /// Shuffle power-up: redistribute all remaining cars over the
  /// current lanes. Cars are re-dealt garage-order first, so every
  /// lane still holds earlier garages in front of later ones and
  /// the level stays guaranteed solvable.
  void shuffle(Random rng) {
    final remaining = <int>[];
    // Remaining per garage, in garage order (in-flight cars of the
    // current garage are already out of the lanes).
    for (var g = garageIndex; g < nextOrder.length; g++) {
      final done = g == garageIndex ? sortedInGarage + _inFlight : 0;
      for (var i = done; i < counts[g]; i++) {
        remaining.add(nextOrder[g]);
      }
    }
    for (final lane in lanes) {
      lane.clear();
    }
    _deal(remaining, lanes, rng);
  }

  /// Second chance (once per level): back to 2 hearts + 30s.
  bool secondChance() {
    if (secondChanceUsed || isWon) return false;
    secondChanceUsed = true;
    hearts = max(hearts, 2);
    secondsLeft = max(secondsLeft, 0) + 30;
    combo = 0;
    _lastArrivalAt = null;
    return true;
  }

  /// 1-3 stars for a win: base 1, +1 for hearts left, +1 for
  /// finishing with a quarter of the time to spare.
  int get stars {
    if (!isWon) return 0;
    var s = 1;
    if (hearts >= 2) s++;
    if (secondsLeft >= spec.seconds ~/ 4) s++;
    return s;
  }

  int get coinsEarned => isWon ? score ~/ 100 + stars * 15 : score ~/ 200;
}

/// Deal [cars] (already in garage order) into [lanes], always to a
/// currently-shortest lane (ties broken randomly). Because cars are
/// dealt garage by garage, each lane holds earlier-garage cars in
/// front of later-garage cars.
void _deal(List<int> cars, List<List<int>> lanes, Random rng) {
  for (final car in cars) {
    var shortest = lanes.first.length;
    for (final lane in lanes) {
      shortest = min(shortest, lane.length);
    }
    final candidates = [
      for (var l = 0; l < lanes.length; l++)
        if (lanes[l].length == shortest) l,
    ];
    lanes[candidates[rng.nextInt(candidates.length)]].add(car);
  }
}

/// Build a level. Guaranteed solvable by construction: the NEXT
/// garage colour's cars are never blocked behind a later garage's
/// car (per lane, garages are in order), so while any NEXT car
/// remains, at least one lane front is that colour — whichever
/// correct front car the player taps, the next NEXT car is again
/// reachable. Verified by simulation in the tests (levels 1-150).
TrafficGame buildLevel(int level, {Random? rng}) {
  final spec = levelSpec(level);
  final random = rng ?? Random();
  final order = List.generate(spec.colors, (i) => i)..shuffle(random);
  // Balanced counts per garage, differing by at most one car.
  final base = spec.cars ~/ spec.colors;
  final extra = spec.cars % spec.colors;
  final counts = [
    for (var i = 0; i < spec.colors; i++) base + (i < extra ? 1 : 0),
  ];
  final cars = <int>[
    for (var g = 0; g < spec.colors; g++)
      for (var i = 0; i < counts[g]; i++) order[g],
  ];
  final lanes = List.generate(spec.lanes, (_) => <int>[]);
  _deal(cars, lanes, random);
  return TrafficGame._(spec, lanes, order, counts);
}
