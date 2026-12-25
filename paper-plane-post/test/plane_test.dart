import 'package:flutter_test/flutter_test.dart';
import 'package:paper_plane_post/plane.dart';

void main() {
  test('level scaling unlimited with caps', () {
    expect(specForLevel(1).rings, 8);
    expect(specForLevel(10).rings, 17);
    expect(specForLevel(999).rings, 30);
    expect(specForLevel(999).speed, 320);
    expect(specForLevel(999).ringRadius, 38);
    expect(specForLevel(1).seconds, greaterThan(specForLevel(1).rings * 4));
  });
  test('ring pass detection', () {
    expect(throughRing(200, 210, 58), isTrue);
    expect(throughRing(200, 280, 58), isFalse);
  });
  test('combo scoring caps x5 and resets', () {
    expect(ringScore(1), 100);
    expect(ringScore(9), 500);
    expect(nextCombo(5, true), 5);
    expect(nextCombo(4, false), 1);
    expect(letterScore(true), 150);
  });
}
