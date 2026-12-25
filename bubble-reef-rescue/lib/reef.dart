// Bubble Reef Rescue board logic (pure Dart, unit-tested).
//
// Tap a connected same-colour cluster of 3+ bubbles to pop it.
// Some bubbles trap a sea friend (fish / turtle / starfish);
// popping a cluster that contains a friend bubble frees that friend.
// Freed friends are the level target. After a pop, bubbles above
// fall (gravity) and new bubbles refill from the top. The board is
// guaranteed playable: generation plants clusters, and after every
// refill a dead board (no 3+ cluster) is reshuffled, and at least
// one trapped friend is always inside a poppable cluster.
import 'dart:math';

const int kCols = 8;
const int kRows = 10;
const int kMinCluster = 3;

/// Friend kinds trapped inside bubbles.
const int kFriendNone = -1;
const int kFriendFish = 0;
const int kFriendTurtle = 1;
const int kFriendStar = 2;

class Bubble {
  Bubble(this.id, this.color, this.row, this.col, {this.friend = kFriendNone});
  final int id;
  int color; // 0..colors-1
  int row;
  int col;
  int friend; // kFriendNone or a friend kind
  bool get hasFriend => friend != kFriendNone;
}

class LevelSpec {
  const LevelSpec(this.colors, this.target, this.moves, this.seconds);
  final int colors; // bubble colours in play
  final int target; // sea friends to free
  final int moves;
  final int seconds;
}

/// Unlimited levels, gradually harder: colours 3 -> 6, target up,
/// moves/time grow slower than the target so later levels bite.
LevelSpec specForLevel(int level) {
  final l = max(1, level);
  final int colors = min(3 + (l - 1) ~/ 3, 6);
  final int target = min(3 + (l - 1) ~/ 2, 12);
  final int moves = 14 + target + min(l ~/ 5, 4);
  final int seconds = min(75 + target * 6, 150);
  return LevelSpec(colors, target, moves, seconds);
}

/// Score for popping [count] bubbles at combo multiplier [combo]
/// (1..5). Bigger clusters pay a growing bonus.
int clusterScore(int count, int combo) {
  if (count <= 0) return 0;
  final base = count * 10 + max(0, count - kMinCluster) * 15;
  return base * combo.clamp(1, 5).toInt();
}

class ReefBoard {
  ReefBoard._(this.colors, this._rng, this.bubbles);

  final int colors;
  final Random _rng;
  final List<Bubble> bubbles; // always kCols*kRows, one per cell
  int _nextId = 0;

  Bubble at(int row, int col) =>
      bubbles.firstWhere((b) => b.row == row && b.col == col);

  int get friendsOnBoard => bubbles.where((b) => b.hasFriend).length;

  /// Connected same-colour cluster containing [start] (4-direction).
  List<Bubble> clusterOf(Bubble start) {
    final seen = <int>{start.id};
    final stack = [start];
    final out = <Bubble>[];
    while (stack.isNotEmpty) {
      final b = stack.removeLast();
      out.add(b);
      for (final (dr, dc) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final r = b.row + dr, c = b.col + dc;
        if (r < 0 || r >= kRows || c < 0 || c >= kCols) continue;
        final n = at(r, c);
        if (n.color == start.color && seen.add(n.id)) stack.add(n);
      }
    }
    return out;
  }

  /// Every poppable cluster (size >= 3), each bubble counted once.
  List<List<Bubble>> poppableClusters() {
    final seen = <int>{};
    final out = <List<Bubble>>[];
    for (final b in bubbles) {
      if (!seen.add(b.id)) continue;
      final cluster = clusterOf(b);
      seen.addAll(cluster.map((x) => x.id));
      if (cluster.length >= kMinCluster) out.add(cluster);
    }
    return out;
  }

  bool get hasMove => poppableClusters().isNotEmpty;

  /// Biggest poppable cluster, preferring one that frees a friend
  /// (used by the Hint power-up). Null on a dead board.
  List<Bubble>? bestCluster() {
    final clusters = poppableClusters();
    if (clusters.isEmpty) return null;
    clusters.sort((a, b) {
      final af = a.any((x) => x.hasFriend) ? 1 : 0;
      final bf = b.any((x) => x.hasFriend) ? 1 : 0;
      if (af != bf) return bf - af;
      return b.length - a.length;
    });
    return clusters.first;
  }

  /// True when at least one trapped friend sits in a poppable cluster.
  bool get friendReachable =>
      poppableClusters().any((c) => c.any((b) => b.hasFriend));

  /// Remove [popped], apply gravity per column and refill from the
  /// top with fresh bubbles. [spawnFriends] new trapped friends are
  /// placed on refill bubbles (so the target stays reachable even
  /// after early frees). Returns the number of friends freed.
  /// Afterwards the board is guaranteed playable (see [ensurePlayable]).
  int popAndRefill(List<Bubble> popped, {int spawnFriends = 0}) {
    final poppedIds = popped.map((b) => b.id).toSet();
    final freed = popped.where((b) => b.hasFriend).length;
    bubbles.removeWhere((b) => poppedIds.contains(b.id));
    // Gravity: survivors in each column sink to the bottom.
    for (var c = 0; c < kCols; c++) {
      final column = bubbles.where((b) => b.col == c).toList()
        ..sort((a, b) => b.row.compareTo(a.row));
      var row = kRows - 1;
      for (final b in column) {
        b.row = row--;
      }
      // Refill the empty top cells.
      final fresh = <Bubble>[];
      while (row >= 0) {
        fresh.add(Bubble(_nextId++, _rng.nextInt(colors), row, c));
        row--;
      }
      bubbles.addAll(fresh);
      if (spawnFriends > 0 && fresh.isNotEmpty) {
        // Spread spawned friends over refill bubbles, one per column
        // pass; the caller caps spawnFriends to what is still needed.
        final pick = fresh[_rng.nextInt(fresh.length)];
        if (!pick.hasFriend) {
          pick.friend = _rng.nextInt(3);
          spawnFriends--;
        }
      }
    }
    ensurePlayable();
    return freed;
  }

  /// Guarantee a playable board: reshuffle colours until a 3+ cluster
  /// exists (dead-board reshuffle), and make sure a trapped friend is
  /// inside a poppable cluster by recolouring its neighbours.
  /// Returns true if a reshuffle/recolour happened.
  bool ensurePlayable() {
    var changed = false;
    var guard = 0;
    while (!hasMove && guard++ < 200) {
      _shuffleColors();
      changed = true;
    }
    if (!hasMove) {
      // Deterministic fallback: plant a horizontal triple.
      final c = at(kRows - 1, 0).color;
      at(kRows - 1, 1).color = c;
      at(kRows - 1, 2).color = c;
      changed = true;
    }
    if (friendsOnBoard > 0 && !friendReachable) {
      // Recolour two neighbours of a trapped friend to its colour so
      // the friend's cluster becomes poppable.
      final friend = bubbles.firstWhere((b) => b.hasFriend);
      final neighbours = <Bubble>[];
      for (final (dr, dc) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final r = friend.row + dr, c = friend.col + dc;
        if (r >= 0 && r < kRows && c >= 0 && c < kCols) {
          neighbours.add(at(r, c));
        }
      }
      neighbours.shuffle(_rng);
      for (final n in neighbours.take(2)) {
        n.color = friend.color;
      }
      changed = true;
    }
    return changed;
  }

  void _shuffleColors() {
    final colorsList = [for (final b in bubbles) b.color]..shuffle(_rng);
    for (var i = 0; i < bubbles.length; i++) {
      bubbles[i].color = colorsList[i];
    }
  }

  /// Bomb power-up area: 3x3 around [center] (clipped to the board).
  List<Bubble> bombArea(Bubble center) => [
        for (final b in bubbles)
          if ((b.row - center.row).abs() <= 1 &&
              (b.col - center.col).abs() <= 1)
            b,
      ];

  /// Rainbow power-up: every bubble of [color].
  List<Bubble> allOfColor(int color) =>
      bubbles.where((b) => b.color == color).toList();
}

/// Generate a fresh board for [level]: random colours with planted
/// clusters (so early pops feel good), [LevelSpec.target] trapped
/// friends spread over the board, guaranteed playable.
ReefBoard generateBoard(int level, Random rng) {
  final spec = specForLevel(level);
  final bubbles = <Bubble>[];
  var id = 0;
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      bubbles.add(Bubble(id++, rng.nextInt(spec.colors), r, c));
    }
  }
  final board = ReefBoard._(spec.colors, rng, bubbles).._nextId = id;
  // Plant a few same-colour blobs so clusters exist from move one.
  for (var i = 0; i < 7; i++) {
    final seed = bubbles[rng.nextInt(bubbles.length)];
    final color = rng.nextInt(spec.colors);
    seed.color = color;
    for (final (dr, dc) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      final r = seed.row + dr, c = seed.col + dc;
      if (r >= 0 && r < kRows && c >= 0 && c < kCols && rng.nextBool()) {
        board.at(r, c).color = color;
      }
    }
  }
  // Trap the target number of friends, spread out (no two adjacent
  // if possible) so rescues happen all over the reef.
  final shuffled = List.of(bubbles)..shuffle(rng);
  var placed = 0;
  for (final b in shuffled) {
    if (placed >= spec.target) break;
    final nearFriend = bubbles.any((x) =>
        x.hasFriend && (x.row - b.row).abs() + (x.col - b.col).abs() <= 1);
    if (nearFriend) continue;
    b.friend = rng.nextInt(3);
    placed++;
  }
  // Fill any remainder without the spacing rule.
  for (final b in shuffled) {
    if (placed >= spec.target) break;
    if (!b.hasFriend) {
      b.friend = rng.nextInt(3);
      placed++;
    }
  }
  board.ensurePlayable();
  return board;
}
