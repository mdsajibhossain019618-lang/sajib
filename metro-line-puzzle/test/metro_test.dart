import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:metro_line_puzzle/metro.dart';

void main() {
  test('levels 1-99 solvable by setting path rotations to 0, not pre-solved', () {
    for (var lv = 1; lv <= 99; lv++) {
      for (var seed = 0; seed < 5; seed++) {
        final b = generate(lv, Random(lv * 100 + seed));
        expect(b.solved, isFalse, reason: 'lv $lv pre-solved');
        for (final i in b.path) {
          b.tiles[i].rot = 0;
        }
        expect(b.solved, isTrue, reason: 'lv $lv seed $seed unsolvable');
        expect(b.trace().$1.length, greaterThanOrEqualTo(b.path.length));
      }
    }
  });
  test('scaling', () {
    expect(specFor(1).size, 4);
    expect(specFor(5).size, 5);
    expect(specFor(15).size, 6);
    expect(specFor(30).size, 7);
    expect(specFor(50).time, greaterThanOrEqualTo(45));
  });
  test('trace stops at broken tile', () {
    final b = generate(3, Random(1));
    for (final i in b.path) {
      b.tiles[i].rot = 0;
    }
    b.tiles[b.path.first].rot = 1;
    // straight/curve may still open west after rot for some masks; rotate until broken
    var guard = 0;
    while (b.tiles[b.path.first].opens(3) && guard++ < 4) {
      b.tiles[b.path.first].rot = (b.tiles[b.path.first].rot + 1) % 4;
    }
    expect(b.solved, isFalse);
  });
}
