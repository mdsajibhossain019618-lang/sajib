import 'package:flutter_test/flutter_test.dart';
import 'package:safari_photo_snap/safari.dart';

void main() {
  test('levels 1-240: exact target counts, winnable film, grid size', () {
    for (var level = 1; level <= 240; level++) {
      final lvl = generateLevel(level);
      expect(lvl.tiles.length, lvl.cols * lvl.rows, reason: 'level $level');
      // Every promised target is really on the board, exactly.
      for (final e in lvl.targets.entries) {
        final count = lvl.tiles.where((t) => t == e.key).length;
        expect(count, e.value, reason: 'level $level animal ${e.key}');
      }
      // Film always covers all targets plus spare shots.
      expect(lvl.film, greaterThan(lvl.targetTotal), reason: 'level $level');
      // Decoys exist so the hunt is a hunt.
      expect(lvl.tiles.length, greaterThan(lvl.targetTotal));
    }
  });

  test('deterministic per level, different across levels', () {
    expect(generateLevel(7).tiles, generateLevel(7).tiles);
    expect(generateLevel(7).tiles, isNot(generateLevel(8).tiles));
  });

  test('difficulty grows: later grid bigger, more target kinds', () {
    final early = generateLevel(1);
    final late = generateLevel(50);
    expect(late.cols * late.rows, greaterThan(early.cols * early.rows));
    expect(late.targets.length, greaterThan(early.targets.length));
  });

  test('stars: no waste = 3, half spare = 2, else 1', () {
    expect(starsFor(filmLeft: 6, spare: 6), 3);
    expect(starsFor(filmLeft: 3, spare: 6), 2);
    expect(starsFor(filmLeft: 1, spare: 6), 1);
  });
}
