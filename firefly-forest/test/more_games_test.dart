import 'package:flutter_test/flutter_test.dart';
import 'package:firefly_forest/more_games.dart';

void main() {
  test('bundled catalogue is exactly 50 with Firefly Forest #24', () {
    expect(kMoreGames.length, 50);
    expect(kMoreGames.first.name, 'Mahjong Bloom');
    expect(kMoreGames.last.name, 'Firework Finale');
    expect(kMoreGames[23].name, 'Firefly Forest');
    expect(kMoreGames[23].packageId, 'com.sajib.firefly_forest');
    expect(kMoreGames[23].storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.firefly_forest');
    expect(kMoreGames[23].logoAsset, 'assets/logos/firefly-forest.png');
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
