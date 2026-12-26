import 'package:chocolate_factory_sort/more_games.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundled catalogue is exactly 50 with Gem Garden Merge #5', () {
    expect(kMoreGames.length, 50);
    expect(kMoreGames[4].name, 'Gem Garden Merge');
    expect(kMoreGames[4].packageId, 'com.sajib.gem_garden_merge');
    expect(kMoreGames[4].storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.gem_garden_merge');
    final packages = kMoreGames.map((g) => g.packageId).toSet();
    expect(packages.length, 50);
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
        'name': 'Gem Garden Merge',
        'packageId': 'com.sajib.gem_garden_merge',
        'enabled': false,
      },
    ]);
    expect(merged.length, 50); // +1 new, -1 disabled
    expect(merged.last.name, 'Mango Match');
    expect(merged.any((g) => g.name == 'Gem Garden Merge'), isFalse);
  });
}
