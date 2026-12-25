// More Games: bundled Snake Escape + all 50 research-list games,
// Play Store placeholder packages, remote Firestore merge, and the
// Adventure target growth.
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/game.dart';
import 'package:prism_pop/more_games.dart';

void main() {
  test('bundled list is Snake Escape + 50 research games', () {
    expect(kMoreGames.length, 51);
    expect(kMoreGames.first.name, 'Snake Escape');
    expect(kMoreGames[1].name, 'Mahjong Bloom');
    expect(kMoreGames.last.name, 'Firework Finale');
    // All 50 present, unique names and packages.
    expect(kMoreGames.map((g) => g.name).toSet().length, 51);
    expect(kMoreGames.map((g) => g.packageId).toSet().length, 51);
    for (final name in [
      'Neon Traffic Sort',
      'Starlight Sudoku',
      'Tea House Sort',
      'Bubble Tea Sort',
      'Chocolate Factory Sort',
    ]) {
      expect(kMoreGames.any((g) => g.name == name), isTrue, reason: name);
    }
  });

  test('more games store urls use com.sajib.<slug_underscore>', () {
    final byName = {for (final g in kMoreGames) g.name: g};
    expect(byName['Snake Escape']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.snake_escape');
    expect(byName['Mahjong Bloom']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.mahjong_bloom');
    expect(byName['Starlight Sudoku']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.starlight_sudoku');
    expect(byName['Tea House Sort']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.tea_house_sort');
    expect(byName['Pixel Reef']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.pixel_reef');
    expect(byName['Bubble Bakery']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.bubble_bakery');
    expect(byName['Firework Finale']!.storeUrl,
        'https://play.google.com/store/apps/details?id=com.sajib.firework_finale');
    for (final g in kMoreGames) {
      expect(g.packageId, startsWith('com.sajib.'));
      expect(g.emoji, isNotEmpty);
    }
  });

  test('remote merge: add, replace, disable, empty fallback', () {
    // Empty remote (offline) keeps the bundled list.
    expect(mergeMoreGames(kMoreGames, const []).length, 51);
    final merged = mergeMoreGames(kMoreGames, [
      {
        'name': 'New Published Game',
        'packageId': 'com.sajib.new_published_game',
        'iconEmoji': '🚀',
        'color': '#FFAA28',
        'order': 60,
        'enabled': true,
      },
      {
        'name': 'Snake Escape Deluxe',
        'packageId': 'com.sajib.snake_escape',
        'iconEmoji': '🐍',
        'color': '#46D26E',
        'order': 0,
        'enabled': true,
      },
      {
        'name': 'Pixel Reef',
        'packageId': 'com.sajib.pixel_reef',
        'enabled': false,
      },
    ]);
    expect(merged.length, 51); // +1 new, -1 disabled
    expect(merged.any((g) => g.name == 'New Published Game'), isTrue);
    expect(merged.first.name, 'Snake Escape Deluxe'); // replaced, order 0
    expect(merged.any((g) => g.packageId == 'com.sajib.pixel_reef'), isFalse);
  });

  test('adventure target lines grow and cap', () {
    expect(adventureTargetLines(1), 3);
    expect(adventureTargetLines(3), 4);
    expect(adventureTargetLines(15), 10);
    expect(adventureTargetLines(100), 10);
  });
}
