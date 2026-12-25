import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_stack/scoop.dart';

void main() {
  test('level scaling unlimited: flavours/orders/scoops/sway grow, caps hold',
      () {
    expect(specForLevel(1).flavours, 3);
    expect(specForLevel(1).orders, 3);
    expect(specForLevel(1).scoopsPerOrder, 3);
    expect(specForLevel(13).flavours, 7);
    expect(specForLevel(100).orders, 8);
    expect(specForLevel(100).scoopsPerOrder, 8);
    expect(specForLevel(1000).flavours, 7);
    expect(specForLevel(1000).seconds, greaterThan(60));
    expect(specForLevel(20).swaySpeed, greaterThan(specForLevel(1).swaySpeed));
    expect(
        specForLevel(20).cycleSeconds, lessThan(specForLevel(1).cycleSeconds));
  });

  test(
      'orders guaranteed completable: flavours in play, max 2 in a row, '
      'time budget above worst flavour-cycle wait', () {
    for (var level = 1; level <= 150; level++) {
      final spec = specForLevel(level);
      final orders = ordersForLevel(level, spec);
      expect(orders.length, spec.orders);
      for (final ticket in orders) {
        expect(ticket.length, spec.scoopsPerOrder);
        expect(ticket.every((f) => f >= 0 && f < spec.flavours), isTrue);
        for (var i = 2; i < ticket.length; i++) {
          expect(ticket[i] == ticket[i - 1] && ticket[i] == ticket[i - 2],
              isFalse);
        }
      }
      // Worst wait for the needed flavour to cycle round, per scoop.
      final worstWait = spec.flavours * spec.cycleSeconds;
      expect(spec.seconds / spec.totalScoops, greaterThan(worstWait * 0.9),
          reason: 'level $level time budget too tight');
    }
  });

  test('correct centred drop = perfect, score banks only after animation', () {
    final g = ScoopGame(1);
    expect(g.drop(g.needed, 0), DropResult.perfect);
    expect(g.score, 0); // not banked yet
    expect(g.pendingPoints, 30); // 30 x combo1
    expect(g.bank(), 30);
    expect(g.score, 30);
    expect(g.stacked.length, 1);
  });

  test('off-centre good, too far topples, wrong flavour loses heart', () {
    final g = ScoopGame(1);
    expect(g.drop(g.needed, 0.45), DropResult.good);
    g.bank();
    expect(g.hearts, 3);
    expect(g.drop(g.needed, 0.9), DropResult.topple);
    expect(g.hearts, 2);
    expect(g.combo, 0);
    final wrong = (g.needed + 1) % g.spec.flavours;
    expect(g.drop(wrong, 0), DropResult.wrongFlavour);
    expect(g.hearts, 1);
  });

  test('win by completing all orders, combo caps at x5, stars by hearts', () {
    final g = ScoopGame(1);
    var guard = 0;
    while (!g.won && guard++ < 100) {
      expect(g.drop(g.needed, 0), DropResult.perfect);
      g.bank();
    }
    expect(g.won, isTrue);
    expect(g.ordersDone, g.spec.orders);
    expect(g.placed, g.spec.totalScoops);
    expect(g.combo, 5);
    expect(g.score, greaterThan(0));
    expect(g.stars, 3);
    expect(g.drop(0, 0), DropResult.ignored);
  });

  test('lose at zero hearts; second chance restores 2 hearts', () {
    final g = ScoopGame(1);
    for (var i = 0; i < 3; i++) {
      final wrong = (g.needed + 1) % g.spec.flavours;
      g.drop(wrong, 0);
    }
    expect(g.lost, isTrue);
    expect(g.drop(g.needed, 0), DropResult.ignored);
    g.secondChance();
    expect(g.hearts, 2);
    expect(g.lost, isFalse);
  });

  test('power-ups: perfect scoop forces match+centre, remove skips ticket', () {
    final g = ScoopGame(1);
    g.perfectNext = 1;
    final wrong = (g.needed + 1) % g.spec.flavours;
    expect(g.drop(wrong, 0.95), DropResult.perfect);
    expect(g.perfectNext, 0);
    expect(g.hearts, 3);
    g.bank();
    final before = g.scoopIndex;
    expect(g.removeScoop(), isTrue);
    expect(g.scoopIndex, before + 1);
  });
}
