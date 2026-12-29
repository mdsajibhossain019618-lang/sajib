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

import 'backend.dart';

export 'backend.dart';

const int kEventLimit = 2000;

const Map<String, String> kAppLabels = {}; // catalog below is source

String appLabelOf(String app) =>
    appInfoOf(app)?.name ??
    app
        .split('_')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');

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

  Map<String, Object?> toJson() => {
        for (final e in fields.entries)
          e.key: (e.value is String || e.value is num || e.value is bool)
              ? e.value
              : e.value?.toString(),
      };

  factory GameEvent.fromJson(Map<dynamic, dynamic> json) => GameEvent({
        for (final e in json.entries) '${e.key}': e.value,
      });
}

/// Offline cache codec: last good Firebase snapshot, saved on-device so
/// slow/no internet still shows the full list + last real numbers.
String encodeEventsCache(List<GameEvent> events,
        {required bool hitLimit, required DateTime savedAt}) =>
    jsonEncode({
      'savedAt': savedAt.toIso8601String(),
      'hitLimit': hitLimit,
      'events': [for (final e in events) e.toJson()],
    });

({List<GameEvent> events, bool hitLimit, DateTime? savedAt})? decodeEventsCache(
    String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final m = jsonDecode(raw) as Map;
    final list = (m['events'] as List?) ?? const [];
    return (
      events: [
        for (final e in list)
          if (e is Map) GameEvent.fromJson(e),
      ],
      hitLimit: m['hitLimit'] == true,
      savedAt: DateTime.tryParse('${m['savedAt'] ?? ''}'),
    );
  } catch (_) {
    return null; // corrupt cache: bundled catalog still shows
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
    if (activeDays != null && !p.activeWithin(Duration(days: activeDays), at)) {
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
      .where((e) => e.app == app)
      .map((e) => e.deviceId)
      .toSet()
      .length;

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
      t != null &&
      t.year == now.year &&
      t.month == now.month &&
      t.day == now.day;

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
      .where(
          (e) => e.time != null && now.difference(e.time!).inMinutes.abs() <= 5)
      .map((e) => '${e.app}|${e.deviceId}')
      .toSet()
      .length;
  int get installs => totalPlayers; // clean data: every player installed
  int get sessions => events.where((e) => e.type == 'game_start').length;
  int get sessionsToday =>
      events.where((e) => e.type == 'game_start' && _isToday(e.time)).length;
  int adViews(String type) => events.where((e) => e.type == type).length;
  int get totalAdViews =>
      adViews('ad_banner') +
      adViews('ad_interstitial') +
      adViews('ad_rewarded');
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
          t != null &&
          t.year == day.year &&
          t.month == day.month &&
          t.day == day.day;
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
      final install =
          list.lastWhere((e) => e.type == 'install', orElse: () => list.last);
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
  FetchResult(this.events, {required this.hitLimit, this.quotaExceeded=false});
  final List<GameEvent> events;
  final bool hitLimit;
  final bool quotaExceeded;
}

/// Merge cached + fresh events, de-duplicated, newest first, capped.
/// Quota-safe: refreshes fetch only new events and merge into cache
/// instead of re-downloading the whole collection every minute
/// (that burned the free Firestore daily read quota -> 429 -> User 0).
List<GameEvent> mergeEvents(List<GameEvent> existing, List<GameEvent> fresh) {
  final seen = <String>{};
  final out = <GameEvent>[];
  for (final e in [...fresh, ...existing]) {
    final key = jsonEncode(e.toJson());
    if (seen.add(key)) out.add(e);
  }
  out.sort(_newestFirst);
  return out.length > kEventLimit ? out.sublist(0, kEventLimit) : out;
}

DateTime? latestEventTime(List<GameEvent> events) {
  DateTime? best;
  for (final e in events) {
    final t = e.time;
    if (t != null && (best == null || t.isAfter(best))) best = t;
  }
  return best;
}

/// Parse backend-go `GET /api/events` rows into GameEvents.
List<GameEvent> parseGoEvents(List<dynamic> rows) {
  final events = <GameEvent>[];
  for (final r in rows) {
    if (r is! Map) continue;
    events.add(GameEvent({
      'app': r['app'],
      'type': r['type'],
      'deviceId': r['deviceId'],
      'appVersion': r['appVersion'],
      'osVersion': r['osVersion'],
      'score': r['score'],
      'level': r['level'],
      'seconds': r['seconds'],
      'clientTime': r['clientTime'],
      'serverTime': r['serverTime'],
    }));
  }
  events.sort(_newestFirst);
  return events;
}

/// Parse backend-go `GET /api/games` rows into AppInfo rows.
List<AppInfo> parseGoGames(List<dynamic> rows) {
  final out = <AppInfo>[];
  for (final r in rows) {
    if (r is! Map) continue;
    final pkg = '${r['packageId'] ?? ''}';
    if (pkg.isEmpty) continue;
    out.add(AppInfo(
      '${r['tag'] ?? ''}'.isNotEmpty ? '${r['tag']}' : pkg.split('.').last,
      '${r['name'] ?? ''}',
      pkg,
      '',
      version: '${r['version'] ?? ''}',
      playUrl: '${r['playUrl'] ?? ''}',
      githubUrl: '${r['githubUrl'] ?? ''}',
    ));
  }
  return out;
}

/// Fetch only the newest [kEventLimit] events. Go server set kora
/// thakle age sekhan theke (quota nai), na cholle Firebase fallback.
Future<FetchResult> fetchEvents(
    {int limit = kEventLimit, DateTime? since}) async {
  final go = GoBackend(await BackendSettings.load());
  final rows = await go.events(limit: limit);
  if (rows != null) {
    final events = parseGoEvents(rows);
    return FetchResult(events, hitLimit: events.length >= limit);
  }
  return _fetchEventsFirebase(limit: limit, since: since);
}

Future<FetchResult> _fetchEventsFirebase(
    {int limit = kEventLimit, DateTime? since}) async {
  // Delta refresh: only events newer than the cache (tiny read count).
  if (since != null) return _fetchEventsOnce(300, since: since);
  try {
    return await _fetchEventsOnce(limit);
  } catch (_) {
    if (limit <= 1000) rethrow;
    return _fetchEventsOnce(1000);
  }
}

Future<FetchResult> _fetchEventsOnce(int limit, {DateTime? since}) async {
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  final projectId = cfg['projectId'] as String;
  final apiKey = cfg['apiKey'] as String;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final uri = Uri.https(
      'firestore.googleapis.com',
      '/v1/projects/$projectId/databases/(default)/documents:runQuery',
      {'key': apiKey},
    );
    final request =
        await client.postUrl(uri).timeout(const Duration(seconds: 15));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'prism_pop_events'}
        ],
        if (since != null)
          'where': {
            'fieldFilter': {
              'field': {'fieldPath': 'clientTime'},
              'op': 'GREATER_THAN',
              'value': {
                'stringValue': since
                    .subtract(const Duration(minutes: 2))
                    .toUtc()
                    .toIso8601String()
              },
            }
          },
        'orderBy': [
          {
            'field': {'fieldPath': 'clientTime'},
            'direction': 'DESCENDING',
          }
        ],
        'limit': limit,
      },
    }));
    final response = await request.close().timeout(const Duration(seconds: 30));
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 45));
    if (response.statusCode == 200) {
      final events = parseRunQueryEvents(jsonDecode(body) as List<dynamic>);
      return FetchResult(events, hitLimit: events.length >= limit);
    }
    if (response.statusCode == 429) {
      // Free daily read quota exhausted: do NOT retry (burns more).
      return FetchResult(const [], hitLimit: false, quotaExceeded: true);
    }
    // Fallback: plain list (newest may be missing, still useful).
    final listUri = Uri.https(
      'firestore.googleapis.com',
      '/v1/projects/$projectId/databases/(default)/documents/prism_pop_events',
      {'pageSize': '1000', 'key': apiKey},
    );
    final listReq =
        await client.getUrl(listUri).timeout(const Duration(seconds: 15));
    final listRes = await listReq.close().timeout(const Duration(seconds: 30));
    final listBody = await listRes
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 45));
    if (listRes.statusCode != 200) {
      throw HttpException('Go server error ${listRes.statusCode}');
    }
    final events =
        parseFirestoreEvents(jsonDecode(listBody) as Map<String, dynamic>);
    return FetchResult(events, hitLimit: false);
  } finally {
    client.close();
  }
}

class AppInfo {
  const AppInfo(this.tag, this.name, this.packageId, this.logo,
      {this.version = '', this.playUrl = '', this.logoBase64 = '', this.githubUrl = ''});
  final String tag;
  final String name;
  final String packageId;
  final String logo;
  final String version;
  final String playUrl;
  final String logoBase64;
  final String githubUrl;
  String get storeUrl => playUrl.isNotEmpty
      ? playUrl
      : 'https://play.google.com/store/apps/details?id=$packageId';

  /// Overlay [o] (owner edit / remote `more_games` doc) on this entry.
  /// Empty fields in [o] never erase a known name/logo/version, so the
  /// same logo + version show on every dashboard screen.
  // Bundled real logo is authoritative for catalog games: a wrong
  // uploaded logo (e.g. SB NEXT TV saved for Prism Pop) in local edits
  // or remote more_games must never cover it. Uploaded logos still
  // apply to new apps that have no bundled asset.
  AppInfo mergedWith(AppInfo o) => AppInfo(
        tag,
        o.name.isNotEmpty ? o.name : name,
        packageId,
        logo.startsWith('assets/')
            ? logo
            : (o.logo.isNotEmpty ? o.logo : logo),
        version: o.version.isNotEmpty ? o.version : version,
        playUrl: o.playUrl.isNotEmpty ? o.playUrl : playUrl,
        logoBase64: logo.startsWith('assets/')
            ? ''
            : (o.logoBase64.isNotEmpty ? o.logoBase64 : logoBase64),
        githubUrl: o.githubUrl.isNotEmpty ? o.githubUrl : githubUrl,
      );
}

extension AppInfoCache on AppInfo {
  Map<String, Object?> toJson() => {
        'tag': tag,
        'name': name,
        'package': packageId,
        'logo': logo,
        'version': version,
        'playUrl': playUrl,
        'logoBase64': logoBase64,
        'githubUrl': githubUrl,
      };
}

AppInfo appInfoFromJson(Map<dynamic, dynamic> m) => AppInfo(
      '${m['tag'] ?? ''}',
      '${m['name'] ?? ''}',
      '${m['package'] ?? ''}',
      '${m['logo'] ?? ''}',
      version: '${m['version'] ?? ''}',
      playUrl: '${m['playUrl'] ?? ''}',
      logoBase64: '${m['logoBase64'] ?? ''}',
      githubUrl: '${m['githubUrl'] ?? ''}',
    );

String encodeAppsCache(List<AppInfo> apps) =>
    jsonEncode([for (final a in apps) a.toJson()]);

List<AppInfo> decodeAppsCache(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw) as List;
    return [
      for (final e in list)
        if (e is Map) appInfoFromJson(e)
    ];
  } catch (_) {
    return const [];
  }
}

/// One catalog for the whole dashboard: bundled 52 apps, overlaid by
/// phone-local edits, overlaid by the live Firebase `more_games` docs
/// (the same docs the games' More Games page reads). New apps that are
/// only in edits/remote are appended, never duplicated by package.
List<AppInfo> effectiveCatalog(
    {List<AppInfo> extra = const [], List<AppInfo> remote = const []}) {
  final byPkg = <String, AppInfo>{};
  final order = <String>[];
  void add(AppInfo a, {bool overlay = false}) {
    if (a.packageId.isEmpty) return;
    final prev = byPkg[a.packageId];
    if (prev == null) {
      byPkg[a.packageId] = a;
      order.add(a.packageId);
    } else if (overlay) {
      byPkg[a.packageId] = prev.mergedWith(a);
    }
  }

  for (final a in kAppCatalog) {
    add(a);
  }
  for (final a in extra) {
    add(a, overlay: true);
  }
  for (final a in remote) {
    add(a, overlay: true);
  }
  return [for (final pkg in order) byPkg[pkg]!];
}

AppInfo? catalogInfoOf(List<AppInfo> catalog, String tag) {
  for (final a in catalog) {
    if (a.tag == tag) return a;
  }
  return null;
}

/// Numeric dotted-version compare: 1.0.8 > 1.0.7, 1.10.0 > 1.9.0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .split(RegExp(r'[^0-9]+'))
      .where((x) => x.isNotEmpty)
      .map(int.parse)
      .toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < pa.length || i < pb.length; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

String latestVersionOf(Iterable<String> versions) {
  var best = '';
  for (final v in versions) {
    if (v.isEmpty || v == '-') continue;
    if (best.isEmpty || compareVersions(v, best) > 0) best = v;
  }
  return best;
}

/// Parse a Firestore `more_games` list response into AppInfo rows.
List<AppInfo> parseMoreGames(Map<String, dynamic> json) {
  final docs = (json['documents'] as List?) ?? const [];
  final out = <AppInfo>[];
  for (final doc in docs) {
    if (doc is! Map) continue;
    final f = (doc['fields'] as Map?) ?? const {};
    String str(String k) => '${firestoreValue(f[k]) ?? ''}';
    final pkg = str('packageId');
    if (pkg.isEmpty) continue;
    if (firestoreValue(f['enabled']) == false) continue;
    out.add(AppInfo(
      str('tag').isNotEmpty ? str('tag') : pkg.split('.').last,
      str('name'),
      pkg,
      '',
      version: str('version'),
      playUrl: str('playStoreUrl'),
      logoBase64: str('logoBase64'),
      githubUrl: str('githubUrl'),
    ));
  }
  return out;
}

Future<Map<String, dynamic>> _firebaseCfg() async =>
    jsonDecode(await rootBundle.loadString('assets/firebase_config.json'))
        as Map<String, dynamic>;

/// Live `more_games` docs (public read). Null on failure so the
/// dashboard keeps its cached/bundled catalog instead of blanking.
Future<List<AppInfo>?> fetchMoreGames() async {
  // Go server-e game thakle sekhan theke; khali/down hole Firebase.
  final goRows = await GoBackend(await BackendSettings.load()).games();
  if (goRows != null && goRows.isNotEmpty) return parseGoGames(goRows);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final cfg = await _firebaseCfg();
    final uri = Uri.https(
        'firestore.googleapis.com',
        '/v1/projects/${cfg['projectId']}/databases/(default)/documents/more_games',
        {'pageSize': '200', 'key': cfg['apiKey'] as String});
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 15));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) return null;
    return parseMoreGames(jsonDecode(body) as Map<String, dynamic>);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// All 52 apps always in dashboard (logo+name), data 0 until install event.
const List<AppInfo> kAppCatalog = [
  AppInfo('prism_pop', 'Prism Pop', 'com.sajib.prism_pop',
      'assets/logos/prism-pop.png',
      version: '1.0.8'),
  AppInfo('snake_escape', 'Snake Escape', 'com.sajib.snake_escape',
      'assets/logos/snake-escape.png'),
  AppInfo('mahjong_bloom', 'Mahjong Bloom', 'com.sajib.mahjong_bloom',
      'assets/logos/mahjong-bloom.png'),
  AppInfo('pixel_reef', 'Pixel Reef', 'com.sajib.pixel_reef',
      'assets/logos/pixel-reef.png'),
  AppInfo('bubble_bakery', 'Bubble Bakery', 'com.sajib.bubble_bakery',
      'assets/logos/bubble-bakery.png'),
  AppInfo('neon_traffic_sort', 'Neon Traffic Sort',
      'com.sajib.neon_traffic_sort', 'assets/logos/neon-traffic-sort.png'),
  AppInfo('gem_garden_merge', 'Gem Garden Merge', 'com.sajib.gem_garden_merge',
      'assets/logos/gem-garden-merge.png'),
  AppInfo('lantern_river', 'Lantern River', 'com.sajib.lantern_river',
      'assets/logos/lantern-river.png'),
  AppInfo('candy_conveyor', 'Candy Conveyor', 'com.sajib.candy_conveyor',
      'assets/logos/candy-conveyor.png'),
  AppInfo('pyramid_pairs', 'Pyramid Pairs', 'com.sajib.pyramid_pairs',
      'assets/logos/pyramid-pairs.png'),
  AppInfo('bubble_reef_rescue', 'Bubble Reef Rescue',
      'com.sajib.bubble_reef_rescue', 'assets/logos/bubble-reef-rescue.png'),
  AppInfo('clockwork_keys', 'Clockwork Keys', 'com.sajib.clockwork_keys',
      'assets/logos/clockwork-keys.png'),
  AppInfo('fruit_slice_stand', 'Fruit Slice Stand',
      'com.sajib.fruit_slice_stand', 'assets/logos/fruit-slice-stand.png'),
  AppInfo('ice_cream_stack', 'Ice Cream Stack', 'com.sajib.ice_cream_stack',
      'assets/logos/ice-cream-stack.png'),
  AppInfo('starlight_sudoku', 'Starlight Sudoku', 'com.sajib.starlight_sudoku',
      'assets/logos/starlight-sudoku.png'),
  AppInfo('garden_hose_puzzle', 'Garden Hose Puzzle',
      'com.sajib.garden_hose_puzzle', 'assets/logos/garden-hose-puzzle.png'),
  AppInfo('robot_repair_sort', 'Robot Repair Sort',
      'com.sajib.robot_repair_sort', 'assets/logos/robot-repair-sort.png'),
  AppInfo('pearl_dive', 'Pearl Dive', 'com.sajib.pearl_dive',
      'assets/logos/pearl-dive.png'),
  AppInfo('pizza_topping_rush', 'Pizza Topping Rush',
      'com.sajib.pizza_topping_rush', 'assets/logos/pizza-topping-rush.png'),
  AppInfo('crystal_cave_match', 'Crystal Cave Match',
      'com.sajib.crystal_cave_match', 'assets/logos/crystal-cave-match.png'),
  AppInfo('paper_plane_post', 'Paper Plane Post', 'com.sajib.paper_plane_post',
      'assets/logos/paper-plane-post.png'),
  AppInfo('bamboo_panda_merge', 'Bamboo Panda Merge',
      'com.sajib.bamboo_panda_merge', 'assets/logos/bamboo-panda-merge.png'),
  AppInfo('treasure_map_tiles', 'Treasure Map Tiles',
      'com.sajib.treasure_map_tiles', 'assets/logos/treasure-map-tiles.png'),
  AppInfo('neon_brick_breaker', 'Neon Brick Breaker',
      'com.sajib.neon_brick_breaker', 'assets/logos/neon-brick-breaker.png'),
  AppInfo('tea_house_sort', 'Tea House Sort', 'com.sajib.tea_house_sort',
      'assets/logos/tea-house-sort.png'),
  AppInfo('firefly_forest', 'Firefly Forest', 'com.sajib.firefly_forest',
      'assets/logos/firefly-forest.png'),
  AppInfo('burger_tower', 'Burger Tower', 'com.sajib.burger_tower',
      'assets/logos/burger-tower.png'),
  AppInfo('snow_globe_shake', 'Snow Globe Shake', 'com.sajib.snow_globe_shake',
      'assets/logos/snow-globe-shake.png'),
  AppInfo('kite_festival', 'Kite Festival', 'com.sajib.kite_festival',
      'assets/logos/kite-festival.png'),
  AppInfo('aquarium_builder', 'Aquarium Builder', 'com.sajib.aquarium_builder',
      'assets/logos/aquarium-builder.png'),
  AppInfo('honeycomb_harvest', 'Honeycomb Harvest',
      'com.sajib.honeycomb_harvest', 'assets/logos/honeycomb-harvest.png'),
  AppInfo('metro_line_puzzle', 'Metro Line Puzzle',
      'com.sajib.metro_line_puzzle', 'assets/logos/metro-line-puzzle.png'),
  AppInfo('cupcake_match', 'Cupcake Match', 'com.sajib.cupcake_match',
      'assets/logos/cupcake-match.png'),
  AppInfo('volcano_gem_drop', 'Volcano Gem Drop', 'com.sajib.volcano_gem_drop',
      'assets/logos/volcano-gem-drop.png'),
  AppInfo('origami_birds', 'Origami Birds', 'com.sajib.origami_birds',
      'assets/logos/origami-birds.png'),
  AppInfo('farm_harvest_sort', 'Farm Harvest Sort',
      'com.sajib.farm_harvest_sort', 'assets/logos/farm-harvest-sort.png'),
  AppInfo('moon_bakery_merge', 'Moon Bakery Merge',
      'com.sajib.moon_bakery_merge', 'assets/logos/moon-bakery-merge.png'),
  AppInfo('bubble_tea_sort', 'Bubble Tea Sort', 'com.sajib.bubble_tea_sort',
      'assets/logos/bubble-tea-sort.png'),
  AppInfo('castle_brick_sort', 'Castle Brick Sort',
      'com.sajib.castle_brick_sort', 'assets/logos/castle-brick-sort.png'),
  AppInfo('rainy_day_puddles', 'Rainy Day Puddles',
      'com.sajib.rainy_day_puddles', 'assets/logos/rainy-day-puddles.png'),
  AppInfo('safari_photo_snap', 'Safari Photo Snap',
      'com.sajib.safari_photo_snap', 'assets/logos/safari-photo-snap.png'),
  AppInfo('sushi_train', 'Sushi Train', 'com.sajib.sushi_train',
      'assets/logos/sushi-train.png'),
  AppInfo('aurora_tiles', 'Aurora Tiles', 'com.sajib.aurora_tiles',
      'assets/logos/aurora-tiles.png'),
  AppInfo('toy_train_sort', 'Toy Train Sort', 'com.sajib.toy_train_sort',
      'assets/logos/toy-train-sort.png'),
  AppInfo('rose_garden_pairs', 'Rose Garden Pairs',
      'com.sajib.rose_garden_pairs', 'assets/logos/rose-garden-pairs.png'),
  AppInfo('space_cargo_sort', 'Space Cargo Sort', 'com.sajib.space_cargo_sort',
      'assets/logos/space-cargo-sort.png'),
  AppInfo(
      'lemonade_stand_merge',
      'Lemonade Stand Merge',
      'com.sajib.lemonade_stand_merge',
      'assets/logos/lemonade-stand-merge.png'),
  AppInfo('ink_brush_stroke', 'Ink Brush Stroke', 'com.sajib.ink_brush_stroke',
      'assets/logos/ink-brush-stroke.png'),
  AppInfo('coral_castle_match', 'Coral Castle Match',
      'com.sajib.coral_castle_match', 'assets/logos/coral-castle-match.png'),
  AppInfo('hot_air_balloon_pop', 'Hot Air Balloon Pop',
      'com.sajib.hot_air_balloon_pop', 'assets/logos/hot-air-balloon-pop.png'),
  AppInfo(
      'chocolate_factory_sort',
      'Chocolate Factory Sort',
      'com.sajib.chocolate_factory_sort',
      'assets/logos/chocolate-factory-sort.png'),
  AppInfo('firework_finale', 'Firework Finale', 'com.sajib.firework_finale',
      'assets/logos/firework-finale.png'),
];
AppInfo? appInfoOf(String tag) {
  for (final a in kAppCatalog) {
    if (a.tag == tag) return a;
  }
  return null;
}

String renderTemplate(String t, PlayerRow p) => t
    .replaceAll('{name}', 'Player ${p.shortId}')
    .replaceAll('{score}', '${p.bestScore}')
    .replaceAll('{level}', '${p.bestLevel}')
    .replaceAll('{game}', p.appLabel);

/// Queue a push / more-games / remote-config write.
///
/// Firestore rules only allow create on the shared `prism_pop_events`
/// collection (the dedicated collections return 403), so queue docs are
/// written there with `type` = the logical collection name. The Cloud
/// Function in `backend/functions` picks up
/// `type == 'notification_queue' && status == 'queued'` docs and sends
/// the real FCM push server-side; no admin secret lives in this APK.
/// Queue docs carry no install event, so cleanEvents() keeps them out
/// of player numbers.
Future<String> firestoreCreate(
    String collection, Map<String, Object?> fields) async {
  // Notification Go server-eo queue hoy (push worker pore); Firebase
  // queue ager motoi thake fallback hisebe.
  var goMsg = '';
  if (collection == 'notification_queue') {
    final go = GoBackend(await BackendSettings.load());
    if (await go.queueNotification(
        app: '${fields['app'] ?? 'all'}',
        title: '${fields['title'] ?? ''}',
        body: '${fields['body'] ?? fields['message'] ?? ''}')) {
      goMsg = 'Go server-e queue hoyeche. ';
    }
  }
  final fb = await _firestoreCreateFirebase(collection, fields);
  return '$goMsg$fb';
}

Future<String> _firestoreCreateFirebase(
    String collection, Map<String, Object?> fields) async {
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  Map<String, Object?> wrap(Object? v) => v is int
      ? {'integerValue': '$v'}
      : v is bool
          ? {'booleanValue': v}
          : {'stringValue': '$v'};
  final all = <String, Object?>{
    'type': collection,
    'status': fields['status'] ?? 'queued',
    'clientTime': DateTime.now().toUtc().toIso8601String(),
    ...fields,
  };
  final client = HttpClient();
  try {
    final uri = Uri.https(
        'firestore.googleapis.com',
        '/v1/projects/${cfg['projectId']}/databases/(default)/documents/prism_pop_events',
        {'key': cfg['apiKey'] as String});
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'fields': {for (final e in all.entries) e.key: wrap(e.value)}
    }));
    final res = await req.close().timeout(const Duration(seconds: 20));
    await res.transform(utf8.decoder).join();
    return res.statusCode == 200
        ? 'Go server-e save hoyeche (queue)'
        : 'Go server-e save hoy ni (${res.statusCode})';
  } catch (_) {
    return 'Internet-e pathano jay ni';
  } finally {
    client.close();
  }
}

/// Owner Firebase Auth sign-in (email/password REST). Password is used
/// once, never stored; only the short-lived ID token is returned.
/// Rules allow more_games writes only for the verified owner email.
Future<String?> ownerIdToken(String email, String password) async {
  if (email.trim().isEmpty || password.isEmpty) return null;
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  final client = HttpClient();
  try {
    final uri = Uri.https('identitytoolkit.googleapis.com',
        '/v1/accounts:signInWithPassword', {'key': cfg['apiKey'] as String});
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'email': email.trim().toLowerCase(),
      'password': password,
      'returnSecureToken': true,
    }));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) return null;
    return (jsonDecode(body) as Map)['idToken'] as String?;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Save a game to the real `more_games` collection (what the games'
/// More Games page reads). With the owner's Firebase password it writes
/// directly (rules: public read, verified-owner write). Without it, or
/// before the rules are deployed, it falls back to the queue doc.
Future<String> saveMoreGame(Map<String, Object?> fields,
    {String ownerEmail = '', String ownerPassword = ''}) async {
  // Go server set thakle sekhaneo save (dual-write); Firebase ager
  // motoi cholbe, tai hosting na uthleo kichu bhangbe na.
  final go = GoBackend(await BackendSettings.load());
  final goOk = await go.putGame({
    'packageId': fields['packageId'],
    'tag': fields['tag'],
    'name': fields['name'],
    'version': fields['version'] ?? '',
    'playUrl': fields['playStoreUrl'] ?? '',
  });
  final fb = await _saveMoreGameFirebase(fields,
      ownerEmail: ownerEmail, ownerPassword: ownerPassword);
  return goOk ? 'Go server-e save hoyeche. $fb' : fb;
}

Future<String> _saveMoreGameFirebase(Map<String, Object?> fields,
    {String ownerEmail = '', String ownerPassword = ''}) async {
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  Map<String, Object?> wrap(Object? v) => v is int
      ? {'integerValue': '$v'}
      : v is bool
          ? {'booleanValue': v}
          : {'stringValue': '$v'};
  final token = await ownerIdToken(ownerEmail, ownerPassword);
  final client = HttpClient();
  try {
    final uri = Uri.https(
        'firestore.googleapis.com',
        '/v1/projects/${cfg['projectId']}/databases/(default)/documents/more_games/${fields['packageId']}',
        {
          'key': cfg['apiKey'] as String,
          // Merge-patch only the sent fields: an edit that does not
          // upload a new logo/version must not erase the saved one.
          'updateMask.fieldPaths': fields.keys.toList(),
        });
    final req = await client.patchUrl(uri);
    req.headers.contentType = ContentType.json;
    if (token != null) req.headers.set('Authorization', 'Bearer $token');
    req.write(jsonEncode({
      'fields': {for (final e in fields.entries) e.key: wrap(e.value)}
    }));
    final res = await req.close().timeout(const Duration(seconds: 20));
    await res.transform(utf8.decoder).join();
    if (res.statusCode == 200) {
      return 'More Games-e save hoyeche — game-gulote nije nije asbe';
    }
  } catch (_) {
  } finally {
    client.close();
  }
  final q = await firestoreCreate('more_games', fields);
  return '$q. More Games-e direct jete owner Go server password din (ekhon queue-te ache)';
}

/// Remote Config, connected through Firebase today: the value lives on
/// the game's `more_games` doc (`interstitialEvery`, public read,
/// verified-owner write — same rules that already work), and is also
/// written to the dedicated `remote_config/{tag}` doc when its rules
/// are deployed. Reading checks both, dedicated doc first.
Future<({bool connected, int? every, String msg})> fetchRemoteConfig(
    AppInfo info) async {
  final goEvery =
      await GoBackend(await BackendSettings.load()).interstitialEvery(info.tag);
  if (goEvery != null) {
    return (
      connected: true,
      every: goEvery,
      msg: 'Remote Config connected — Go server theke load hoyeche.'
    );
  }
  final client = HttpClient();
  try {
    final cfg = await _firebaseCfg();
    Future<(int, Map<String, dynamic>?)> get(String path) async {
      final uri = Uri.https(
          'firestore.googleapis.com',
          '/v1/projects/${cfg['projectId']}/databases/(default)/documents/$path',
          {'key': cfg['apiKey'] as String});
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      return (
        res.statusCode,
        res.statusCode == 200 ? jsonDecode(body) as Map<String, dynamic> : null
      );
    }

    int? everyOf(Map<String, dynamic>? doc) {
      final f = (doc?['fields'] as Map?) ?? const {};
      final v = firestoreValue(f['interstitialEvery']);
      return v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    }

    final (rcCode, rcDoc) = await get('remote_config/${info.tag}');
    final rcEvery = everyOf(rcDoc);
    if (rcCode == 200 && rcEvery != null) {
      return (
        connected: true,
        every: rcEvery,
        msg: 'Remote Config connected — Go server theke load hoyeche.'
      );
    }
    final (mgCode, mgDoc) = await get('more_games/${info.packageId}');
    final mgEvery = everyOf(mgDoc);
    if (mgCode == 200) {
      return (
        connected: true,
        every: mgEvery,
        msg: mgEvery == null
            ? 'Remote Config connected — ekhono set kora hoy ni, save korun.'
            : 'Remote Config connected — Go server theke load hoyeche.'
      );
    }
    return (
      connected: false,
      every: null,
      msg: 'Remote Config load hoy ni ($mgCode) — internet/rules check korun.'
    );
  } catch (_) {
    return (
      connected: false,
      every: null,
      msg: 'Remote Config load hoy ni — internet check korun.'
    );
  } finally {
    client.close();
  }
}

Future<String> saveRemoteConfig(AppInfo info, int every,
    {String ownerEmail = '', String ownerPassword = ''}) async {
  // Go server-e age save; Firebase-eo dual-write owner password thakle.
  final go = GoBackend(await BackendSettings.load());
  final goOk = await go.putGame({
    'packageId': info.packageId,
    'tag': info.tag,
    'name': info.name,
    'version': info.version,
    'playUrl': info.playUrl,
    'interstitialEvery': every,
  });
  final token = await ownerIdToken(ownerEmail, ownerPassword);
  if (token == null) {
    return goOk
        ? 'Remote Config Go server-e save hoyeche — game sekhan theke nibe.'
        : 'Owner Go server password din — password chara Remote Config save hobe na.';
  }
  final cfg = await _firebaseCfg();
  Map<String, Object?> wrap(Object? v) => v is int
      ? {'integerValue': '$v'}
      : v is bool
          ? {'booleanValue': v}
          : {'stringValue': '$v'};
  Future<int> patch(String path, Map<String, Object?> fields) async {
    final client = HttpClient();
    try {
      final uri = Uri.https(
          'firestore.googleapis.com',
          '/v1/projects/${cfg['projectId']}/databases/(default)/documents/$path',
          {
            'key': cfg['apiKey'] as String,
            'updateMask.fieldPaths': fields.keys.toList()
          });
      final req = await client.patchUrl(uri);
      req.headers.contentType = ContentType.json;
      req.headers.set('Authorization', 'Bearer $token');
      req.write(jsonEncode({
        'fields': {for (final e in fields.entries) e.key: wrap(e.value)}
      }));
      final res = await req.close().timeout(const Duration(seconds: 20));
      await res.transform(utf8.decoder).join();
      return res.statusCode;
    } catch (_) {
      return 0;
    } finally {
      client.close();
    }
  }

  final now = DateTime.now().toUtc().toIso8601String();
  // Primary: more_games doc (rules already live). Best-effort mirror:
  // dedicated remote_config doc (works once its rules are deployed).
  final primary = await patch('more_games/${info.packageId}', {
    'interstitialEvery': every,
    'remoteConfigUpdatedAt': now,
  });
  final mirror = await patch('remote_config/${info.tag}', {
    'app': info.tag,
    'packageId': info.packageId,
    'interstitialEvery': every,
    'updatedAt': now,
  });
  if (primary == 200) {
    return mirror == 200
        ? 'Remote Config save hoyeche — game Go server theke nibe.'
        : 'Remote Config save hoyeche (Go server-e) — game sekhan theke nibe.';
  }
  final q = await firestoreCreate(
      'remote_config', {'app': info.tag, 'interstitialEvery': every});
  return 'Direct save hoy ni ($primary). $q — owner password/rules check korun.';
}

/// Real notification history for one game (queue docs live in
/// prism_pop_events; status is updated by the server Cloud Function
/// to sent / no_tokens / failed once it is deployed).
Future<List<Map<String, Object?>>> fetchNotifications(String tag) async {
  final client = HttpClient();
  try {
    final cfg = await _firebaseCfg();
    final uri = Uri.https(
        'firestore.googleapis.com',
        '/v1/projects/${cfg['projectId']}/databases/(default)/documents:runQuery',
        {'key': cfg['apiKey'] as String});
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'prism_pop_events'}
        ],
        'where': {
          'compositeFilter': {
            'op': 'AND',
            'filters': [
              {
                'fieldFilter': {
                  'field': {'fieldPath': 'type'},
                  'op': 'EQUAL',
                  'value': {'stringValue': 'notification_queue'}
                }
              },
              {
                'fieldFilter': {
                  'field': {'fieldPath': 'app'},
                  'op': 'EQUAL',
                  'value': {'stringValue': tag}
                }
              },
            ],
          },
        },
        'limit': 50,
      },
    }));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) return const [];
    final rows = jsonDecode(body) as List;
    final out = <Map<String, Object?>>[];
    for (final row in rows) {
      if (row is Map && row['document'] is Map) {
        final f = (row['document']['fields'] as Map?) ?? const {};
        out.add(
            {for (final e in f.entries) '${e.key}': firestoreValue(e.value)});
      }
    }
    out.sort((a, b) => '${b['clientTime']}'.compareTo('${a['clientTime']}'));
    return out;
  } catch (_) {
    return const [];
  } finally {
    client.close();
  }
}
