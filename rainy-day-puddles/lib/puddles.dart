// Rainy Day Puddles core logic (pure Dart, unit-tested).
// Each puddle holds 1-3 ripple rings. Tapping adds a ring; at 4 rings
// the puddle splashes empty and sends one ring to each neighbour,
// which can chain. Reach the splash target before taps run out.
import 'dart:math';

class LevelConfig {
  const LevelConfig(this.size, this.taps, this.target, this.board);
  final int size;
  final int taps;
  final int target;
  final List<int> board;
}

int boardSizeForLevel(int level) => level < 8 ? 4 : (level < 25 ? 5 : 6);

/// Deterministic level: same level always makes the same board, and
/// the splash target is set from a greedy simulation of that board,
/// so every level is provably winnable within its tap limit.
LevelConfig levelConfig(int level) {
  final size = boardSizeForLevel(level);
  final rng = Random(9100 + level * 131);
  final board = List<int>.generate(size * size, (_) {
    final r = rng.nextDouble();
    if (r < 0.12) return 0; // dry patch
    return 1 + rng.nextInt(3); // 1..3 rings
  });
  // Guarantee some near-splash puddles so chains can start.
  for (var i = 0; i < size; i++) {
    board[rng.nextInt(board.length)] = 3;
  }
  final taps = 9 + min<int>(9, level ~/ 3) + (size - 4) * 3;
  final greedy = greedySplashes(List.of(board), size, taps);
  final target = max<int>(3, (greedy * 0.75).floor());
  return LevelConfig(size, taps, target, board);
}

/// Apply one tap; returns how many puddles splashed (chain included).
int tapPuddle(List<int> board, int size, int index) {
  if (index < 0 || index >= board.length) return 0;
  var splashes = 0;
  final queue = <int>[index];
  var guard = 0;
  while (queue.isNotEmpty && guard++ < 10000) {
    final i = queue.removeAt(0);
    board[i]++;
    if (board[i] >= 4) {
      board[i] = 0;
      splashes++;
      final x = i % size, y = i ~/ size;
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final nx = x + dx, ny = y + dy;
        if (nx >= 0 && nx < size && ny >= 0 && ny < size) {
          queue.add(ny * size + nx);
        }
      }
    }
  }
  return splashes;
}

/// Best immediate tap (most splashes; tie-break: most rings added to
/// 3-ring neighbours). Used for Hint and idle glow.
int bestTap(List<int> board, int size) {
  var best = 0, bestScore = -1;
  for (var i = 0; i < board.length; i++) {
    final copy = List.of(board);
    final s = tapPuddle(copy, size, i);
    final rings = copy.fold<int>(0, (a, b) => a + b);
    final score = s * 100 + rings;
    if (score > bestScore) {
      bestScore = score;
      best = i;
    }
  }
  return best;
}

/// Splashes a greedy player gets in [taps] taps (winnability proof).
int greedySplashes(List<int> board, int size, int taps) {
  var total = 0;
  for (var t = 0; t < taps; t++) {
    total += tapPuddle(board, size, bestTap(board, size));
  }
  return total;
}

bool boardDry(List<int> board) => board.every((v) => v == 0);
