import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:rose_garden_pairs/rose.dart';

void main() {
  test('levels 1-240: board shape valid and winnable', () {
    for (var level = 1; level <= 240; level++) {
      final cfg = levelConfig(level);
      expect(cfg.cards % cfg.cols, 0, reason: 'level $level grid');
      expect(cfg.pairs, inInclusiveRange(4, 12));
      // Perfect memory needs only `pairs` attempts.
      expect(cfg.moves, greaterThan(cfg.pairs + 5));
      expect(cfg.previewMs, greaterThanOrEqualTo(900));
    }
  });

  test('deck has each rose exactly twice', () {
    final rng = Random(42);
    for (final pairs in [4, 6, 8, 10, 12]) {
      final cfg = levelConfig(1 + (pairs - 4) * 3);
      for (var i = 0; i < 50; i++) {
        final deck = generateDeck(pairs, cfg.cols, rng);
        expect(deck.length, pairs * 2);
        for (var id = 0; id < pairs; id++) {
          expect(deck.where((c) => c == id).length, 2);
        }
      }
    }
  });

  test('match, score, stars, hint', () {
    final deck = [0, 1, 0, 1];
    expect(isMatch(deck, 0, 2), isTrue);
    expect(isMatch(deck, 0, 1), isFalse);
    expect(isMatch(deck, 0, 0), isFalse);
    expect(pairScore(1), 100);
    expect(pairScore(3), 200);
    expect(starsFor(10, 20), 3);
    expect(starsFor(5, 20), 2);
    expect(starsFor(1, 20), 1);
    expect(hintPair(deck, {0, 2}), {1, 3});
    expect(hintPair(deck, {0, 1, 2, 3}), isEmpty);
  });
}
