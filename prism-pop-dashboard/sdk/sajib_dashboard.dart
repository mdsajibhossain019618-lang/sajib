// Flutter/Dart — Sajib Dashboard event pathan.
import 'dart:convert';
import 'dart:io';

class SajibDashboard {
  SajibDashboard(this.appTag, this.appVersion, this.deviceId, this.apiKey);
  final String appTag, appVersion, deviceId, apiKey;
  Future<void> event(String type, {int? score, int? level}) async {
    final fields = <String, Object?>{
      'app': appTag, 'type': type, 'deviceId': deviceId,
      'appVersion': appVersion,
      'clientTime': DateTime.now().toUtc().toIso8601String(),
      if (score != null) 'score': score,
      if (level != null) 'level': level,
    };
    Map<String, Object?> wrap(Object? v) => v is int
        ? {'integerValue': '$v'} : {'stringValue': '$v'};
    final client = HttpClient();
    try {
      final uri = Uri.https('firestore.googleapis.com',
          '/v1/projects/bangla-golpo-studio/databases/(default)/documents/prism_pop_events',
          {'key': apiKey});
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(
          {'fields': {for (final e in fields.entries) e.key: wrap(e.value)}}));
      await req.close();
    } catch (_) { /* offline hole game cholbe, event bad */ }
    client.close();
  }
  Future<void> install() => event('install');
  Future<void> appOpen() => event('app_open');
  Future<void> gameStart() => event('game_start');
  Future<void> gameEnd(int score, int level) =>
      event('game_end', score: score, level: level);
}
