// Prism Pop owner dashboard.
//
// Reads live events from the game's Firebase project (Firestore
// collection "prism_pop_events", written by the Prism Pop game app)
// through the Firestore REST API and shows real player analytics:
// who is playing, who played when, how many phones have the app,
// sessions, scores and ad views. No demo data. Auto-refreshes every
// 30 seconds.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const DashboardApp());
}

class DashboardApp extends StatelessWidget {
  const DashboardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Prism Pop Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF1B1440),
      ),
      home: const DashboardPage(),
    );
  }
}

/// One analytics event sent by the game.
class GameEvent {
  GameEvent(this.fields);
  final Map<String, Object?> fields;

  String get type => fields['type'] as String? ?? 'unknown';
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

/// Unwrap one Firestore REST typed value ({stringValue: ...} etc).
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

/// Parse a Firestore REST list-documents response into events,
/// newest first.
List<GameEvent> parseFirestoreEvents(Map<String, dynamic> json) {
  final docs = (json['documents'] as List?) ?? const [];
  final events = <GameEvent>[];
  for (final doc in docs) {
    if (doc is! Map) continue;
    final fields = (doc['fields'] as Map?) ?? const {};
    events.add(GameEvent({
      for (final e in fields.entries) '${e.key}': firestoreValue(e.value),
    }));
  }
  events.sort((a, b) {
    final ta = a.time, tb = b.time;
    if (ta == null || tb == null) return 0;
    return tb.compareTo(ta);
  });
  return events;
}

/// Aggregated numbers for the dashboard cards.
class DashboardStats {
  DashboardStats(this.events, {DateTime? now}) : now = now ?? DateTime.now();

  final List<GameEvent> events;
  final DateTime now;

  bool _isToday(DateTime? t) =>
      t != null && t.year == now.year && t.month == now.month && t.day == now.day;

  Set<String> get devices => events.map((e) => e.deviceId).toSet();
  int get totalPlayers => devices.length;
  int get playersToday =>
      events.where((e) => _isToday(e.time)).map((e) => e.deviceId).toSet().length;

  /// Devices with any event in the last 5 minutes.
  int get activeNow => events
      .where((e) =>
          e.time != null && now.difference(e.time!).inMinutes.abs() <= 5)
      .map((e) => e.deviceId)
      .toSet()
      .length;

  int get installs => events
      .where((e) => e.type == 'install')
      .map((e) => e.deviceId)
      .toSet()
      .length;
  int get sessions => events.where((e) => e.type == 'game_start').length;
  int get sessionsToday => events
      .where((e) => e.type == 'game_start' && _isToday(e.time))
      .length;
  int adViews(String type) => events.where((e) => e.type == type).length;
  int get totalAdViews =>
      adViews('ad_banner') + adViews('ad_interstitial') + adViews('ad_rewarded');
  int get bestScore =>
      events.map((e) => e.score ?? 0).fold(0, max);
  int get bestLevel =>
      events.map((e) => e.level ?? 0).fold(0, max);
  int get totalPlaySeconds => events
      .where((e) => e.type == 'game_end')
      .map((e) => e.seconds ?? 0)
      .fold(0, (a, b) => a + b);

  /// Sessions per day for the last 14 days, oldest first.
  List<({DateTime day, int sessions})> get last14Days {
    return List.generate(14, (i) {
      final day = DateTime(now.year, now.month, now.day - (13 - i));
      final count = events.where((e) {
        final t = e.time;
        return e.type == 'game_start' &&
            t != null &&
            t.year == day.year &&
            t.month == day.month &&
            t.day == day.day;
      }).length;
      return (day: day, sessions: count);
    });
  }

  /// One row per player/device, most recently seen first.
  List<PlayerRow> get players {
    final byDevice = <String, List<GameEvent>>{};
    for (final e in events) {
      byDevice.putIfAbsent(e.deviceId, () => []).add(e);
    }
    final rows = byDevice.entries.map((entry) {
      final list = entry.value; // newest first (events are sorted)
      return PlayerRow(
        deviceId: entry.key,
        appVersion: list.first.appVersion,
        osVersion: list.first.osVersion,
        sessions: list.where((e) => e.type == 'game_start').length,
        adViews: list.where((e) => e.type.startsWith('ad_')).length,
        bestScore: list.map((e) => e.score ?? 0).fold(0, max),
        bestLevel: list.map((e) => e.level ?? 0).fold(0, max),
        firstSeen: list.last.time,
        lastSeen: list.first.time,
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

class PlayerRow {
  PlayerRow({
    required this.deviceId,
    required this.appVersion,
    required this.osVersion,
    required this.sessions,
    required this.adViews,
    required this.bestScore,
    required this.bestLevel,
    required this.firstSeen,
    required this.lastSeen,
  });

  final String deviceId;
  final String appVersion;
  final String osVersion;
  final int sessions;
  final int adViews;
  final int bestScore;
  final int bestLevel;
  final DateTime? firstSeen;
  final DateTime? lastSeen;

  String get shortId =>
      deviceId.length > 8 ? deviceId.substring(0, 8) : deviceId;
}

/// Fetch all events from Firestore (paged, newest data included).
Future<List<GameEvent>> fetchEvents() async {
  final raw = await rootBundle.loadString('assets/firebase_config.json');
  final cfg = jsonDecode(raw) as Map<String, dynamic>;
  final projectId = cfg['projectId'] as String;
  final apiKey = cfg['apiKey'] as String;

  final events = <GameEvent>[];
  String? pageToken;
  final client = HttpClient();
  try {
    for (var page = 0; page < 10; page++) {
      final uri = Uri.https(
        'firestore.googleapis.com',
        '/v1/projects/$projectId/databases/(default)/documents/prism_pop_events',
        {
          'pageSize': '1000',
          'key': apiKey,
          if (pageToken != null) 'pageToken': pageToken,
        },
      );
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw HttpException('Firebase error ${response.statusCode}');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      events.addAll(parseFirestoreEvents(json));
      pageToken = json['nextPageToken'] as String?;
      if (pageToken == null) break;
    }
  } finally {
    client.close();
  }
  events.sort((a, b) {
    final ta = a.time, tb = b.time;
    if (ta == null || tb == null) return 0;
    return tb.compareTo(ta);
  });
  return events;
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  DashboardStats? _stats;
  String? _error;
  bool _loading = true;
  DateTime? _updatedAt;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final events = await fetchEvents();
      if (!mounted) return;
      setState(() {
        _stats = DashboardStats(events);
        _error = null;
        _loading = false;
        _updatedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Data load hoy ni. Internet check kore refresh din.';
        _loading = false;
      });
    }
  }

  String _fmtTime(DateTime? t) {
    if (t == null) return '-';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.day}/${t.month} ${two(t.hour)}:${two(t.minute)}';
  }

  Widget _card(String label, String value, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withOpacity(0.85), color.withOpacity(0.55)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(height: 8),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w900)),
          Text(label,
              style: TextStyle(
                  color: Colors.white.withOpacity(0.9), fontSize: 12)),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800)),
      );

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Prism Pop Dashboard',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _refresh,
          ),
        ],
      ),
      body: _loading && stats == null
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: [
                  Row(children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                          color: Color(0xFF46D26E), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _error ??
                          'Live Firebase data'
                              '${_updatedAt == null ? '' : ' - updated ${_fmtTime(_updatedAt)}'}',
                      style: TextStyle(
                          color: _error == null
                              ? Colors.white70
                              : const Color(0xFFFF8A8A),
                          fontSize: 13),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  if (stats != null) ...[
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.35,
                      children: [
                        _card('Ekhon khelche (5 min)', '${stats.activeNow}',
                            const Color(0xFF46D26E), Icons.play_circle_fill),
                        _card('Aj kheleche', '${stats.playersToday}',
                            const Color(0xFF32AAFF), Icons.today),
                        _card('Mot player / phone', '${stats.totalPlayers}',
                            const Color(0xFFAA64FF), Icons.people),
                        _card('Install (phone e app)', '${stats.installs}',
                            const Color(0xFFFF5CA8), Icons.phone_android),
                        _card('Mot game session', '${stats.sessions}',
                            const Color(0xFFFFAA28), Icons.sports_esports),
                        _card('Ajker session', '${stats.sessionsToday}',
                            const Color(0xFF2AD4C4), Icons.bolt),
                        _card('Mot ad view', '${stats.totalAdViews}',
                            const Color(0xFFFF5C5C), Icons.ads_click),
                        _card('Best score / level',
                            '${stats.bestScore} / L${stats.bestLevel}',
                            const Color(0xFF7C5CFF), Icons.emoji_events),
                      ],
                    ),
                    _sectionTitle('Ad view breakdown'),
                    _infoCard([
                      'Banner: ${stats.adViews('ad_banner')}',
                      'Interstitial (10 level por por): ${stats.adViews('ad_interstitial')}',
                      'Rewarded: ${stats.adViews('ad_rewarded')}',
                      'Mot khelar somoy: ${(stats.totalPlaySeconds / 60).toStringAsFixed(1)} min',
                      'Mot event: ${stats.events.length}',
                    ]),
                    _sectionTitle('Shesh 14 diner session'),
                    _chart(stats),
                    _sectionTitle('Player list (ke kokhon kheleche)'),
                    for (final p in stats.players) _playerTile(p),
                    _sectionTitle('Recent events'),
                    for (final e in stats.events.take(50)) _eventTile(e),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _infoCard(List<String> lines) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(line,
                  style: const TextStyle(color: Colors.white, fontSize: 14)),
            ),
        ],
      ),
    );
  }

  Widget _chart(DashboardStats stats) {
    final days = stats.last14Days;
    final maxSessions = days.map((d) => d.sessions).fold(1, max);
    return Container(
      height: 140,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in days)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('${d.sessions}',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 10)),
                  const SizedBox(height: 4),
                  Container(
                    width: 12,
                    height: 70 * d.sessions / maxSessions + 3,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF32AAFF), Color(0xFFAA64FF)],
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('${d.day.day}/${d.day.month}',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 9)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _playerTile(PlayerRow p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.person, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text('Player ${p.shortId}',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
            const Spacer(),
            Text('Last: ${_fmtTime(p.lastSeen)}',
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          Text(
            'App v${p.appVersion} - Session ${p.sessions} - '
            'Best ${p.bestScore} (L${p.bestLevel}) - Ad ${p.adViews}\n'
            'First: ${_fmtTime(p.firstSeen)} - ${p.osVersion}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _eventTile(GameEvent e) {
    final extra = [
      if (e.score != null) 'score ${e.score}',
      if (e.level != null) 'level ${e.level}',
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      child: Row(children: [
        Expanded(
          child: Text(
            '${e.type} - ${e.shortId}${extra.isEmpty ? '' : ' ($extra)'}',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ),
        Text(_fmtTime(e.time),
            style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ]),
    );
  }
}
