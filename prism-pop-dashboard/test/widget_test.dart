// Dashboard parsing + aggregation tests (Firestore REST shape).
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop_dashboard/main.dart';
import 'package:prism_pop_dashboard/admin.dart';
import 'package:prism_pop_dashboard/sdk_guide.dart';
import 'package:prism_pop_dashboard/website.dart';
import 'package:prism_pop_dashboard/github_import.dart';

Map<String, dynamic> doc(Map<String, Object?> fields) => {
      'fields': {
        for (final e in fields.entries)
          e.key: e.value is int
              ? {'integerValue': '${e.value}'}
              : {'stringValue': '${e.value}'},
      },
    };

void main() {
  test('parses Blogger feed counts and posts', () {
    const body = '{"feed":{"openSearch\$totalResults":{"\$t":"2"},'
        '"entry":[{"title":{"\$t":"Welcome"},'
        '"published":{"\$t":"2026-12-26T10:00:00.000-08:00"},'
        '"link":[{"rel":"alternate","href":"https://x.blogspot.com/p.html"}]}]}}';
    final r = parseBloggerFeed(body);
    expect(r.total, 2);
    expect(r.entries.single.title, 'Welcome');
    expect(r.entries.single.url, 'https://x.blogspot.com/p.html');
    expect(gamePostHtml(kAppCatalog.first, ''), contains('com.sajib.prism_pop'));
  });

  test('mergeEvents dedupes delta refresh (quota-safe)', () {
    GameEvent e(String t, int score) => GameEvent({
          'type': 'game_end', 'app': 'prism_pop', 'deviceId': 'd1',
          'clientTime': t, 'score': score,
        });
    final old = [e('2026-12-28T10:00:00Z', 100)];
    final fresh = [e('2026-12-28T10:00:00Z', 100), e('2026-12-28T11:00:00Z', 200)];
    final merged = mergeEvents(old, fresh);
    expect(merged.length, 2);
    expect(merged.first.score, 200);
    expect(latestEventTime(merged), isNotNull);
  });

  test('parses Firestore REST documents newest first', () {
    final events = parseFirestoreEvents({
      'documents': [
        doc({
          'type': 'install',
          'deviceId': 'aaaa1111bbbb',
          'clientTime': '2026-12-25T01:00:00Z',
        }),
        doc({
          'type': 'game_end',
          'deviceId': 'aaaa1111bbbb',
          'score': 2220,
          'level': 6,
          'seconds': 199,
          'clientTime': '2026-12-25T02:00:00Z',
        }),
      ],
    });
    expect(events.length, 2);
    expect(events.first.type, 'game_end');
    expect(events.first.score, 2220);
    expect(events.first.level, 6);
    expect(events.first.shortId, 'aaaa1111');
  });

  test('aggregates players, installs, sessions and ads', () {
    final now = DateTime(2026, 12, 25, 12);
    GameEvent ev(String type, String device, DateTime t,
            [Map<String, Object?> extra = const {}]) =>
        GameEvent({
          'type': type,
          'deviceId': device,
          'clientTime': t.toUtc().toIso8601String(),
          ...extra,
        });
    final stats = DashboardStats([
      ev('install', 'device-one', now),
      ev('game_start', 'device-one', now),
      ev('ad_banner', 'device-one', now),
      ev('game_end', 'device-one', now,
          {'score': 500, 'level': 3, 'seconds': 60}),
      ev('install', 'device-two', now.subtract(const Duration(days: 2))),
      ev('game_start', 'device-two', now.subtract(const Duration(days: 2))),
    ], now: now);
    expect(stats.totalPlayers, 2);
    expect(stats.installs, 2);
    expect(stats.playersToday, 1);
    expect(stats.sessions, 2);
    expect(stats.sessionsToday, 1);
    expect(stats.totalAdViews, 1);
    expect(stats.bestScore, 500);
    expect(stats.bestLevel, 3);
    expect(stats.players.length, 2);
    expect(stats.last14Days.length, 14);
    expect(stats.last14Days.last.sessions, 1);
  });

  test('clean data: no-install devices and pre-install events dropped', () {
    final now = DateTime(2026, 12, 25, 12);
    GameEvent ev(String type, String device, DateTime t) => GameEvent({
          'type': type,
          'deviceId': device,
          'clientTime': t.toUtc().toIso8601String(),
        });
    final stats = DashboardStats([
      ev('game_start', 'ghost-device', now), // no install: dropped
      ev('game_start', 'real-device', now.subtract(const Duration(hours: 2))),
      ev('install', 'real-device', now.subtract(const Duration(hours: 1))),
      ev('game_start', 'real-device', now),
    ], now: now);
    expect(stats.totalPlayers, 1);
    expect(stats.sessions, 1); // pre-install session dropped
    expect(stats.events.length, 2);
  });

  test('filterPlayers searches, filters and sorts for thousands', () {
    PlayerRow row(String id, int score, int sessions, DateTime last) =>
        PlayerRow(
          app: 'prism_pop',
          deviceId: id,
          appVersion: '1.0.4',
          osVersion: 'Android 15',
          sessions: sessions,
          adViews: 0,
          bestScore: score,
          bestLevel: 1,
          playSeconds: 0,
          firstSeen: last,
          lastSeen: last,
          events: const [],
        );
    final now = DateTime(2026, 12, 25);
    final players = [
      row('aaaa1111', 100, 5, now),
      row('bbbb2222', 900, 1, now.subtract(const Duration(days: 20))),
      row('cccc3333', 500, 9, now.subtract(const Duration(days: 2))),
    ];
    expect(filterPlayers(players, query: 'bbbb').single.deviceId, 'bbbb2222');
    expect(filterPlayers(players, activeDays: 7, now: now).length, 2);
    expect(filterPlayers(players, sort: PlayerSort.bestScore).first.deviceId,
        'bbbb2222');
    expect(filterPlayers(players, appVersion: '9.9.9'), isEmpty);
  });

  test('multi-app: one dashboard, per-app filter and summary', () {
    final now = DateTime(2026, 12, 25, 12);
    GameEvent ev(String type, String device, String? app,
            [Map<String, Object?> extra = const {}]) =>
        GameEvent({
          'type': type,
          'deviceId': device,
          if (app != null) 'app': app,
          'clientTime': now.toUtc().toIso8601String(),
          ...extra,
        });
    final raw = [
      ev('install', 'same-phone', null), // old Prism Pop, no app field
      ev('game_start', 'same-phone', null),
      ev('install', 'same-phone', 'snake_escape'),
      ev('game_start', 'same-phone', 'snake_escape'),
      ev('ad_rewarded', 'same-phone', 'snake_escape'),
      ev('game_end', 'same-phone', 'snake_escape',
          {'score': 900, 'level': 4, 'seconds': 80}),
    ];
    final all = DashboardStats(raw, now: now);
    expect(all.apps.length, 52);
    expect(all.apps.first, 'prism_pop');
    expect(all.totalPlayers, 2); // same phone, two apps = two installs
    expect(all.perApp['snake_escape']!.players, 1);
    expect(all.perApp['snake_escape']!.adViews, 1);
    expect(all.perApp['prism_pop']!.sessions, 1);
    final snake = DashboardStats(raw, now: now, appFilter: 'snake_escape');
    expect(snake.totalPlayers, 1);
    expect(snake.bestScore, 900);
    expect(snake.players.single.appLabel, 'Snake Escape');
    expect(
        filterPlayers(all.players, app: 'prism_pop').single.app, 'prism_pop');
  });

  test('catalog: 52 apps logo+name, zero before install, data after', () {
    expect(kAppCatalog.length, 52);
    expect(kAppCatalog.map((a) => a.tag).toSet().length, 52);
    expect(appInfoOf('mahjong_bloom')!.logo, contains('mahjong-bloom.png'));
    final empty = DashboardStats([]);
    expect(empty.apps.length, 52);
    expect(empty.playersOf('mahjong_bloom'), 0);
    final t = DateTime.utc(2026, 12, 25, 10).toIso8601String();
    final stats = DashboardStats([
      GameEvent({
        'type': 'install',
        'app': 'mahjong_bloom',
        'deviceId': 'd1',
        'clientTime': t
      }),
      GameEvent({
        'type': 'game_end',
        'app': 'mahjong_bloom',
        'deviceId': 'd1',
        'score': 4050,
        'level': 11,
        'clientTime': t
      }),
    ]);
    expect(stats.playersOf('mahjong_bloom'), 1);
    expect(renderTemplate('{game} {score} L{level}', stats.players.first),
        'Mahjong Bloom 4050 L11');
  });

  test('admin home: 2 games, problem top, not-connected version', () {
    final t = DateTime.utc(2026, 12, 26, 2).toIso8601String();
    GameEvent ev(String type, String app) => GameEvent({
          'type': type,
          'app': app,
          'deviceId': 'd1',
          'appVersion': '1.0.0',
          'clientTime': t
        });
    final rows = gameRows(DashboardStats([
      ev('install', 'prism_pop'),
      ev('install', 'snake_escape'),
      ev('crash', 'snake_escape'),
    ]));
    expect(rows.length, 52);
    expect(rows.first.info.tag, 'snake_escape'); // problem game top
    expect(rows.first.crashes, 1);
    expect(rows.firstWhere((r) => r.info.tag == 'mahjong_bloom').version,
        'সংযুক্ত নয়');
  });

  test('version: list/overview headline 1.0.8, real user data 1.0.7', () {
    final t = DateTime.utc(2026, 12, 28, 10).toIso8601String();
    GameEvent ev(String type, String device) => GameEvent({
          'type': type,
          'app': 'prism_pop',
          'deviceId': device,
          'appVersion': '1.0.7',
          'clientTime': t,
        });
    final catalog = effectiveCatalog(remote: const [
      AppInfo('prism_pop', 'Prism Pop', 'com.sajib.prism_pop', '',
          version: '1.0.8', logoBase64: 'cmVtb3RlLWxvZ28='),
    ]);
    final row = gameRows(
            DashboardStats([
              ev('install', 'd1'),
              ev('game_start', 'd1'),
              ev('install', 'd2')
            ]),
            catalog)
        .firstWhere((r) => r.info.tag == 'prism_pop');
    expect(row.version, '1.0.8'); // list + Overview headline match
    expect(row.realVersion, '1.0.7'); // real installed data, not faked
    expect(row.playersByRealVersion, {'1.0.7': 2});
    // Bundled real logo wins: wrong uploaded logo never covers it.
    expect(row.info.logoBase64, '');
    expect(row.info.logo, contains('prism-pop.png'));
    expect(catalog.length, 52); // merged, not duplicated
  });

  test('parseMoreGames + compareVersions', () {
    final apps = parseMoreGames({
      'documents': [
        doc({
          'name': 'Prism Pop',
          'packageId': 'com.sajib.prism_pop',
          'tag': 'prism_pop',
          'version': '1.0.8',
          'playStoreUrl':
              'https://play.google.com/store/apps/details?id=com.sajib.prism_pop'
        }),
      ],
    });
    expect(apps.single.version, '1.0.8');
    expect(compareVersions('1.0.8', '1.0.7'), greaterThan(0));
    expect(compareVersions('1.10.0', '1.9.0'), greaterThan(0));
    expect(latestVersionOf(['1.0.7', '-', '1.0.8']), '1.0.8');
    // Empty override never erases known version/logo.
    const base = AppInfo('prism_pop', 'Prism Pop', 'com.sajib.prism_pop',
        'assets/logos/prism-pop.png',
        version: '1.0.8');
    final merged = base
        .mergedWith(const AppInfo('prism_pop', '', 'com.sajib.prism_pop', ''));
    expect(merged.version, '1.0.8');
    expect(merged.logo, contains('prism-pop.png'));
  });

  test('offline cache: events+apps roundtrip, corrupt cache safe', () {
    final t = DateTime.utc(2026, 12, 28, 15);
    final raw = encodeEventsCache([
      GameEvent({
        'type': 'install',
        'app': 'prism_pop',
        'deviceId': 'd1',
        'appVersion': '1.0.8',
        'clientTime': t.toIso8601String()
      }),
      GameEvent({
        'type': 'game_end',
        'app': 'prism_pop',
        'deviceId': 'd1',
        'score': 5210,
        'level': 14,
        'clientTime': t.toIso8601String()
      }),
    ], hitLimit: false, savedAt: t);
    final back = decodeEventsCache(raw)!;
    expect(back.events.length, 2);
    expect(back.savedAt, t);
    final stats = DashboardStats(back.events);
    expect(stats.totalPlayers, 1);
    expect(stats.bestScore, 5210);
    expect(decodeEventsCache('not json'), isNull);
    expect(decodeEventsCache(null), isNull);
    final apps = decodeAppsCache(encodeAppsCache(const [
      AppInfo('prism_pop', 'Prism Pop', 'com.sajib.prism_pop', '',
          version: '1.0.8'),
    ]));
    expect(apps.single.version, '1.0.8');
    expect(decodeAppsCache('bad'), isEmpty);
    // No data at all: bundled list still has every game (never blank).
    expect(gameRows(DashboardStats(const [])).length, 52);
  });

  test('universal SDK guide: sob framework, event niyom ache', () {
    expect(
        kSdkSnippets.keys,
        containsAll([
          'Flutter',
          'Kotlin/Java',
          'React Native',
          'Unity (C#)',
          'Godot',
          'Web/Python/REST'
        ]));
    expect(kSdkSnippets['Web/Python/REST'], contains('api.sajibplaystudio.com/api/events'));
    expect(kSdkSnippets['Web/Python/REST'], contains('install'));
    expect(kSdkSnippets['Flutter'], contains('gameEnd'));
  });

  test('go backend: url normalize, events+games parse', () {
    expect(normalizeBackendUrl(''), '');
    expect(normalizeBackendUrl('api.example.com/'), 'https://api.example.com');
    expect(normalizeBackendUrl(' https://api.example.com// '),
        'https://api.example.com');
    expect(const BackendSettings('', '').hasServer, isFalse);
    final events = parseGoEvents([
      {
        'app': 'prism_pop', 'type': 'install', 'deviceId': 'd1',
        'appVersion': '1.0.8', 'serverTime': '2026-12-29T10:00:00Z',
      },
      {
        'app': 'prism_pop', 'type': 'game_end', 'deviceId': 'd1',
        'score': 5210, 'level': 14, 'seconds': 90,
        'serverTime': '2026-12-29T11:00:00Z',
      },
    ]);
    final stats = DashboardStats(events);
    expect(stats.totalPlayers, 1);
    expect(stats.bestScore, 5210);
    expect(stats.bestLevel, 14);
    final games = parseGoGames([
      {
        'packageId': 'com.sajib.prism_pop', 'tag': 'prism_pop',
        'name': 'Prism Pop', 'version': '1.0.8', 'playUrl': '',
      },
      {'packageId': '', 'name': 'Bad'},
    ]);
    expect(games.single.name, 'Prism Pop');
    expect(games.single.version, '1.0.8');
  });

  test('github import: url parse + package/version ber kora', () {
    final r = parseGithubUrl('https://github.com/mdsajibhossain019618-lang/sajib/tree/main/prism-pop');
    expect(r?.owner, 'mdsajibhossain019618-lang');
    expect(r?.repo, 'sajib');
    expect(r?.path, 'prism-pop');
    expect(parseGithubUrl('owner/my-game')?.repo, 'my-game');
    expect(parseGithubUrl('https://example.com/a/b'), isNull);
    expect(extractPackageId('android/app/build.gradle',
        'applicationId = "com.sajib.my_game"'), 'com.sajib.my_game');
    expect(extractPackageId('android/app/src/main/AndroidManifest.xml',
        '<manifest package="com.sajib.x">'), 'com.sajib.x');
    expect(extractPackageId('capacitor.config.ts',
        "appId: 'com.sajib.web_game'"), 'com.sajib.web_game');
    expect(extractVersion('pubspec.yaml', 'name: my_game\nversion: 1.2.3+4'), '1.2.3');
    expect(extractName('pubspec.yaml', 'name: my_game'), 'My Game');
    expect(frameworkOf(['pubspec.yaml', 'lib/main.dart']), 'Flutter');
    expect(frameworkOf(['project.godot']), 'Godot');
  });
}
