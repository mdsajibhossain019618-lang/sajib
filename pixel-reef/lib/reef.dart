// Pixel Reef core logic (pure Dart, unit-tested).
//
// A reef picture (procedural pixel art: fish, turtle, starfish,
// seahorse, jellyfish, whale over coral/sand/seaweed) is covered by
// murky coloured pixel groups. A conveyor belt of shooters queues up
// below the board: the FRONT shooter fires only at a connected group
// of its own colour. Tapping a matching group clears those murky
// pixels and reveals the picture underneath; tapping a wrong-colour
// group costs a heart. The shooter queue is built from the actual
// groups on the board (one shooter per group, shuffled), so the
// front shooter's colour ALWAYS has a tappable group — every level
// is guaranteed playable to the end. Power-ups rebuild the queue the
// same way, preserving that guarantee.
import 'dart:math';

/// Murky cover colours (indices into the UI palette).
const int kMurkyColors = 6;

/// True-picture palette indices (UI maps these to glossy colours).
class Pic {
  static const deepWater = 0;
  static const midWater = 1;
  static const lightWater = 2;
  static const sand = 3;
  static const coralPink = 4;
  static const coralOrange = 5;
  static const seaweed = 6;
  static const fishYellow = 7;
  static const fishTeal = 8;
  static const bubble = 9;
  static const purple = 10;
  static const starRed = 11;
  static const turtleGreen = 12;
  static const shellCream = 13;
  static const ink = 14;
}

class Cell {
  Cell(this.murky, this.picture);
  int murky; // cover colour index
  final int picture; // revealed picture colour index
  bool cleared = false;
}

class LevelSpec {
  const LevelSpec({
    required this.level,
    required this.cols,
    required this.rows,
    required this.colors,
    required this.estGroups,
    required this.seconds,
    required this.scene,
  });
  final int level;
  final int cols;
  final int rows;
  final int colors;
  final int estGroups;
  final int seconds;
  final int scene; // which reef creature is hidden in the picture
  int get pixels => cols * rows;
}

/// Unlimited levels, steadily harder: bigger picture, more murky
/// colours, smaller groups (more taps), less time per group.
/// Difficulty parameters cap out so very high levels stay fair;
/// the picture/scene/seed keep changing forever.
LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final cols = min(12, 8 + (l - 1) ~/ 3);
  final rows = min(14, 10 + (l - 1) ~/ 3);
  final colors = min(kMurkyColors, 3 + (l - 1) ~/ 4);
  final avgGroup = max(4.0, 6.5 - l * 0.06);
  final estGroups = max(8, (cols * rows / avgGroup).round());
  final secPerGroup = max(3.2, 6.5 - l * 0.07);
  return LevelSpec(
    level: l,
    cols: cols,
    rows: rows,
    colors: colors,
    estGroups: estGroups,
    seconds: (estGroups * secPerGroup).ceil(),
    scene: (l - 1) % 6,
  );
}

class Board {
  Board(this.spec, this.cells, this.queue, this.seconds, this.totalGroups);
  final LevelSpec spec;
  final List<Cell> cells; // row-major, length cols*rows
  final List<int> queue; // conveyor shooters, front = queue.first
  final int seconds;
  final int totalGroups;
  int get remaining => cells.where((c) => !c.cleared).length;
  int get clearedCount => cells.where((c) => c.cleared).length;
}

bool _inEllipse(
    double x, double y, double cx, double cy, double rx, double ry) {
  final dx = (x - cx) / rx;
  final dy = (y - cy) / ry;
  return dx * dx + dy * dy <= 1;
}

bool _inTriangle(double x, double y, List<(double, double)> p) {
  double sign(double ax, double ay, double bx, double by) =>
      (x - bx) * (ay - by) - (ax - bx) * (y - by);
  final d1 = sign(p[0].$1, p[0].$2, p[1].$1, p[1].$2);
  final d2 = sign(p[1].$1, p[1].$2, p[2].$1, p[2].$2);
  final d3 = sign(p[2].$1, p[2].$2, p[0].$1, p[0].$2);
  final neg = (d1 < 0) || (d2 < 0) || (d3 < 0);
  final pos = (d1 > 0) || (d2 > 0) || (d3 > 0);
  return !(neg && pos);
}

/// The hidden reef picture colour at normalised (x, y) in 0..1.
int pictureAt(int scene, double x, double y, Random rng,
    List<(double, double, double)> bubbles) {
  // Water gradient + caustic light stripes.
  var c = y < 0.34
      ? Pic.lightWater
      : y < 0.68
          ? Pic.midWater
          : Pic.deepWater;
  if (((x * 7 + y * 3) % 1.0) < 0.16 && y < 0.8) c = Pic.lightWater;

  // Sand floor with a wavy top edge.
  final sandTop = 0.86 + 0.02 * sin(x * 12);
  if (y > sandTop) c = Pic.sand;

  // Seaweed strands.
  for (final base in [0.07, 0.16, 0.86, 0.94]) {
    final sway = base + 0.025 * sin(y * 14 + base * 40);
    if ((x - sway).abs() < 0.02 && y > 0.42 && y <= sandTop + 0.02) {
      c = Pic.seaweed;
    }
  }
  // Coral clusters on the sand (left pink, right orange, mid purple).
  for (final (cx, col) in [
    (0.18, Pic.coralPink),
    (0.82, Pic.coralOrange),
    (0.55, Pic.purple)
  ]) {
    for (var i = 0; i < 5; i++) {
      final bx = cx + (i - 2) * 0.045;
      final by = 0.90 - (i.isEven ? 0.045 : 0.0);
      if (_inEllipse(x, y, bx, by, 0.035, 0.07)) c = col;
    }
  }
  // Shell on the sand.
  if (_inEllipse(x, y, 0.36, 0.93, 0.06, 0.04)) c = Pic.shellCream;

  // The hidden creature, by scene.
  switch (scene % 6) {
    case 0: // Tropical fish
      if (_inTriangle(x, y, [(0.24, 0.42), (0.10, 0.28), (0.10, 0.56)])) {
        c = Pic.coralOrange;
      }
      if (_inEllipse(x, y, 0.52, 0.42, 0.30, 0.17)) c = Pic.fishYellow;
      if (_inEllipse(x, y, 0.52, 0.42, 0.30, 0.17) && x > 0.44 && x < 0.54) {
        c = Pic.coralOrange; // stripe
      }
      if (_inTriangle(x, y, [(0.46, 0.30), (0.58, 0.16), (0.64, 0.32)])) {
        c = Pic.coralPink; // fin
      }
      if (_inEllipse(x, y, 0.70, 0.38, 0.045, 0.045)) c = Pic.bubble;
      if (_inEllipse(x, y, 0.71, 0.38, 0.022, 0.022)) c = Pic.ink;
    case 1: // Sea turtle
      for (final (fx, fy) in [(0.28, 0.30), (0.28, 0.60), (0.68, 0.62)]) {
        if (_inEllipse(x, y, fx, fy, 0.10, 0.055)) c = Pic.turtleGreen;
      }
      if (_inEllipse(x, y, 0.48, 0.45, 0.27, 0.20)) c = Pic.turtleGreen;
      if (_inEllipse(x, y, 0.48, 0.45, 0.20, 0.14)) c = Pic.seaweed;
      if (_inEllipse(x, y, 0.48, 0.45, 0.11, 0.075)) c = Pic.turtleGreen;
      if (_inEllipse(x, y, 0.82, 0.40, 0.075, 0.075)) c = Pic.seaweed;
      if (_inEllipse(x, y, 0.845, 0.38, 0.02, 0.02)) c = Pic.ink;
    case 2: // Starfish
      final dx = x - 0.5, dy = y - 0.46;
      final r = sqrt(dx * dx + dy * dy);
      final ang = atan2(dy, dx);
      final starR = 0.20 + 0.13 * pow(0.5 + 0.5 * cos(ang * 5 + pi / 2), 1.4);
      if (r < starR) c = Pic.starRed;
      if (r < starR * 0.55 && ((x * 22).floor() + (y * 22).floor()).isEven) {
        c = Pic.coralOrange;
      }
      if (_inEllipse(x, y, 0.5, 0.46, 0.045, 0.045)) c = Pic.shellCream;
    case 3: // Seahorse (chain of circles along an S-curve)
      for (var i = 0; i <= 10; i++) {
        final t = i / 10;
        final cx = 0.5 + 0.13 * sin(t * pi * 1.5);
        final cy = 0.22 + t * 0.52;
        final rr = 0.085 - 0.045 * (t - 0.35).abs();
        if (_inEllipse(x, y, cx, cy, rr, rr)) c = Pic.coralOrange;
      }
      if (_inEllipse(x, y, 0.56, 0.20, 0.075, 0.075)) c = Pic.coralOrange;
      if (_inEllipse(x, y, 0.66, 0.22, 0.07, 0.03)) {
        c = Pic.coralOrange; // snout
      }
      if (_inTriangle(x, y, [(0.44, 0.42), (0.30, 0.34), (0.34, 0.54)])) {
        c = Pic.fishYellow; // back fin
      }
      if (_inEllipse(x, y, 0.575, 0.19, 0.018, 0.018)) c = Pic.ink;
    case 4: // Jellyfish
      if (y < 0.46 && _inEllipse(x, y, 0.5, 0.46, 0.24, 0.26)) c = Pic.purple;
      if (y < 0.42 && _inEllipse(x, y, 0.5, 0.42, 0.16, 0.18)) {
        c = Pic.coralPink;
      }
      for (final base in [0.34, 0.44, 0.56, 0.66]) {
        final sway = base + 0.03 * sin(y * 16 + base * 30);
        if ((x - sway).abs() < 0.018 && y >= 0.46 && y < 0.80) {
          c = Pic.coralPink;
        }
      }
      if (_inEllipse(x, y, 0.43, 0.34, 0.02, 0.02)) c = Pic.ink;
      if (_inEllipse(x, y, 0.57, 0.34, 0.02, 0.02)) c = Pic.ink;
    default: // Whale
      if (_inTriangle(x, y, [(0.20, 0.44), (0.06, 0.30), (0.08, 0.58)])) {
        c = Pic.fishTeal;
      }
      if (_inEllipse(x, y, 0.52, 0.46, 0.34, 0.19)) c = Pic.fishTeal;
      if (_inEllipse(x, y, 0.52, 0.54, 0.30, 0.12) && y > 0.50) c = Pic.bubble;
      if (_inTriangle(x, y, [(0.52, 0.60), (0.44, 0.74), (0.62, 0.64)])) {
        c = Pic.fishTeal; // flipper
      }
      if (_inEllipse(x, y, 0.74, 0.42, 0.022, 0.022)) c = Pic.ink;
  }

  // Rising bubbles on top of everything.
  for (final (bx, by, br) in bubbles) {
    final d = sqrt(pow(x - bx, 2) + pow(y - by, 2));
    if ((d - br).abs() < 0.012) c = Pic.bubble;
  }
  return c;
}

/// Connected group of uncleared same-colour pixels containing [start]
/// (empty if that cell is already cleared).
List<int> floodGroup(List<Cell> cells, int cols, int rows, int start) {
  if (start < 0 || start >= cells.length || cells[start].cleared) return [];
  final color = cells[start].murky;
  final seen = <int>{start};
  final stack = [start];
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final cx = i % cols, cy = i ~/ cols;
    for (final (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      final nx = cx + dx, ny = cy + dy;
      if (nx < 0 || ny < 0 || nx >= cols || ny >= rows) continue;
      final j = ny * cols + nx;
      if (!seen.contains(j) && !cells[j].cleared && cells[j].murky == color) {
        seen.add(j);
        stack.add(j);
      }
    }
  }
  return seen.toList();
}

/// Every remaining group, as (colour, cell indices).
List<(int, List<int>)> allGroups(List<Cell> cells, int cols, int rows) {
  final assigned = List<bool>.filled(cells.length, false);
  final groups = <(int, List<int>)>[];
  for (var i = 0; i < cells.length; i++) {
    if (cells[i].cleared || assigned[i]) continue;
    final g = floodGroup(cells, cols, rows, i);
    for (final j in g) {
      assigned[j] = true;
    }
    groups.add((cells[i].murky, g));
  }
  return groups;
}

/// Shooter queue from the groups actually on the board: one shooter
/// per group, shuffled. This is the playability guarantee — the front
/// colour always exists on the board until it is fired.
List<int> queueFromGroups(List<(int, List<int>)> groups, Random rng,
    {int? frontFirst}) {
  final colors = [for (final g in groups) g.$1]..shuffle(rng);
  if (frontFirst != null && colors.contains(frontFirst)) {
    colors.remove(frontFirst);
    colors.insert(0, frontFirst);
  }
  return colors;
}

/// Build a level board. Deterministic for a given [seed] (tests).
Board buildBoard(int level, {int? seed}) {
  final spec = specForLevel(level);
  final rng = Random(seed ?? (level * 7919 + 104729));
  final bubbles = <(double, double, double)>[
    for (var i = 0; i < 9; i++)
      (
        0.08 + rng.nextDouble() * 0.84,
        0.06 + rng.nextDouble() * 0.6,
        0.02 + rng.nextDouble() * 0.03
      ),
  ];

  // Murky clusters: blob centres, each cell joins a nearby centre
  // (distance + noise), so groups are organic blobs, not stripes.
  final groupTarget = spec.estGroups;
  final centers = <(double, double)>[
    for (var i = 0; i < groupTarget; i++)
      (rng.nextDouble() * spec.cols, rng.nextDouble() * spec.rows),
  ];
  final clusterOf = List<int>.filled(spec.pixels, 0);
  for (var y = 0; y < spec.rows; y++) {
    for (var x = 0; x < spec.cols; x++) {
      var best = 0;
      var bestScore = double.infinity;
      for (var i = 0; i < centers.length; i++) {
        final dx = x - centers[i].$1, dy = y - centers[i].$2;
        final score = dx * dx + dy * dy + rng.nextDouble() * 2.2;
        if (score < bestScore) {
          bestScore = score;
          best = i;
        }
      }
      clusterOf[y * spec.cols + x] = best;
    }
  }
  // Colour each cluster, avoiding neighbours' colours where possible
  // so neighbouring groups stay visually separate.
  final neighbours = List.generate(groupTarget, (_) => <int>{});
  for (var y = 0; y < spec.rows; y++) {
    for (var x = 0; x < spec.cols; x++) {
      final a = clusterOf[y * spec.cols + x];
      if (x + 1 < spec.cols) {
        final b = clusterOf[y * spec.cols + x + 1];
        if (a != b) {
          neighbours[a].add(b);
          neighbours[b].add(a);
        }
      }
      if (y + 1 < spec.rows) {
        final b = clusterOf[(y + 1) * spec.cols + x];
        if (a != b) {
          neighbours[a].add(b);
          neighbours[b].add(a);
        }
      }
    }
  }
  final clusterColor = List<int>.filled(groupTarget, -1);
  final order = List.generate(groupTarget, (i) => i)..shuffle(rng);
  for (final i in order) {
    final used = {
      for (final n in neighbours[i])
        if (clusterColor[n] >= 0) clusterColor[n],
    };
    final choices = [
      for (var c = 0; c < spec.colors; c++)
        if (!used.contains(c)) c,
    ];
    clusterColor[i] = choices.isEmpty
        ? rng.nextInt(spec.colors)
        : choices[rng.nextInt(choices.length)];
  }

  final cells = <Cell>[
    for (var y = 0; y < spec.rows; y++)
      for (var x = 0; x < spec.cols; x++)
        Cell(
          clusterColor[clusterOf[y * spec.cols + x]],
          pictureAt(spec.scene, (x + 0.5) / spec.cols, (y + 0.5) / spec.rows,
              rng, bubbles),
        ),
  ];
  final groups = allGroups(cells, spec.cols, spec.rows);
  final queue = queueFromGroups(groups, rng);
  final secPerGroup = max(3.2, 6.5 - spec.level * 0.07);
  final seconds = max(45, (groups.length * secPerGroup).ceil());
  return Board(spec, cells, queue, seconds, groups.length);
}

/// Recolor power-up target: the colour (other than the front
/// shooter's) with the fewest murky pixels left. Recolouring all of
/// those to the front colour merges them into front-colour groups.
/// Returns -1 when only the front colour remains.
int recolorTarget(List<Cell> cells, int frontColor) {
  final counts = <int, int>{};
  for (final c in cells) {
    if (!c.cleared) counts[c.murky] = (counts[c.murky] ?? 0) + 1;
  }
  int? best;
  for (final e in counts.entries) {
    if (e.key == frontColor) continue;
    if (best == null || e.value < counts[best]!) best = e.key;
  }
  return best ?? -1;
}

/// Combo grows when groups are cleared quickly (within 4s), else 1.
int nextCombo(int current, double secondsSinceLastClear) {
  if (current <= 0) return 1;
  return secondsSinceLastClear <= 4.0 ? min(current + 1, 9) : 1;
}

/// Score for clearing [groupSize] pixels at [combo]. Applied by the
/// UI only AFTER the clear animation finishes.
int comboScore(int groupSize, int combo) => groupSize * 10 * max(1, combo);
