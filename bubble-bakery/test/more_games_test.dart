import 'package:bubble_bakery/more_games.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundled catalogue is exactly 50 with Bubble Bakery #3', () {
    expect(kMoreGames.length, 50);
    expect(kMoreGames[2].name, 'Bubble Bakery');
    expect(kMoreGames[2].packageId, 'com.sajib.bubble_bakery');
    expect(kMoreGames[2].storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.bubble_bakery');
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
        'name': 'Bubble Bakery',
        'packageId': 'com.sajib.bubble_bakery',
        'enabled': false,
      },
    ]);
    expect(merged.length, 50); // +1 new, -1 disabled
    expect(merged.last.name, 'Mango Match');
    expect(merged.any((g) => g.name == 'Bubble Bakery'), isFalse);
  });
}
