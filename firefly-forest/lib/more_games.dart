// More Games catalogue: bundled fallback (the 50 research-list games) merged with the remote Firestore list.
//
// Remote-driven: on More Games page open the app fetches Firestore
// collection `more_games` (fields: name, packageId, iconEmoji,
// color, order, enabled). A game added there from the dashboard
// appears in the app with NO app update. The last fetched list is
// cached on the phone; offline / empty / denied reads fall back to
// the cache, then to the bundled 50.
import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart';

/// One glossy "More Games" app box. Tapping it opens that game's
/// Play Store listing.
class MoreGame {
  const MoreGame(this.name, this.packageId, this.kind, this.colors,
      {this.emoji = '🎮', this.order = 999});
  final String name;
  final String packageId;
  final String kind; // drawn-icon kind, or 'emoji'
  final List<Color> colors;
  final String emoji;
  final int order;
  String get storeUrl =>
      'https://play.google.com/store/apps/details?id=$packageId';

  /// Bundled professional logo for this game (assets/logos/<slug>.png,
  /// slug = package suffix with dashes). Remote-added games whose
  /// logo is not bundled fall back to the drawn symbol in the UI.
  String get logoAsset {
    final slug = packageId.replaceFirst('com.sajib.', '').replaceAll('_', '-');
    return 'assets/logos/$slug.png';
  }

  Map<String, Object?> toJson() => {
        'name': name,
        'packageId': packageId,
        'kind': kind,
        'emoji': emoji,
        'order': order,
        'colors': [for (final c in colors) c.value],
      };

  static MoreGame? fromJson(Map<String, dynamic> j) {
    final name = j['name'] as String?;
    final packageId = j['packageId'] as String?;
    if (name == null ||
        name.isEmpty ||
        packageId == null ||
        packageId.isEmpty) {
      return null;
    }
    final rawColors = (j['colors'] as List?)?.cast<num>() ?? const [];
    return MoreGame(
      name,
      packageId,
      j['kind'] as String? ?? 'emoji',
      rawColors.isEmpty
          ? const [Color(0xFF38C8FF), Color(0xFF1466D6)]
          : [for (final v in rawColors) Color(v.toInt())],
      emoji: j['emoji'] as String? ?? '🎮',
      order: (j['order'] as num?)?.toInt() ?? 999,
    );
  }
}

/// Parse one Firestore `more_games` document (dashboard fields:
/// name, packageId, iconEmoji, color, order, enabled). Returns null
/// for incomplete docs; disabled docs are handled by the merge.
MoreGame? moreGameFromRemote(Map<String, dynamic> doc) {
  final name = doc['name'] as String?;
  final packageId = doc['packageId'] as String?;
  if (name == null || name.isEmpty || packageId == null || packageId.isEmpty) {
    return null;
  }
  Color? color;
  final raw = doc['color'];
  if (raw is num) {
    color = Color(raw.toInt());
  } else if (raw is String) {
    final hex = raw.replaceAll('#', '').trim();
    final value = int.tryParse(hex, radix: 16);
    if (value != null) {
      color = Color(hex.length <= 6 ? 0xFF000000 | value : value);
    }
  }
  final base = color ?? const Color(0xFF1466D6);
  return MoreGame(
    name,
    packageId,
    'emoji',
    [Color.lerp(base, Colors.white, 0.35)!, base],
    emoji: doc['iconEmoji'] as String? ?? '🎮',
    order: (doc['order'] as num?)?.toInt() ?? 999,
  );
}

/// Merge remote docs over the bundled fallback: remote entries
/// replace the bundled box with the same packageId, new packages are
/// added, `enabled: false` hides a box. Empty remote = bundled list
/// unchanged (offline fallback). Result sorted by order, then name.
List<MoreGame> mergeMoreGames(
    List<MoreGame> bundled, List<Map<String, dynamic>> remoteDocs) {
  if (remoteDocs.isEmpty) return List.of(bundled);
  final byPackage = {for (final g in bundled) g.packageId: g};
  for (final doc in remoteDocs) {
    final packageId = doc['packageId'] as String?;
    if (packageId == null || packageId.isEmpty) continue;
    if (doc['enabled'] == false) {
      byPackage.remove(packageId);
      continue;
    }
    final game = moreGameFromRemote(doc);
    if (game != null) byPackage[packageId] = game;
  }
  final merged = byPackage.values.toList()
    ..sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
    });
  return merged;
}

/// Bundled fallback: exactly the 50 research-list games. Placeholder packages are
/// com.sajib.<slug_underscore> until each game is published; the
/// remote list can correct any of them without an app update.
const List<MoreGame> kMoreGames = [
  // The 50 research-list games (Mahjong Bloom .. Firework Finale).
  MoreGame('Mahjong Bloom', 'com.sajib.mahjong_bloom', 'mahjong',
      [Color(0xFFFFB3D9), Color(0xFFE7549B)],
      emoji: '🌸', order: 1),
  MoreGame('Pixel Reef', 'com.sajib.pixel_reef', 'reef',
      [Color(0xFF38C8FF), Color(0xFF1466D6)],
      emoji: '🐠', order: 2),
  MoreGame('Bubble Bakery', 'com.sajib.bubble_bakery', 'bakery',
      [Color(0xFFFFC94D), Color(0xFFFF7A59)],
      emoji: '🧁', order: 3),
  MoreGame('Neon Traffic Sort', 'com.sajib.neon_traffic_sort', 'emoji',
      [Color(0xFF7A5CFF), Color(0xFF241B57)],
      emoji: '🚗', order: 4),
  MoreGame('Gem Garden Merge', 'com.sajib.gem_garden_merge', 'emoji',
      [Color(0xFF5CE88A), Color(0xFF0E8C5F)],
      emoji: '💎', order: 5),
  MoreGame('Lantern River', 'com.sajib.lantern_river', 'emoji',
      [Color(0xFFFFAA28), Color(0xFFD64550)],
      emoji: '🏮', order: 6),
  MoreGame('Candy Conveyor', 'com.sajib.candy_conveyor', 'emoji',
      [Color(0xFFFF5CA8), Color(0xFFC2185B)],
      emoji: '🍬', order: 7),
  MoreGame('Pyramid Pairs', 'com.sajib.pyramid_pairs', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFFB5651D)],
      emoji: '🔺', order: 8),
  MoreGame('Bubble Reef Rescue', 'com.sajib.bubble_reef_rescue', 'emoji',
      [Color(0xFF3ED6C5), Color(0xFF1466D6)],
      emoji: '🫧', order: 9),
  MoreGame('Clockwork Keys', 'com.sajib.clockwork_keys', 'emoji',
      [Color(0xFFFFC94D), Color(0xFF8A4FFF)],
      emoji: '🗝️', order: 10),
  MoreGame('Fruit Slice Stand', 'com.sajib.fruit_slice_stand', 'emoji',
      [Color(0xFF7DE85C), Color(0xFFE7549B)],
      emoji: '🍉', order: 11),
  MoreGame('Ice Cream Stack', 'com.sajib.ice_cream_stack', 'emoji',
      [Color(0xFFFFB3D9), Color(0xFF8A4FFF)],
      emoji: '🍦', order: 12),
  MoreGame('Starlight Sudoku', 'com.sajib.starlight_sudoku', 'sudoku',
      [Color(0xFF4A5FD9), Color(0xFF1B2566)],
      emoji: '⭐', order: 13),
  MoreGame('Garden Hose Puzzle', 'com.sajib.garden_hose_puzzle', 'emoji',
      [Color(0xFF46D26E), Color(0xFF0E8C7F)],
      emoji: '🌻', order: 14),
  MoreGame('Robot Repair Sort', 'com.sajib.robot_repair_sort', 'emoji',
      [Color(0xFF3ED6C5), Color(0xFF334155)],
      emoji: '🤖', order: 15),
  MoreGame('Pearl Dive', 'com.sajib.pearl_dive', 'emoji',
      [Color(0xFFBFE9FF), Color(0xFF5B7CFF)],
      emoji: '🦪', order: 16),
  MoreGame('Pizza Topping Rush', 'com.sajib.pizza_topping_rush', 'emoji',
      [Color(0xFFFFAA28), Color(0xFFD64550)],
      emoji: '🍕', order: 17),
  MoreGame('Crystal Cave Match', 'com.sajib.crystal_cave_match', 'emoji',
      [Color(0xFFAA64FF), Color(0xFF241B57)],
      emoji: '🔮', order: 18),
  MoreGame('Paper Plane Post', 'com.sajib.paper_plane_post', 'emoji',
      [Color(0xFF38C8FF), Color(0xFF5B7CFF)],
      emoji: '✈️', order: 19),
  MoreGame('Bamboo Panda Merge', 'com.sajib.bamboo_panda_merge', 'emoji',
      [Color(0xFF7DE85C), Color(0xFF14532D)],
      emoji: '🐼', order: 20),
  MoreGame('Treasure Map Tiles', 'com.sajib.treasure_map_tiles', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFFB5651D)],
      emoji: '🗺️', order: 21),
  MoreGame('Neon Brick Breaker', 'com.sajib.neon_brick_breaker', 'emoji',
      [Color(0xFFFF5CA8), Color(0xFF120B33)],
      emoji: '🧱', order: 22),
  MoreGame('Tea House Sort', 'com.sajib.tea_house_sort', 'emoji',
      [Color(0xFF7FB069), Color(0xFF2D4A2B)],
      emoji: '🍵', order: 23),
  MoreGame('Firefly Forest', 'com.sajib.firefly_forest', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFF14532D)],
      emoji: '✨', order: 24),
  MoreGame('Burger Tower', 'com.sajib.burger_tower', 'emoji',
      [Color(0xFFFFAA28), Color(0xFFD64550)],
      emoji: '🍔', order: 25),
  MoreGame('Snow Globe Shake', 'com.sajib.snow_globe_shake', 'emoji',
      [Color(0xFFBFE9FF), Color(0xFF5B7CFF)],
      emoji: '❄️', order: 26),
  MoreGame('Kite Festival', 'com.sajib.kite_festival', 'emoji',
      [Color(0xFFFFAA28), Color(0xFFE7549B)],
      emoji: '🪁', order: 27),
  MoreGame('Aquarium Builder', 'com.sajib.aquarium_builder', 'emoji',
      [Color(0xFF38C8FF), Color(0xFF0B3D91)],
      emoji: '🐟', order: 28),
  MoreGame('Honeycomb Harvest', 'com.sajib.honeycomb_harvest', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFFF59A00)],
      emoji: '🍯', order: 29),
  MoreGame('Metro Line Puzzle', 'com.sajib.metro_line_puzzle', 'emoji',
      [Color(0xFFFF5C5C), Color(0xFF1466D6)],
      emoji: '🚇', order: 30),
  MoreGame('Cupcake Match', 'com.sajib.cupcake_match', 'emoji',
      [Color(0xFFFFB3D9), Color(0xFFAA64FF)],
      emoji: '🧁', order: 31),
  MoreGame('Volcano Gem Drop', 'com.sajib.volcano_gem_drop', 'emoji',
      [Color(0xFFFF7A59), Color(0xFF334155)],
      emoji: '🌋', order: 32),
  MoreGame('Origami Birds', 'com.sajib.origami_birds', 'emoji',
      [Color(0xFFFFFFFF), Color(0xFF5B7CFF)],
      emoji: '🦢', order: 33),
  MoreGame('Farm Harvest Sort', 'com.sajib.farm_harvest_sort', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFF46D26E)],
      emoji: '🌾', order: 34),
  MoreGame('Moon Bakery Merge', 'com.sajib.moon_bakery_merge', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFF241B57)],
      emoji: '🌙', order: 35),
  MoreGame('Bubble Tea Sort', 'com.sajib.bubble_tea_sort', 'emoji',
      [Color(0xFFC4A6FF), Color(0xFF0E8C7F)],
      emoji: '🧋', order: 36),
  MoreGame('Castle Brick Sort', 'com.sajib.castle_brick_sort', 'emoji',
      [Color(0xFFAA64FF), Color(0xFFF59A00)],
      emoji: '🏰', order: 37),
  MoreGame('Rainy Day Puddles', 'com.sajib.rainy_day_puddles', 'emoji',
      [Color(0xFF5B7CFF), Color(0xFFFF5C5C)],
      emoji: '☔', order: 38),
  MoreGame('Safari Photo Snap', 'com.sajib.safari_photo_snap', 'emoji',
      [Color(0xFFFFAA28), Color(0xFF8A6D3B)],
      emoji: '🦁', order: 39),
  MoreGame('Sushi Train', 'com.sajib.sushi_train', 'emoji',
      [Color(0xFFFF8FA3), Color(0xFF14532D)],
      emoji: '🍣', order: 40),
  MoreGame('Aurora Tiles', 'com.sajib.aurora_tiles', 'emoji',
      [Color(0xFF46D26E), Color(0xFF241B57)],
      emoji: '🌌', order: 41),
  MoreGame('Toy Train Sort', 'com.sajib.toy_train_sort', 'emoji',
      [Color(0xFFFF5C5C), Color(0xFF1466D6)],
      emoji: '🚂', order: 42),
  MoreGame('Rose Garden Pairs', 'com.sajib.rose_garden_pairs', 'emoji',
      [Color(0xFFFF8FC2), Color(0xFFC2185B)],
      emoji: '🌹', order: 43),
  MoreGame('Space Cargo Sort', 'com.sajib.space_cargo_sort', 'emoji',
      [Color(0xFF38C8FF), Color(0xFF241B57)],
      emoji: '🚀', order: 44),
  MoreGame('Lemonade Stand Merge', 'com.sajib.lemonade_stand_merge', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFF46D26E)],
      emoji: '🍋', order: 45),
  MoreGame('Ink Brush Stroke', 'com.sajib.ink_brush_stroke', 'emoji',
      [Color(0xFFF5F0E6), Color(0xFF334155)],
      emoji: '🖌️', order: 46),
  MoreGame('Coral Castle Match', 'com.sajib.coral_castle_match', 'emoji',
      [Color(0xFFFF8FA3), Color(0xFF0E8C7F)],
      emoji: '🐚', order: 47),
  MoreGame('Hot Air Balloon Pop', 'com.sajib.hot_air_balloon_pop', 'emoji',
      [Color(0xFFFF5CA8), Color(0xFF38C8FF)],
      emoji: '🎈', order: 48),
  MoreGame('Chocolate Factory Sort', 'com.sajib.chocolate_factory_sort',
      'emoji', [Color(0xFFB5651D), Color(0xFFE7549B)],
      emoji: '🍫', order: 49),
  MoreGame('Firework Finale', 'com.sajib.firework_finale', 'emoji',
      [Color(0xFFFFDC3C), Color(0xFFAA64FF)],
      emoji: '🎆', order: 50),
];

class MoreGamesService {
  MoreGamesService._();
  static final MoreGamesService instance = MoreGamesService._();

  static const _cacheKey = 'more_games_cache_v1';

  /// Last cached merged list, or the bundled fallback.
  Future<List<MoreGame>> cached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return kMoreGames;
      final decoded = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      final games = [
        for (final j in decoded)
          if (MoreGame.fromJson(j) != null) MoreGame.fromJson(j)!,
      ];
      return games.isEmpty ? kMoreGames : games;
    } catch (_) {
      return kMoreGames;
    }
  }

  /// Fetch Firestore `more_games`, merge over the bundled list and
  /// cache the result. Any failure (offline, rules, empty) returns
  /// the cached/bundled list unchanged.
  Future<List<MoreGame>> refresh() async {
    try {
      // Page opens after splash, so Firebase is normally ready; if
      // not, keep the cached/bundled list and retry on next open.
      if (!Backend.instance.ready || Firebase.apps.isEmpty) {
        return cached();
      }
      final snapshot = await FirebaseFirestore.instance
          .collection('more_games')
          .get()
          .timeout(const Duration(seconds: 6));
      final docs = [for (final d in snapshot.docs) d.data()];
      if (docs.isEmpty) return cached();
      final merged = mergeMoreGames(kMoreGames, docs);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _cacheKey, jsonEncode([for (final g in merged) g.toJson()]));
      return merged;
    } catch (_) {
      return cached();
    }
  }
}

/// Bold drawn symbol per game for the glossy app-icon boxes (no
/// flat emoji-only look). Remote-added games fall back to a
/// gamepad symbol, or their dashboard emoji when provided.
const Map<String, IconData> kMoreGameSymbols = {
  'Snake Escape': Icons.pets,
  'Mahjong Bloom': Icons.local_florist,
  'Pixel Reef': Icons.set_meal,
  'Bubble Bakery': Icons.bakery_dining,
  'Neon Traffic Sort': Icons.directions_car,
  'Gem Garden Merge': Icons.diamond,
  'Lantern River': Icons.lightbulb,
  'Candy Conveyor': Icons.cookie,
  'Pyramid Pairs': Icons.change_history,
  'Bubble Reef Rescue': Icons.bubble_chart,
  'Clockwork Keys': Icons.vpn_key,
  'Fruit Slice Stand': Icons.content_cut,
  'Ice Cream Stack': Icons.icecream,
  'Starlight Sudoku': Icons.star,
  'Garden Hose Puzzle': Icons.water_drop,
  'Robot Repair Sort': Icons.smart_toy,
  'Pearl Dive': Icons.circle,
  'Pizza Topping Rush': Icons.local_pizza,
  'Crystal Cave Match': Icons.terrain,
  'Paper Plane Post': Icons.send,
  'Bamboo Panda Merge': Icons.eco,
  'Treasure Map Tiles': Icons.map,
  'Neon Brick Breaker': Icons.grid_view,
  'Tea House Sort': Icons.coffee,
  'Firefly Forest': Icons.flutter_dash,
  'Burger Tower': Icons.lunch_dining,
  'Snow Globe Shake': Icons.ac_unit,
  'Kite Festival': Icons.air,
  'Aquarium Builder': Icons.phishing,
  'Honeycomb Harvest': Icons.hexagon,
  'Metro Line Puzzle': Icons.train,
  'Cupcake Match': Icons.cake,
  'Volcano Gem Drop': Icons.volcano,
  'Origami Birds': Icons.flight,
  'Farm Harvest Sort': Icons.agriculture,
  'Moon Bakery Merge': Icons.nightlight_round,
  'Bubble Tea Sort': Icons.local_drink,
  'Castle Brick Sort': Icons.castle,
  'Rainy Day Puddles': Icons.umbrella,
  'Safari Photo Snap': Icons.photo_camera,
  'Sushi Train': Icons.restaurant,
  'Aurora Tiles': Icons.nights_stay,
  'Toy Train Sort': Icons.toys,
  'Rose Garden Pairs': Icons.favorite,
  'Space Cargo Sort': Icons.rocket_launch,
  'Lemonade Stand Merge': Icons.emoji_food_beverage,
  'Ink Brush Stroke': Icons.brush,
  'Coral Castle Match': Icons.waves,
  'Hot Air Balloon Pop': Icons.celebration,
  'Chocolate Factory Sort': Icons.factory,
  'Firework Finale': Icons.flare,
};

IconData moreGameSymbol(MoreGame game) =>
    kMoreGameSymbols[game.name] ?? Icons.sports_esports;
