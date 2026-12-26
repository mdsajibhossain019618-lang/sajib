import 'package:flutter_test/flutter_test.dart';
import 'package:firefly_forest/firefly.dart';

void main() {
  test('level scaling capped, unlimited', () {
    expect(specForLevel(1).fireflies, 6);
    expect(specForLevel(1).sequence, 3);
    expect(specForLevel(100).fireflies, 9);
    expect(specForLevel(100).sequence, 14);
    expect(specForLevel(1000).stepMs, greaterThanOrEqualTo(360));
    expect(specForLevel(1000).seconds, greaterThanOrEqualTo(35));
  });
  test('sequence valid, no immediate repeat', () {
    for (var l = 1; l <= 60; l++) {
      final s = specForLevel(l);
      final seq = makeSequence(l, s.fireflies, s.sequence);
      expect(seq.length, s.sequence);
      for (var i = 0; i < seq.length; i++) {
        expect(seq[i], inInclusiveRange(0, s.fireflies - 1));
        if (i > 0) expect(seq[i] == seq[i - 1], isFalse);
      }
    }
  });
  test('combo caps at 5, resets on wrong', () {
    var c = 1;
    for (var i = 0; i < 10; i++) { c = nextCombo(c, true); }
    expect(c, 5);
    expect(nextCombo(c, false), 1);
    expect(tapScore(5), 200);
  });
}
