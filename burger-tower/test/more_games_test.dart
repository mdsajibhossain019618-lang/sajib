import 'package:flutter_test/flutter_test.dart';
import 'package:burger_tower/more_games.dart';

void main() {
  test('bundled catalogue is exactly 50 with Burger Tower #25', () {
    expect(kMoreGames.length, 50);
    expect(kMoreGames.first.name, 'Mahjong Bloom');
    expect(kMoreGames.last.name, 'Firework Finale');
    expect(kMoreGames[24].name, 'Burger Tower');
    expect(kMoreGames[11].name, 'Ice Cream Stack');
    expect(kMoreGames[24].packageId, 'com.sajib.burger_tower');
    expect(kMoreGames[24].storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.burger_tower');
    expect(kMoreGames[24].logoAsset, 'assets/logos/burger-tower.png');
    final packages = kMoreGames.map((g) => g.packageId).toSet();
    expect(packages.length, 50);
    // Every box has a bundled logo path derived from its slug.
    for (final game in kMoreGames) {
      expect(game.logoAsset, startsWith('assets/logos/'));
      expect(game.logoAsset, endsWith('.png'));
      expect(game.storeUrl, contains(game.packageId));
    }
  });

  test('remote merge adds new game, hides disabled, empty = bundled', () {
    expect(mergeMoreGames(kMoreGames, const []).length, 50);
    final merged = mergeMoreGames(kMoreGames, [
      {
        'name': 'Mango Match',
        'packageId': 'com.sajib.mango_match',
        'iconEmoji': '🥭',
        'color': '#FFAA28',
        'order': 51,
        'enabled': true,
      },
      {
        'name': 'Lantern River',
        'packageId': 'com.sajib.lantern_river',
        'enabled': false,
      },
    ]);
    expect(merged.length, 50); // +1 new, -1 disabled
    expect(merged.last.name, 'Mango Match');
    expect(merged.any((g) => g.name == 'Lantern River'), isFalse);
  });
}
