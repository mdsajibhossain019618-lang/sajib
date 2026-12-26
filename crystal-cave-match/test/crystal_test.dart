import 'dart:math';

import 'package:crystal_cave_match/crystal.dart';
import 'package:flutter_test/flutter_test.dart';

Grid boardFrom(List<String> rows) {
  var id = 100000;
  return [
    for (final row in rows)
      [
        for (final ch in row.split(''))
          Gem(id++, ch == 'R' ? kRainbow : int.parse(ch),
              ch == 'R' ? Special.rainbow : Special.none)
      ]
  ];
}

void main() {
  test('generated board: full 8x8, no initial matches, playable', () {
    for (final colors in [4, 5, 6, 7]) {
      for (var seed = 0; seed < 40; seed++) {
        final grid = generateBoard(colors, Random(seed * 7 + colors));
        expect(grid.length, kRows);
        for (final row in grid) {
          expect(row.length, kCols);
          for (final gem in row) {
            expect(gem, isNotNull);
            expect(gem!.color, inInclusiveRange(0, colors - 1));
          }
        }
        expect(findMatches(grid), isEmpty,
            reason: 'initial match at colors=$colors seed=$seed');
        expect(hasPossibleMove(grid), isTrue,
            reason: 'dead board at colors=$colors seed=$seed');
      }
    }
  });

  test('match detection: horizontal, vertical, match-4, match-5', () {
    final grid = boardFrom([
      '00012345',
      '12345123',
      '23451234',
      '11112345',
      '23451234',
      '34512345',
      '22222123',
      '34512345',
    ]);
    final groups = findMatches(grid);
    final lengths = groups.map((g) => g.length).toList()..sort();
    expect(lengths, containsAll([3, 4, 5]));
    final five = groups.firstWhere((g) => g.length == 5);
    expect(specialForGroup(five), Special.rainbow);
    final four = groups.firstWhere((g) => g.length == 4);
    expect(specialForGroup(four), Special.lineH);
    expect(specialBirthCell(four, [(3, 2)]), (3, 2));
    expect(
        specialBirthCell(groups.firstWhere((g) => g.length == 3), []), isNull);
  });

  test('vertical match-4 makes a vertical line blast', () {
    final grid = boardFrom([
      '01234501',
      '01234501',
      '01234501',
      '01234501',
      '12345012',
      '23450123',
      '34501234',
      '45012345',
    ]);
    final groups = findMatches(grid);
    expect(groups.any((g) => !g.horizontal && g.length == 4), isTrue);
    final v = groups.firstWhere((g) => !g.horizontal && g.length == 4);
    expect(specialForGroup(v), Special.lineV);
  });

  test('line blast expands to whole row and chains', () {
    final grid = generateBoard(4, Random(3));
    grid[2][3]!.special = Special.lineH;
    grid[2][6]!.special = Special.lineV;
    final clear = expandClears(grid, {(2, 3)});
    // Row 2 (8) + column 6 (7 more, corner already counted).
    expect(clear.length, 15);
    expect(clear.contains((7, 6)), isTrue);
  });

  test('rainbow clears every gem of the swapped colour', () {
    final grid = boardFrom([
      'R0123012',
      '12301230',
      '23012301',
      '30123012',
      '01230123',
      '12301230',
      '23012301',
      '30123012',
    ]);
    final clear = rainbowClears(grid, (0, 0), 0);
    var zeros = 0;
    for (final row in grid) {
      for (final gem in row) {
        if (gem!.color == 0) zeros++;
      }
    }
    expect(clear.length, zeros + 1); // + the rainbow itself
    expect(rainbowClears(grid, (0, 0), kRainbow).length, 64);
  });

  test('gravity refills a full board with no holes', () {
    final rng = Random(9);
    final grid = generateBoard(5, rng);
    for (var c = 0; c < kCols; c++) {
      grid[7][c] = null;
      grid[6][c] = null;
    }
    applyGravity(grid, 5, rng);
    for (final row in grid) {
      for (final gem in row) {
        expect(gem, isNotNull);
      }
    }
  });

  test('reshuffle leaves no instant match but a possible move', () {
    for (var seed = 0; seed < 25; seed++) {
      final rng = Random(seed);
      final grid = generateBoard(6, rng);
      reshuffle(grid, 6, rng);
      expect(findMatches(grid), isEmpty);
      expect(hasPossibleMove(grid), isTrue);
    }
  });

  test('level scaling: colours 4 -> 7, target up, moves/time tighten', () {
    expect(specForLevel(1).colors, 4);
    expect(specForLevel(7).colors, 5);
    expect(specForLevel(13).colors, 6);
    expect(specForLevel(19).colors, 7);
    expect(specForLevel(500).colors, 7);
    var lastTargetPerMove = 0.0;
    for (final lv in [1, 5, 10, 20, 40, 80, 200]) {
      final spec = specForLevel(lv);
      final perMove = spec.target / spec.moves;
      expect(perMove, greaterThanOrEqualTo(lastTargetPerMove));
      lastTargetPerMove = perMove;
      expect(spec.moves, greaterThanOrEqualTo(20));
      expect(spec.seconds, greaterThanOrEqualTo(120));
    }
    expect(specForLevel(1).target, lessThan(specForLevel(30).target));
  });

  test('cascade score multiplies with combo and match-4/5 bonus', () {
    expect(cascadeScore(3, 1, const []), 180);
    expect(cascadeScore(3, 2, const []), 360);
    final four = MatchGroup([(0, 0), (0, 1), (0, 2), (0, 3)], true, 0);
    expect(cascadeScore(3, 1, [four]), 180 + 200);
  });
}
