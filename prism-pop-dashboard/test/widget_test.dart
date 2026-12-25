// Dashboard parsing + aggregation tests (Firestore REST shape).
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop_dashboard/main.dart';

Map<String, dynamic> doc(Map<String, Object?> fields) => {
      'fields': {
        for (final e in fields.entries)
          e.key: e.value is int
              ? {'integerValue': '${e.value}'}
              : {'stringValue': '${e.value}'},
      },
    };

void main() {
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
      ev('game_end', 'device-one', now, {'score': 500, 'level': 3, 'seconds': 60}),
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
    expect(
        filterPlayers(players, sort: PlayerSort.bestScore).first.deviceId,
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
    expect(all.apps.length, 52); expect(all.apps.first, 'prism_pop');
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
      GameEvent({'type': 'install', 'app': 'mahjong_bloom', 'deviceId': 'd1', 'clientTime': t}),
      GameEvent({'type': 'game_end', 'app': 'mahjong_bloom', 'deviceId': 'd1', 'score': 4050, 'level': 11, 'clientTime': t}),
    ]);
    expect(stats.playersOf('mahjong_bloom'), 1);
    expect(renderTemplate('{game} {score} L{level}', stats.players.first),
        'Mahjong Bloom 4050 L11');
  });
}
