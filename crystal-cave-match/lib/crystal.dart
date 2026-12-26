// Crystal Cave Match core logic (pure Dart, unit-tested).
//
// 8x8 swap match-3: guaranteed playable board with no initial
// matches, match detection (incl. match-4 / match-5 groups),
// line-blast + rainbow-bomb expansion, gravity/refill, dead-board
// reshuffle and unlimited-level scaling (colours 4 -> 7).
import 'dart:math';

const int kRows = 8;
const int kCols = 8;

/// Colour index of the rainbow bomb gem (matches everything).
const int kRainbow = -1;

enum Special { none, lineH, lineV, rainbow }

class Gem {
  Gem(this.id, this.color, [this.special = Special.none]);
  final int id;
  int color; // 0..6, or kRainbow
  Special special;
  bool get isRainbow => special == Special.rainbow || color == kRainbow;
  @override
  String toString() => 'Gem#$id c$color $special';
}

typedef Pos = (int, int); // (row, col)
typedef Grid = List<List<Gem?>>;

class LevelSpec {
  const LevelSpec(
      this.level, this.colors, this.target, this.moves, this.seconds);
  final int level;
  final int colors; // 4..7
  final int target; // score to reach
  final int moves;
  final int seconds;
}

/// Unlimited levels, gradually harder: a new crystal colour every
/// 6 levels (4 -> 7), target-per-move rises, moves/time tighten.
LevelSpec specForLevel(int level) {
  final lv = max(1, level);
  final colors = min(7, 4 + (lv - 1) ~/ 6);
  final moves = max(20, 27 - lv ~/ 8);
  final perMove = 110 + min(lv, 60) * 6;
  final target = (moves * perMove / 100).round() * 100;
  final seconds = max(120, 185 - lv);
  return LevelSpec(lv, colors, target, moves, seconds);
}

int _nextId = 1;
Gem newGem(int colors, Random rng) => Gem(_nextId++, rng.nextInt(colors));

/// Fresh board: no initial matches AND at least one possible move
/// (guaranteed playable). Regenerates until both hold.
Grid generateBoard(int colors, Random rng) {
  for (var attempt = 0; attempt < 200; attempt++) {
    final grid = List.generate(kRows, (_) => List<Gem?>.filled(kCols, null));
    for (var r = 0; r < kRows; r++) {
      for (var c = 0; c < kCols; c++) {
        var color = rng.nextInt(colors);
        // Avoid completing a run of 3 with the two left / two above.
        while ((c >= 2 &&
                grid[r][c - 1]!.color == color &&
                grid[r][c - 2]!.color == color) ||
            (r >= 2 &&
                grid[r - 1][c]!.color == color &&
                grid[r - 2][c]!.color == color)) {
          color = rng.nextInt(colors);
        }
        grid[r][c] = Gem(_nextId++, color);
      }
    }
    if (findMatches(grid).isEmpty && hasPossibleMove(grid)) return grid;
  }
  // Extremely unlikely fallback: caller still gets a full board.
  return generateBoard(colors, rng);
}

class MatchGroup {
  MatchGroup(this.cells, this.horizontal, this.color);
  final List<Pos> cells;
  final bool horizontal;
  final int color;
  int get length => cells.length;
}

/// All horizontal + vertical runs of 3+ same-colour gems.
/// Rainbow bombs never form a colour run.
List<MatchGroup> findMatches(Grid grid) {
  final groups = <MatchGroup>[];
  // Horizontal runs.
  for (var r = 0; r < kRows; r++) {
    var c = 0;
    while (c < kCols) {
      final gem = grid[r][c];
      if (gem == null || gem.isRainbow) {
        c++;
        continue;
      }
      var end = c;
      while (end + 1 < kCols &&
          grid[r][end + 1] != null &&
          !grid[r][end + 1]!.isRainbow &&
          grid[r][end + 1]!.color == gem.color) {
        end++;
      }
      if (end - c + 1 >= 3) {
        groups.add(MatchGroup(
            [for (var i = c; i <= end; i++) (r, i)], true, gem.color));
      }
      c = end + 1;
    }
  }
  // Vertical runs.
  for (var c = 0; c < kCols; c++) {
    var r = 0;
    while (r < kRows) {
      final gem = grid[r][c];
      if (gem == null || gem.isRainbow) {
        r++;
        continue;
      }
      var end = r;
      while (end + 1 < kRows &&
          grid[end + 1][c] != null &&
          !grid[end + 1][c]!.isRainbow &&
          grid[end + 1][c]!.color == gem.color) {
        end++;
      }
      if (end - r + 1 >= 3) {
        groups.add(MatchGroup(
            [for (var i = r; i <= end; i++) (i, c)], false, gem.color));
      }
      r = end + 1;
    }
  }
  return groups;
}

void swapCells(Grid grid, Pos a, Pos b) {
  final tmp = grid[a.$1][a.$2];
  grid[a.$1][a.$2] = grid[b.$1][b.$2];
  grid[b.$1][b.$2] = tmp;
}

/// One swap that would make a match (or use a rainbow), or null
/// when the board is dead.
(Pos, Pos)? findPossibleMove(Grid grid) {
  const dirs = [(0, 1), (1, 0)];
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      final gem = grid[r][c];
      if (gem == null) continue;
      for (final d in dirs) {
        final r2 = r + d.$1, c2 = c + d.$2;
        if (r2 >= kRows || c2 >= kCols) continue;
        final other = grid[r2][c2];
        if (other == null) continue;
        if (gem.isRainbow || other.isRainbow) return ((r, c), (r2, c2));
        swapCells(grid, (r, c), (r2, c2));
        final ok = findMatches(grid).isNotEmpty;
        swapCells(grid, (r, c), (r2, c2));
        if (ok) return ((r, c), (r2, c2));
      }
    }
  }
  return null;
}

bool hasPossibleMove(Grid grid) => findPossibleMove(grid) != null;

/// Most common colour on the board (rainbow bomb target).
int mostCommonColor(Grid grid) {
  final counts = <int, int>{};
  for (final row in grid) {
    for (final gem in row) {
      if (gem != null && !gem.isRainbow) {
        counts[gem.color] = (counts[gem.color] ?? 0) + 1;
      }
    }
  }
  var best = 0, bestCount = -1;
  counts.forEach((color, n) {
    if (n > bestCount) {
      best = color;
      bestCount = n;
    }
  });
  return best;
}

/// Expand a clear set through special gems: line gems blast their
/// whole row/column (chaining into other specials), a rainbow in
/// the set clears the most common colour.
Set<Pos> expandClears(Grid grid, Set<Pos> seed) {
  final clear = Set<Pos>.of(seed);
  final queue = List<Pos>.of(seed);
  while (queue.isNotEmpty) {
    final pos = queue.removeLast();
    final gem = grid[pos.$1][pos.$2];
    if (gem == null) continue;
    void add(Pos p) {
      if (grid[p.$1][p.$2] != null && clear.add(p)) queue.add(p);
    }

    switch (gem.special) {
      case Special.lineH:
        for (var c = 0; c < kCols; c++) {
          add((pos.$1, c));
        }
      case Special.lineV:
        for (var r = 0; r < kRows; r++) {
          add((r, pos.$2));
        }
      case Special.rainbow:
        final target = mostCommonColor(grid);
        for (var r = 0; r < kRows; r++) {
          for (var c = 0; c < kCols; c++) {
            if (grid[r][c]?.color == target) add((r, c));
          }
        }
      case Special.none:
        break;
    }
  }
  return clear;
}

/// Cells a rainbow bomb clears when swapped with [otherColor]
/// (or, swapped with another rainbow, the whole board).
Set<Pos> rainbowClears(Grid grid, Pos rainbowPos, int otherColor) {
  final clear = <Pos>{rainbowPos};
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      final gem = grid[r][c];
      if (gem == null) continue;
      if (otherColor == kRainbow || gem.color == otherColor) {
        clear.add((r, c));
      }
    }
  }
  return expandClears(grid, clear);
}

/// Where a match-4/5 special is born: the swapped cell if it is in
/// the group, else the group middle. Null for a plain match-3.
Pos? specialBirthCell(MatchGroup group, List<Pos> swapped) {
  if (group.length < 4) return null;
  for (final s in swapped) {
    if (group.cells.contains(s)) return s;
  }
  return group.cells[group.length ~/ 2];
}

/// Special kind for a group: match-4 -> line blast along the match
/// direction, match-5+ -> rainbow bomb.
Special specialForGroup(MatchGroup group) {
  if (group.length >= 5) return Special.rainbow;
  if (group.length == 4) {
    return group.horizontal ? Special.lineH : Special.lineV;
  }
  return Special.none;
}

/// Remove cleared cells, drop gems down, refill from the top with
/// fresh gems (new ids, so the UI animates them falling in).
void applyGravity(Grid grid, int colors, Random rng) {
  for (var c = 0; c < kCols; c++) {
    var write = kRows - 1;
    for (var r = kRows - 1; r >= 0; r--) {
      final gem = grid[r][c];
      if (gem != null) {
        grid[write][c] = gem;
        if (write != r) grid[r][c] = null;
        write--;
      }
    }
    for (var r = write; r >= 0; r--) {
      grid[r][c] = newGem(colors, rng);
    }
  }
}

/// Dead-board rescue: shuffle normal gem colours (specials stay)
/// until there is no instant match but a move exists. Falls back
/// to a fresh guaranteed board in place if shuffling keeps failing.
void reshuffle(Grid grid, int colors, Random rng) {
  final normal = <Gem>[];
  for (final row in grid) {
    for (final gem in row) {
      if (gem != null && gem.special == Special.none) normal.add(gem);
    }
  }
  final colorsList = [for (final g in normal) g.color];
  for (var attempt = 0; attempt < 300; attempt++) {
    colorsList.shuffle(rng);
    for (var i = 0; i < normal.length; i++) {
      normal[i].color = colorsList[i];
    }
    if (findMatches(grid).isEmpty && hasPossibleMove(grid)) return;
  }
  final fresh = generateBoard(colors, rng);
  for (var r = 0; r < kRows; r++) {
    for (var c = 0; c < kCols; c++) {
      grid[r][c] = fresh[r][c];
    }
  }
}

/// Score for one cascade step, applied after the clear animation:
/// 60 per gem, multiplied by the cascade combo (x1, x2, x3...),
/// plus a bonus for match-4 / match-5 groups.
int cascadeScore(int cleared, int cascade, List<MatchGroup> groups) {
  var bonus = 0;
  for (final g in groups) {
    if (g.length == 4) bonus += 200;
    if (g.length >= 5) bonus += 500;
  }
  return cleared * 60 * cascade + bonus * cascade;
}
