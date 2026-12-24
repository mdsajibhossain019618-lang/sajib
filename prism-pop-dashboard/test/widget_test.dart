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
}
