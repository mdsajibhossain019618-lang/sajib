import 'package:chocolate_factory_sort/chocolates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('level generation', () {
    test('levels 1..120: counts, mixing, not already won', () {
      for (var level = 1; level <= 120; level++) {
        final spec = specForLevel(level);
        final towers = generateLevel(level);
        expect(towers.length, spec.colours + 2, reason: 'level $level');
        final counts = <int, int>{};
        for (final t in towers) {
          expect(t.length, lessThanOrEqualTo(kCapacity));
          for (final c in t) {
            counts[c] = (counts[c] ?? 0) + 1;
          }
        }
        expect(counts.length, spec.colours, reason: 'level $level');
        for (var c = 0; c < spec.colours; c++) {
          expect(counts[c], kCapacity, reason: 'level $level colour $c');
        }
        expect(isWon(towers), isFalse, reason: 'level $level pre-won');
        expect(hasAnyMove(towers), isTrue, reason: 'level $level stuck');
        expect(spec.moveLimit, greaterThan(spec.scrambleMoves * 2));
      }
    });

    test('deterministic per level', () {
      expect(generateLevel(9).toString(), generateLevel(9).toString());
    });
  });

  group('moves', () {
    test('legal move carries top group onto matching tower', () {
      final towers = [
        [0, 1, 1],
        [2, 1],
        <int>[],
      ];
      expect(movableCount(towers, 0, 1), 2);
      expect(applyMove(towers, 0, 1), 2);
      expect(towers[0], [0]);
      expect(towers[1], [2, 1, 1, 1]);
    });

    test('illegal moves carry nothing and leave state untouched', () {
      final towers = [
        [0, 1],
        [2, 2],
        [1, 1, 1, 1],
      ];
      expect(movableCount(towers, 0, 1), 0); // different top colour
      expect(movableCount(towers, 2, 0), 0); // completed tower locked
      expect(movableCount(towers, 0, 2), 0); // full destination
      expect(applyMove(towers, 0, 1), 0);
      expect(towers[0], [0, 1]);
    });

    test('partial group moves only what fits', () {
      final towers = [
        [0, 1, 1, 1],
        [2, 2, 1],
      ];
      expect(movableCount(towers, 0, 1), 1);
    });

    test('win detection and hint', () {
      expect(
          isWon([
            [0, 0, 0, 0],
            <int>[],
            [1, 1, 1, 1],
          ]),
          isTrue);
      final towers = [
        [0, 0, 0],
        [1, 1, 1, 0],
        <int>[],
      ];
      final hint = findHint(towers);
      expect(hint, isNotNull);
      expect(movableCount(towers, hint!.$1, hint.$2), greaterThan(0));
    });
  });
}
