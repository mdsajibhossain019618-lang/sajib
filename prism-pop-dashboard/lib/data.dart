// Multi-app owner dashboard data layer: ONE dashboard controls every
// app (Prism Pop, Snake Escape, future apps). All apps write events to
// the shared Firestore collection, tagged with an `app` field; older
// Prism Pop events without the field count as prism_pop.
//
// Scale design (Play Store = thousands of users): the dashboard never
// downloads the whole collection. It asks Firestore for only the
// newest [kEventLimit] events (structured query, ordered by
// clientTime desc), aggregates them on-device, and pages/searches/
// filters the player and event lists locally. Older history stays in
// Firebase; the UI says clearly when the limit is reached.
//
// Clean data: only devices that actually installed the game count,
// and only events at/after that device's install moment. Test/pseudo
// events (no install) never appear.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

const int kEventLimit = 5000;

const Map<String, String> kAppLabels = {}; // catalog below is source

String appLabelOf(String app) =>
    appInfoOf(app)?.name ??
    app.split('_').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

class GameEvent {
  GameEvent(this.fields);
  final Map<String, Object?> fields;

  String get type => fields['type'] as String? ?? 'unknown';
  String get app => fields['app'] as String? ?? 'prism_pop';
  String get appLabel => appLabelOf(app);
  String get deviceId => fields['deviceId'] as String? ?? 'unknown';
  String get shortId =>
      deviceId.length > 8 ? deviceId.substring(0, 8) : deviceId;
  String get appVersion => fields['appVersion'] as String? ?? '-';
  String get osVersion => fields['osVersion'] as String? ?? '-';
  int? get score => (fields['score'] as num?)?.toInt();
  int? get level => (fields['level'] as num?)?.toInt();
  int? get seconds => (fields['seconds'] as num?)?.toInt();

  DateTime? get time {
    final raw = fields['serverTime'] ?? fields['clientTime'];
    if (raw is String) return DateTime.tryParse(raw)?.toLocal();
    return null;
  }
}

Object? firestoreValue(Object? raw) {
  if (raw is! Map) return raw;
  if (raw.containsKey('stringValue')) return raw['stringValue'];
  if (raw.containsKey('integerValue')) {
    return int.tryParse('${raw['integerValue']}');
  }
  if (raw.containsKey('doubleValue')) return raw['doubleValue'];
  if (raw.containsKey('booleanValue')) return raw['booleanValue'];
  if (raw.containsKey('timestampValue')) return raw['timestampValue'];
  if (raw.containsKey('nullValue')) return null;
  return null;
}

GameEvent _eventFromDoc(Map doc) {
  final fields = (doc['fields'] as Map?) ?? const {};
  return GameEvent({
    for (final e in fields.entries) '${e.key}': firestoreValue(e.value),
  });
}

/// Parse a Firestore REST list-documents response, newest first.
List<GameEvent> parseFirestoreEvents(Map<String, dynamic> json) {
  final docs = (json['documents'] as List?) ?? const [];
  final events = [
    for (final doc in docs)
      if (doc is Map) _eventFromDoc(doc),
  ];
  events.sort(_newestFirst);
  return events;
}

/// Parse a Firestore REST runQuery response, newest first.
List<GameEvent> parseRunQueryEvents(List<dynamic> rows) {
  final events = <GameEvent>[];
  for (final row in rows) {
    if (row is Map && row['document'] is Map) {
      events.add(_eventFromDoc(row['document'] as Map));
    }
  }
  events.sort(_newestFirst);
  return events;
}

int _newestFirst(GameEvent a, GameEvent b) {
  final ta = a.time, tb = b.time;
  if (ta == null || tb == null) return 0;
  return tb.compareTo(ta);
}

/// Clean data only: keep devices with a real install event, and only
/// their events from the install moment onward.
List<GameEvent> cleanEvents(List<GameEvent> events) {
  final installAt = <String, DateTime>{};
  for (final e in events) {
    if (e.type != 'install') continue;
    final t = e.time;
    if (t == null) continue;
    final key = '${e.app}|${e.deviceId}';
    final prev = installAt[key];
    if (prev == null || t.isBefore(prev)) installAt[key] = t;
  }
  return events.where((e) {
    final installed = installAt['${e.app}|${e.deviceId}'];
    if (installed == null) return false;
    final t = e.time;
    return t == null || !t.isBefore(installed);
  }).toList();
}

class PlayerRow {
  PlayerRow({
    required this.app,
    required this.deviceId,
    required this.appVersion,
    required this.osVersion,
    required this.sessions,
    required this.adViews,
    required this.bestScore,
    required this.bestLevel,
    required this.playSeconds,
    required this.firstSeen,
    required this.lastSeen,
    required this.events,
  });

  final String app;
  final String deviceId;
  final String appVersion;
  final String osVersion;
  final int sessions;
  final int adViews;
  final int bestScore;
  final int bestLevel;
  final int playSeconds;
  final DateTime? firstSeen; // install time
  final DateTime? lastSeen;
  final List<GameEvent> events; // newest first

  String get shortId =>
      deviceId.length > 8 ? deviceId.substring(0, 8) : deviceId;
  String get appLabel => appLabelOf(app);

  bool activeWithin(Duration d, DateTime now) =>
      lastSeen != null && now.difference(lastSeen!).abs() <= d;
}

enum PlayerSort { recent, bestScore, sessions, adViews, newestInstall }

/// Search + filter + sort players. Pure and testable; the UI pages
/// the result (20 at a time) so thousands of players stay smooth.
List<PlayerRow> filterPlayers(
  List<PlayerRow> players, {
  String query = '',
  String? app,
  String? appVersion,
  int? activeDays, // seen within last N days (null = all)
  PlayerSort sort = PlayerSort.recent,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final q = query.trim().toLowerCase();
  final out = players.where((p) {
    if (q.isNotEmpty &&
        !p.deviceId.toLowerCase().contains(q) &&
        !p.osVersion.toLowerCase().contains(q) &&
        !p.appVersion.toLowerCase().contains(q) &&
        !p.appLabel.toLowerCase().contains(q)) {
      return false;
    }
    if (app != null && p.app != app) return false;
    if (appVersion != null && p.appVersion != appVersion) return false;
    if (activeDays != null &&
        !p.activeWithin(Duration(days: activeDays), at)) {
      return false;
    }
    return true;
  }).toList();
  int byTime(DateTime? a, DateTime? b) {
    if (a == null || b == null) return 0;
    return b.compareTo(a);
  }

  out.sort((a, b) => switch (sort) {
        PlayerSort.recent => byTime(a.lastSeen, b.lastSeen),
        PlayerSort.newestInstall => byTime(a.firstSeen, b.firstSeen),
        PlayerSort.bestScore => b.bestScore.compareTo(a.bestScore),
        PlayerSort.sessions => b.sessions.compareTo(a.sessions),
        PlayerSort.adViews => b.adViews.compareTo(a.adViews),
      });
  return out;
}

class DashboardStats {
  DashboardStats(List<GameEvent> rawEvents, {DateTime? now, this.appFilter})
      : now = now ?? DateTime.now(),
        allEvents = cleanEvents(rawEvents),
        events = cleanEvents(rawEvents)
            .where((e) => appFilter == null || e.app == appFilter)
            .toList();

  final List<GameEvent> allEvents; // every app, clean, newest first
  final List<GameEvent> events; // selected app (or all), clean
  final String? appFilter; // null = all apps together
  final DateTime now;

  /// Every app seen in the data (future apps appear automatically).
  List<String> get apps {
    final seen = allEvents.map((e) => e.app).toSet();
    return [
      for (final a in kAppCatalog) a.tag,
      ...seen.where((t) => appInfoOf(t) == null),
    ];
  }
  int playersOf(String app) => allEvents
      .where((e) => e.app == app).map((e) => e.deviceId).toSet().length;

  /// Per-app headline numbers for the overview panel.
  Map<String, ({int players, int sessions, int adViews, int bestScore})>
      get perApp {
    final out =
        <String, ({int players, int sessions, int adViews, int bestScore})>{};
    for (final app in apps) {
      final ev = allEvents.where((e) => e.app == app).toList();
      out[app] = (
        players: ev.map((e) => e.deviceId).toSet().length,
        sessions: ev.where((e) => e.type == 'game_start').length,
        adViews: ev.where((e) => e.type.startsWith('ad_')).length,
        bestScore: ev.map((e) => e.score ?? 0).fold(0, max),
      );
    }
    return out;
  }

  bool _isToday(DateTime? t) =>
      t != null && t.year == now.year && t.month == now.month && t.day == now.day;

  Set<String> get devices =>
      events.map((e) => '${e.app}|${e.deviceId}').toSet();
  int get totalPlayers => devices.length;
  int get playersToday => events
      .where((e) => _isToday(e.time))
      .map((e) => '${e.app}|${e.deviceId}')
      .toSet()
      .length;
  int get newPlayersToday => events
      .where((e) => e.type == 'install' && _isToday(e.time))
      .map((e) => '${e.app}|${e.deviceId}')
      .toSet()
      .length;
  int get activeNow => events
      .where((e) =>
          e.time != null && now.difference(e.time!).inMinutes.abs() <= 5)
      .map((e) => '${e.app}|${e.deviceId}')
      .toSet()
      .length;
  int get installs => totalPlayers; // clean data: every player installed
  int get sessions => events.where((e) => e.type == 'game_start').length;
  int get sessionsToday => events
      .where((e) => e.type == 'game_start' && _isToday(e.time))
      .length;
  int adViews(String type) => events.where((e) => e.type == type).length;
  int get totalAdViews =>
      adViews('ad_banner') + adViews('ad_interstitial') + adViews('ad_rewarded');
  int get bestScore => events.map((e) => e.score ?? 0).fold(0, max);
  int get bestLevel => events.map((e) => e.level ?? 0).fold(0, max);
  int get totalPlaySeconds => events
      .where((e) => e.type == 'game_end')
      .map((e) => e.seconds ?? 0)
      .fold(0, (a, b) => a + b);
  int get gamesFinished => events.where((e) => e.type == 'game_end').length;
  double get avgGameSeconds =>
      gamesFinished == 0 ? 0 : totalPlaySeconds / gamesFinished;
  double get adsPerPlayer =>
      totalPlayers == 0 ? 0 : totalAdViews / totalPlayers;

  List<String> get appVersions {
    final versions = events.map((e) => e.appVersion).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    return versions;
  }

  /// Players per app version (latest version seen per player).
  Map<String, int> get playersByVersion {
    final out = <String, int>{};
    for (final p in players) {
      out[p.appVersion] = (out[p.appVersion] ?? 0) + 1;
    }
    return out;
  }

  List<({DateTime day, int sessions, int players})> get last14Days {
    return List.generate(14, (i) {
      final day = DateTime(now.year, now.month, now.day - (13 - i));
      bool sameDay(DateTime? t) =>
          t != null && t.year == day.year && t.month == day.month && t.day == day.day;
      return (
        day: day,
        sessions: events
            .where((e) => e.type == 'game_start' && sameDay(e.time))
            .length,
        players: events
            .where((e) => sameDay(e.time))
            .map((e) => '${e.app}|${e.deviceId}')
            .toSet()
            .length,
      );
    });
  }

  List<PlayerRow> get players {
    final byDevice = <String, List<GameEvent>>{};
    for (final e in events) {
      byDevice.putIfAbsent('${e.app}|${e.deviceId}', () => []).add(e);
    }
    final rows = byDevice.entries.map((entry) {
      final list = entry.value; // newest first
      final install = list.lastWhere((e) => e.type == 'install',
          orElse: () => list.last);
      return PlayerRow(
        app: list.first.app,
        deviceId: list.first.deviceId,
        appVersion: list.first.appVersion,
        osVersion: list.first.osVersion,
        sessions: list.where((e) => e.type == 'game_start').length,
        adViews: list.where((e) => e.type.startsWith('ad_')).length,
        bestScore: list.map((e) => e.score ?? 0).fold(0, max),
        bestLevel: list.map((e) => e.level ?? 0).fold(0, max),
        playSeconds: list
            .where((e) => e.type == 'game_end')
            .map((e) => e.seconds ?? 0)
            .fold(0, (a, b) => a + b),
        firstSeen: install.time,
        lastSeen: list.first.time,
        events: list,
      );
    }).toList();
    rows.sort((a, b) {
      final ta = a.lastSeen, tb = b.lastSeen;
      if (ta == null || tb == null) return 0;
      return tb.compareTo(ta);
    });
    return rows;
  }
}

class FetchResult {
  FetchResult(this.events, {required this.hitLimit});
  final List<GameEvent> events;
  final bool hitLimit;
}

/// Fetch only the newest [kEventLimit] events (structured query).
/// Falls back to a plain list read if the query is rejected.
Future<FetchResult> fetchEvents() async {
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  final projectId = cfg['projectId'] as String;
  final apiKey = cfg['apiKey'] as String;
  final client = HttpClient();
  try {
    final uri = Uri.https(
      'firestore.googleapis.com',
      '/v1/projects/$projectId/databases/(default)/documents:runQuery',
      {'key': apiKey},
    );
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'prism_pop_events'}
        ],
        'orderBy': [
          {
            'field': {'fieldPath': 'clientTime'},
            'direction': 'DESCENDING',
          }
        ],
        'limit': kEventLimit,
      },
    }));
    final response =
        await request.close().timeout(const Duration(seconds: 25));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode == 200) {
      final events = parseRunQueryEvents(jsonDecode(body) as List<dynamic>);
      return FetchResult(events, hitLimit: events.length >= kEventLimit);
    }
    // Fallback: plain list (newest may be missing, still useful).
    final listUri = Uri.https(
      'firestore.googleapis.com',
      '/v1/projects/$projectId/databases/(default)/documents/prism_pop_events',
      {'pageSize': '1000', 'key': apiKey},
    );
    final listReq = await client.getUrl(listUri);
    final listRes = await listReq.close().timeout(const Duration(seconds: 25));
    final listBody = await listRes.transform(utf8.decoder).join();
    if (listRes.statusCode != 200) {
      throw HttpException('Firebase error ${listRes.statusCode}');
    }
    final events =
        parseFirestoreEvents(jsonDecode(listBody) as Map<String, dynamic>);
    return FetchResult(events, hitLimit: false);
  } finally {
    client.close();
  }
}

class AppInfo {
  const AppInfo(this.tag, this.name, this.packageId, this.logo);
  final String tag; final String name; final String packageId; final String logo;
}

/// All 52 apps always in dashboard (logo+name), data 0 until install event.
const List<AppInfo> kAppCatalog = [
  AppInfo('prism_pop', 'Prism Pop', 'com.sajib.prism_pop', 'assets/logos/prism-pop.png'),
  AppInfo('snake_escape', 'Snake Escape', 'com.sajib.snake_escape', 'assets/logos/snake-escape.png'),
  AppInfo('mahjong_bloom', 'Mahjong Bloom', 'com.sajib.mahjong_bloom', 'assets/logos/mahjong-bloom.png'),
  AppInfo('pixel_reef', 'Pixel Reef', 'com.sajib.pixel_reef', 'assets/logos/pixel-reef.png'),
  AppInfo('bubble_bakery', 'Bubble Bakery', 'com.sajib.bubble_bakery', 'assets/logos/bubble-bakery.png'),
  AppInfo('neon_traffic_sort', 'Neon Traffic Sort', 'com.sajib.neon_traffic_sort', 'assets/logos/neon-traffic-sort.png'),
  AppInfo('gem_garden_merge', 'Gem Garden Merge', 'com.sajib.gem_garden_merge', 'assets/logos/gem-garden-merge.png'),
  AppInfo('lantern_river', 'Lantern River', 'com.sajib.lantern_river', 'assets/logos/lantern-river.png'),
  AppInfo('candy_conveyor', 'Candy Conveyor', 'com.sajib.candy_conveyor', 'assets/logos/candy-conveyor.png'),
  AppInfo('pyramid_pairs', 'Pyramid Pairs', 'com.sajib.pyramid_pairs', 'assets/logos/pyramid-pairs.png'),
  AppInfo('bubble_reef_rescue', 'Bubble Reef Rescue', 'com.sajib.bubble_reef_rescue', 'assets/logos/bubble-reef-rescue.png'),
  AppInfo('clockwork_keys', 'Clockwork Keys', 'com.sajib.clockwork_keys', 'assets/logos/clockwork-keys.png'),
  AppInfo('fruit_slice_stand', 'Fruit Slice Stand', 'com.sajib.fruit_slice_stand', 'assets/logos/fruit-slice-stand.png'),
  AppInfo('ice_cream_stack', 'Ice Cream Stack', 'com.sajib.ice_cream_stack', 'assets/logos/ice-cream-stack.png'),
  AppInfo('starlight_sudoku', 'Starlight Sudoku', 'com.sajib.starlight_sudoku', 'assets/logos/starlight-sudoku.png'),
  AppInfo('garden_hose_puzzle', 'Garden Hose Puzzle', 'com.sajib.garden_hose_puzzle', 'assets/logos/garden-hose-puzzle.png'),
  AppInfo('robot_repair_sort', 'Robot Repair Sort', 'com.sajib.robot_repair_sort', 'assets/logos/robot-repair-sort.png'),
  AppInfo('pearl_dive', 'Pearl Dive', 'com.sajib.pearl_dive', 'assets/logos/pearl-dive.png'),
  AppInfo('pizza_topping_rush', 'Pizza Topping Rush', 'com.sajib.pizza_topping_rush', 'assets/logos/pizza-topping-rush.png'),
  AppInfo('crystal_cave_match', 'Crystal Cave Match', 'com.sajib.crystal_cave_match', 'assets/logos/crystal-cave-match.png'),
  AppInfo('paper_plane_post', 'Paper Plane Post', 'com.sajib.paper_plane_post', 'assets/logos/paper-plane-post.png'),
  AppInfo('bamboo_panda_merge', 'Bamboo Panda Merge', 'com.sajib.bamboo_panda_merge', 'assets/logos/bamboo-panda-merge.png'),
  AppInfo('treasure_map_tiles', 'Treasure Map Tiles', 'com.sajib.treasure_map_tiles', 'assets/logos/treasure-map-tiles.png'),
  AppInfo('neon_brick_breaker', 'Neon Brick Breaker', 'com.sajib.neon_brick_breaker', 'assets/logos/neon-brick-breaker.png'),
  AppInfo('tea_house_sort', 'Tea House Sort', 'com.sajib.tea_house_sort', 'assets/logos/tea-house-sort.png'),
  AppInfo('firefly_forest', 'Firefly Forest', 'com.sajib.firefly_forest', 'assets/logos/firefly-forest.png'),
  AppInfo('burger_tower', 'Burger Tower', 'com.sajib.burger_tower', 'assets/logos/burger-tower.png'),
  AppInfo('snow_globe_shake', 'Snow Globe Shake', 'com.sajib.snow_globe_shake', 'assets/logos/snow-globe-shake.png'),
  AppInfo('kite_festival', 'Kite Festival', 'com.sajib.kite_festival', 'assets/logos/kite-festival.png'),
  AppInfo('aquarium_builder', 'Aquarium Builder', 'com.sajib.aquarium_builder', 'assets/logos/aquarium-builder.png'),
  AppInfo('honeycomb_harvest', 'Honeycomb Harvest', 'com.sajib.honeycomb_harvest', 'assets/logos/honeycomb-harvest.png'),
  AppInfo('metro_line_puzzle', 'Metro Line Puzzle', 'com.sajib.metro_line_puzzle', 'assets/logos/metro-line-puzzle.png'),
  AppInfo('cupcake_match', 'Cupcake Match', 'com.sajib.cupcake_match', 'assets/logos/cupcake-match.png'),
  AppInfo('volcano_gem_drop', 'Volcano Gem Drop', 'com.sajib.volcano_gem_drop', 'assets/logos/volcano-gem-drop.png'),
  AppInfo('origami_birds', 'Origami Birds', 'com.sajib.origami_birds', 'assets/logos/origami-birds.png'),
  AppInfo('farm_harvest_sort', 'Farm Harvest Sort', 'com.sajib.farm_harvest_sort', 'assets/logos/farm-harvest-sort.png'),
  AppInfo('moon_bakery_merge', 'Moon Bakery Merge', 'com.sajib.moon_bakery_merge', 'assets/logos/moon-bakery-merge.png'),
  AppInfo('bubble_tea_sort', 'Bubble Tea Sort', 'com.sajib.bubble_tea_sort', 'assets/logos/bubble-tea-sort.png'),
  AppInfo('castle_brick_sort', 'Castle Brick Sort', 'com.sajib.castle_brick_sort', 'assets/logos/castle-brick-sort.png'),
  AppInfo('rainy_day_puddles', 'Rainy Day Puddles', 'com.sajib.rainy_day_puddles', 'assets/logos/rainy-day-puddles.png'),
  AppInfo('safari_photo_snap', 'Safari Photo Snap', 'com.sajib.safari_photo_snap', 'assets/logos/safari-photo-snap.png'),
  AppInfo('sushi_train', 'Sushi Train', 'com.sajib.sushi_train', 'assets/logos/sushi-train.png'),
  AppInfo('aurora_tiles', 'Aurora Tiles', 'com.sajib.aurora_tiles', 'assets/logos/aurora-tiles.png'),
  AppInfo('toy_train_sort', 'Toy Train Sort', 'com.sajib.toy_train_sort', 'assets/logos/toy-train-sort.png'),
  AppInfo('rose_garden_pairs', 'Rose Garden Pairs', 'com.sajib.rose_garden_pairs', 'assets/logos/rose-garden-pairs.png'),
  AppInfo('space_cargo_sort', 'Space Cargo Sort', 'com.sajib.space_cargo_sort', 'assets/logos/space-cargo-sort.png'),
  AppInfo('lemonade_stand_merge', 'Lemonade Stand Merge', 'com.sajib.lemonade_stand_merge', 'assets/logos/lemonade-stand-merge.png'),
  AppInfo('ink_brush_stroke', 'Ink Brush Stroke', 'com.sajib.ink_brush_stroke', 'assets/logos/ink-brush-stroke.png'),
  AppInfo('coral_castle_match', 'Coral Castle Match', 'com.sajib.coral_castle_match', 'assets/logos/coral-castle-match.png'),
  AppInfo('hot_air_balloon_pop', 'Hot Air Balloon Pop', 'com.sajib.hot_air_balloon_pop', 'assets/logos/hot-air-balloon-pop.png'),
  AppInfo('chocolate_factory_sort', 'Chocolate Factory Sort', 'com.sajib.chocolate_factory_sort', 'assets/logos/chocolate-factory-sort.png'),
  AppInfo('firework_finale', 'Firework Finale', 'com.sajib.firework_finale', 'assets/logos/firework-finale.png'),
];
AppInfo? appInfoOf(String tag) {
  for (final a in kAppCatalog) { if (a.tag == tag) return a; }
  return null;
}
String renderTemplate(String t, PlayerRow p) => t
    .replaceAll('{name}', 'Player ${p.shortId}')
    .replaceAll('{score}', '${p.bestScore}')
    .replaceAll('{level}', '${p.bestLevel}')
    .replaceAll('{game}', p.appLabel);

/// Queue a push / more-games write in Firestore. Returns status text;
/// rules may deny (403) until owner rules/backend are set up.
Future<String> firestoreCreate(String collection, Map<String, Object?> fields) async {
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  Map<String, Object?> wrap(Object? v) => v is int
      ? {'integerValue': '$v'}
      : v is bool ? {'booleanValue': v} : {'stringValue': '$v'};
  final client = HttpClient();
  try {
    final uri = Uri.https('firestore.googleapis.com',
        '/v1/projects/${cfg['projectId']}/databases/(default)/documents/$collection',
        {'key': cfg['apiKey'] as String});
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'fields': {for (final e in fields.entries) e.key: wrap(e.value)}}));
    final res = await req.close().timeout(const Duration(seconds: 20));
    await res.transform(utf8.decoder).join();
    return res.statusCode == 200
        ? 'Firebase-e save hoyeche'
        : 'Firebase rules-e atke geche (${res.statusCode}) - rules/backend lagbe';
  } catch (_) {
    return 'Internet-e pathano jay ni';
  } finally { client.close(); }
}
