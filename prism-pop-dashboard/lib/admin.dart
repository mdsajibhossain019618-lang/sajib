import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'games.dart';
import 'sdk_guide.dart';

const _card = Color(0xFF241B57);
Widget cardBox(Widget child) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: _card.withOpacity(.85),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12)),
      child: child,
    );
TextStyle t(double s, [FontWeight w = FontWeight.w700, Color c = Colors.white]) =>
    TextStyle(color: c, fontSize: s, fontWeight: w);

/// The one logo widget for every dashboard screen: uploaded/remote
/// logo first, then the bundled asset, so a game's icon is the same
/// in the list, chips, Overview, Players, Notify and edit page.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.info, this.size = 58});
  final AppInfo? info;
  final double size;
  @override
  Widget build(BuildContext context) {
    final a = info;
    Widget fallback() => Icon(Icons.sports_esports,
        size: size, color: Colors.white54);
    Widget img;
    if (a == null) {
      img = fallback();
    } else if (a.logoBase64.isNotEmpty) {
      img = Image.memory(base64Decode(a.logoBase64),
          width: size, height: size, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => a.logo.startsWith('assets/')
              ? Image.asset(a.logo, width: size, height: size, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => fallback())
              : fallback());
    } else if (a.logo.startsWith('assets/')) {
      img = Image.asset(a.logo, width: size, height: size, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback());
    } else if (a.logo.isNotEmpty) {
      img = Image.file(File(a.logo), width: size, height: size,
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback());
    } else {
      img = fallback();
    }
    return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24), child: img);
  }
}

class GameRow {
  GameRow(this.info, this.events);
  final AppInfo info;
  final List<GameEvent> events;
  int get users => events.map((e) => e.deviceId).toSet().length;
  int get crashes => events.where((e) => e.type.contains('crash')).length;
  int get ads => events.where((e) => e.type.startsWith('ad_')).length;
  int get sessions => events.where((e) => e.type == 'game_start').length;
  /// Headline version: the owner's latest/catalog version (same on the
  /// list and in Overview). Falls back to real event data only when no
  /// catalog version is known.
  String get version => info.version.isNotEmpty
      ? info.version
      : (realVersion.isEmpty ? 'সংযুক্ত নয়' : realVersion);

  /// Real version data: newest appVersion actually seen in user events.
  String get realVersion =>
      latestVersionOf(events.map((e) => e.appVersion));

  /// Real players per installed version (latest event per device).
  Map<String, int> get playersByRealVersion {
    final latest = <String, GameEvent>{};
    for (final e in events) { // newest first
      if (e.appVersion == '-' || e.appVersion.isEmpty) continue;
      latest.putIfAbsent(e.deviceId, () => e);
    }
    final out = <String, int>{};
    for (final e in latest.values) {
      out[e.appVersion] = (out[e.appVersion] ?? 0) + 1;
    }
    return out;
  }
  bool get problem => crashes > 0;
  String get status => crashes > 0
      ? '⚠ সমস্যা: $crashes crash'
      : users == 0
          ? 'Data load hoy ni (Go server/internet)'
          : '✓ ঠিক আছে';
}

List<GameRow> gameRows(DashboardStats s,
    [List<AppInfo> catalog = kAppCatalog]) {
  final rows = [
    for (final a in catalog)
      GameRow(a, s.allEvents.where((e) => e.app == a.tag).toList())
  ];
  rows.sort((a, b) {
    if (a.problem != b.problem) return a.problem ? -1 : 1;
    return b.users.compareTo(a.users);
  });
  return rows;
}

// ---------- Lock: owner email + fingerprint/PIN, no secret in APK ----------
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool? _unlocked;
  String? _email;
  final _emailC = TextEditingController();
  final _pinC = TextEditingController();
  String _msg = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _email = p.getString('owner_email');
      _unlocked = false;
    });
  }

  Future<void> _unlock() async {
    final p = await SharedPreferences.getInstance();
    if (_email == null) {
      if (!_emailC.text.contains('@') || _pinC.text.length < 4) {
        setState(() => _msg = 'Email ar kompokkhe 4 digit PIN din');
        return;
      }
      await p.setString('owner_email', _emailC.text.trim().toLowerCase());
      await p.setString('owner_pin', _pinC.text);
      setState(() => _unlocked = true);
      return;
    }
    if (_emailC.text.trim().toLowerCase() != _email) {
      setState(() => _msg = 'Shudhu owner email diye dhoka jabe');
      return;
    }
    // Fingerprint first, PIN fallback.
    try {
      final auth = LocalAuthentication();
      if (await auth.canCheckBiometrics &&
          await auth.authenticate(
              localizedReason: 'Dashboard khulte fingerprint din')) {
        setState(() => _unlocked = true);
        return;
      }
    } catch (_) {}
    if (_pinC.text == p.getString('owner_pin')) {
      setState(() => _unlocked = true);
    } else {
      setState(() => _msg = 'Fingerprint/PIN mile ni');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_unlocked == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_unlocked!) return widget.child;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF2A1B6E), Color(0xFF0E0930)])),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: cardBox(Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock, color: Color(0xFFFFC94D), size: 54),
                Text('My Games Dashboard', style: t(22, FontWeight.w900)),
                Text(_email == null ? 'Prothombar owner email + PIN set korun' : 'Owner login',
                    style: t(14, FontWeight.w600, Colors.white70)),
                const SizedBox(height: 16),
                TextField(controller: _emailC, keyboardType: TextInputType.emailAddress,
                    style: t(16), decoration: const InputDecoration(labelText: 'Owner email', labelStyle: TextStyle(color: Colors.white70))),
                TextField(controller: _pinC, obscureText: true, keyboardType: TextInputType.number,
                    style: t(16), decoration: const InputDecoration(labelText: 'PIN (fingerprint na hole)', labelStyle: TextStyle(color: Colors.white70))),
                if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_msg, style: t(13, FontWeight.w700, const Color(0xFFFF8A8A)))),
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, height: 52,
                    child: FilledButton.icon(onPressed: _unlock, icon: const Icon(Icons.fingerprint), label: const Text('Fingerprint diye khulun'))),
              ])),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- Home: all games cards, search/filter/add ----------
class GamesHomeTab extends StatefulWidget {
  const GamesHomeTab(
      {super.key, required this.stats, this.catalog = kAppCatalog,
       this.onCatalogChanged});
  final DashboardStats stats;
  final List<AppInfo> catalog;
  final Future<void> Function()? onCatalogChanged;
  @override
  State<GamesHomeTab> createState() => _GamesHomeTabState();
}

class _GamesHomeTabState extends State<GamesHomeTab> {
  String _q = '';
  String _filter = 'Sob';
  Future<void> _loadExtra() async => widget.onCatalogChanged?.call();

  @override
  Widget build(BuildContext context) {
    var rows = gameRows(widget.stats, widget.catalog);
    rows = rows.where((r) {
      if (_q.isNotEmpty && !r.info.name.toLowerCase().contains(_q.toLowerCase())) return false;
      if (_filter == 'সমস্যা' && !r.problem) return false;
      if (_filter == 'User ache' && r.users == 0) return false;
      if (_filter == 'Data nai' && r.users > 0) return false;
      return true;
    }).toList();
    final crashes = rows.fold(0, (a, r) => a + r.crashes);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 90), children: [
      if (crashes > 0)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: cardBox(Row(children: [
          const Icon(Icons.warning, color: Color(0xFFFF8A8A)),
          const SizedBox(width: 8),
          Expanded(child: Text('$crashes crash/problem pawa geche — upore dekhen', style: t(14))),
        ]))),
      TextField(
        onChanged: (v) => setState(() => _q = v),
        style: t(16),
        decoration: InputDecoration(
            hintText: 'Game search korun…', hintStyle: const TextStyle(color: Colors.white54),
            prefixIcon: const Icon(Icons.search, color: Colors.white70),
            filled: true, fillColor: Colors.white.withOpacity(.08),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, children: [
        for (final f in ['Sob', 'সমস্যা', 'User ache', 'Data nai'])
          ChoiceChip(label: Text(f), selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f)),
        ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Game add/update'),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddGamePage()));
              _loadExtra();
            }),
        ActionChip(avatar: const Icon(Icons.code, size: 18), label: const Text('SDK / Guide'),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SdkGuidePage()))),
      ]),
      const SizedBox(height: 12),
      for (var i = 0; i < rows.length; i++) _gameCard(rows[i], i),
    ]);
  }

  Widget _gameCard(GameRow r, int i) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => GameDetailPage(row: r, stats: widget.stats))),
        child: cardBox(Row(children: [
          AppLogo(info: r.info, size: 58),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.info.name, style: t(17, FontWeight.w900)),
            Text('Version: ${r.version} • User: ${r.users} • Crash: ${r.crashes}',
                style: t(13, FontWeight.w600, Colors.white70)),
            Text('আয়: সংযুক্ত নয় (AdMob real nai) • ${r.status}',
                style: t(13, FontWeight.w700, r.problem ? const Color(0xFFFF8A8A) : const Color(0xFF46D26E))),
          ])),
          IconButton(icon: const Icon(Icons.edit, color: Colors.white70),
              tooltip: 'Update korun',
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute(
                    builder: (_) => AddGamePage(existing: r.info)));
                _loadExtra();
              }),
          const Icon(Icons.chevron_right, color: Colors.white54),
        ])),
      ),
    );
  }
}

// ---------- Per-game detail: 8 tabs ----------
class GameDetailPage extends StatelessWidget {
  const GameDetailPage({super.key, required this.row, required this.stats});
  final GameRow row;
  final DashboardStats stats;
  @override
  Widget build(BuildContext context) {
    final ev = row.events;
    final players = DashboardStats(ev, appFilter: row.info.tag).players;
    final bestLevel = ev.map((e) => e.level ?? 0).fold(0, max);
    final bestScore = ev.map((e) => e.score ?? 0).fold(0, max);
    Widget info(String s) => Padding(padding: const EdgeInsets.all(16), child: cardBox(Text(s, style: t(15, FontWeight.w600))));
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: AppBar(
          title: Text(row.info.name),
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Overview'), Tab(text: 'User'), Tab(text: 'Level'), Tab(text: 'Ads'),
            Tab(text: 'Crash'), Tab(text: 'Notification'), Tab(text: 'Remote Config'), Tab(text: 'Links'),
          ]),
        ),
        body: TabBarView(children: [
          ListView(padding: const EdgeInsets.all(16), children: [
            cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                AppLogo(info: row.info, size: 52),
                const SizedBox(width: 12),
                Expanded(child: Text(row.info.name, style: t(18, FontWeight.w900))),
              ]),
              const SizedBox(height: 12),
              Text('User: ${row.users} • Session: ${row.sessions}', style: t(16)),
              Text('Best score: $bestScore • Best level: $bestLevel', style: t(16)),
              Text('Version: ${row.version} • অবস্থা: ${row.status}', style: t(15, FontWeight.w700, Colors.white70)),
              Text(
                  row.realVersion.isEmpty
                      ? 'Real data ekhono load hoy ni — Go server/internet-e somossa hole emon dekhay, server chalu hole asbe'
                      : 'User-der phone-e ekhon (real data): ${row.playersByRealVersion.entries.map((e) => '${e.key} (${e.value} jon)').join(', ')}'
                          '${row.realVersion != row.version ? ' — notun ${row.version} install kore khulle ekhane bodlabe' : ''}',
                  style: t(13, FontWeight.w600, Colors.white60)),
              const SizedBox(height: 12),
              _Bars(values: [for (final d in DashboardStats(ev).last14Days) d.sessions]),
              Text('Shesh 14 din session chart', style: t(12, FontWeight.w600, Colors.white54)),
            ])),
          ]),
          players.isEmpty
              ? info('User data load hoy ni — Go server theke data na ele 0 dekhay. Server chalu hole real user asbe.')
              : ListView(children: [
                  for (final p in players)
                    ListTile(title: Text('Player ${p.shortId}', style: t(15)),
                        subtitle: Text('Version ${p.appVersion} • Score ${p.bestScore} • Level ${p.bestLevel} • ${p.sessions} session', style: t(13, FontWeight.w600, Colors.white70)))
                ]),
          _LevelTab(row: row),
          _AdsTab(row: row),
          _CrashTab(row: row),
          _NotifyMini(row: row),
          _RemoteMini(row: row),
          ListView(padding: const EdgeInsets.all(16), children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: cardBox(ListTile(
                title: Text('Jekono language-e connect (SDK Guide)', style: t(16)),
                subtitle: Text('Flutter/Kotlin/Unity/Godot/Web — sob framework',
                    style: t(12, FontWeight.w600, Colors.white60)),
                trailing: const Icon(Icons.code, color: Colors.white70),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const SdkGuidePage())),
              )),
            ),
            _link('Play Store', row.info.storeUrl),
            _link('Go server', 'https://api.sajibplaystudio.com'),
            _link('GitHub code', 'https://github.com/mdsajibhossain019618-lang/sajib'),
            info('Package: ${row.info.packageId}'),
          ]),
        ]),
      ),
    );
  }

  Widget _link(String label, String url) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: cardBox(ListTile(
          title: Text(label, style: t(16)),
          trailing: const Icon(Icons.open_in_new, color: Colors.white70),
          onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        )),
      );
}

class _LevelTab extends StatelessWidget {
  const _LevelTab({required this.row});
  final GameRow row;
  @override
  Widget build(BuildContext context) {
    // Real: highest level reached per device + game_end count per level.
    final bestByDevice = <String, int>{};
    final endsByLevel = <int, int>{};
    for (final e in row.events) {
      final lv = e.level ?? 0;
      if (lv > (bestByDevice[e.deviceId] ?? 0)) bestByDevice[e.deviceId] = lv;
      if (e.type == 'game_end' && lv > 0) {
        endsByLevel[lv] = (endsByLevel[lv] ?? 0) + 1;
      }
    }
    final reached = <int, int>{};
    for (final lv in bestByDevice.values) {
      if (lv > 0) reached[lv] = (reached[lv] ?? 0) + 1;
    }
    final levels = {...reached.keys, ...endsByLevel.keys}.toList()..sort();
    if (levels.isEmpty) {
      return Padding(padding: const EdgeInsets.all(16),
          child: cardBox(Text('Level data ekhono nai — user khele game_end/level_up pathale ekhane real data asbe.',
              style: t(15, FontWeight.w600))));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Best level: ${levels.last} • User: ${row.users}', style: t(16, FontWeight.w900)),
        const SizedBox(height: 10),
        for (final lv in levels)
          Padding(padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text('Level $lv', style: t(14))),
                Text('${reached[lv] ?? 0} jon poucheche • ${endsByLevel[lv] ?? 0} game sesh',
                    style: t(13, FontWeight.w600, Colors.white70)),
              ])),
      ])),
    ]);
  }
}

class _AdsTab extends StatelessWidget {
  const _AdsTab({required this.row});
  final GameRow row;
  @override
  Widget build(BuildContext context) {
    int n(String type) => row.events.where((e) => e.type == type).length;
    final banner = n('ad_banner'), inter = n('ad_interstitial'),
        rewarded = n('ad_rewarded');
    return ListView(padding: const EdgeInsets.all(16), children: [
      cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Mot ad view (real): ${banner + inter + rewarded}', style: t(16, FontWeight.w900)),
        const SizedBox(height: 10),
        Text('Banner: $banner', style: t(15, FontWeight.w600)),
        Text('Interstitial: $inter', style: t(15, FontWeight.w600)),
        Text('Rewarded: $rewarded', style: t(15, FontWeight.w600)),
        Text('User proti ad: ${row.users == 0 ? 0 : ((banner + inter + rewarded) / row.users).toStringAsFixed(1)}',
            style: t(15, FontWeight.w600)),
        const SizedBox(height: 10),
        Text('আয়: সংযুক্ত নয় — ekhon test ad, real AdMob + bank/payment setup hole asol ay ekhane asbe. Banano songkhya deya hoy ni.',
            style: t(13, FontWeight.w700, const Color(0xFFFFC94D))),
      ])),
    ]);
  }
}

class _CrashTab extends StatelessWidget {
  const _CrashTab({required this.row});
  final GameRow row;
  @override
  Widget build(BuildContext context) {
    final crashes = row.events.where((e) => e.type.contains('crash')).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(crashes.isEmpty
            ? 'Crash event ekhono ashe ni (real data-te 0)'
            : '${crashes.length} crash event pawa geche (real)',
            style: t(16, FontWeight.w900)),
        const SizedBox(height: 8),
        for (final e in crashes.take(50))
          Padding(padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text('${e.time ?? ''} • Player ${e.shortId} • Version ${e.appVersion}',
                  style: t(13, FontWeight.w600, Colors.white70))),
        const SizedBox(height: 8),
        Text('Note: Crashlytics ekhono connected noy — game crash event pathalei ekhane dekhabe (SDK guide-e crash event ache).',
            style: t(13, FontWeight.w700, const Color(0xFFFFC94D))),
      ])),
    ]);
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.values});
  final List<int> values;
  @override
  Widget build(BuildContext context) {
    final mx = max(1, values.fold(0, max));
    return SizedBox(height: 90, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (final v in values)
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2),
            child: AnimatedContainer(duration: const Duration(milliseconds: 600),
                height: 8 + 78 * v / mx,
                decoration: BoxDecoration(color: const Color(0xFF46D26E), borderRadius: BorderRadius.circular(4))))),
    ]));
  }
}

class _NotifyMini extends StatefulWidget {
  const _NotifyMini({required this.row});
  final GameRow row;
  @override
  State<_NotifyMini> createState() => _NotifyMiniState();
}

class _NotifyMiniState extends State<_NotifyMini> {
  final _c = TextEditingController(text: 'Abar khelen! Apnar score {score}, Level {level}');
  String _msg = '';
  List<Map<String, Object?>> _history = const [];
  @override
  void initState() {
    super.initState();
    _loadHistory();
  }
  Future<void> _loadHistory() async {
    final h = await fetchNotifications(widget.row.info.tag);
    if (mounted) setState(() => _history = h);
  }
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        cardBox(Column(children: [
          TextField(controller: _c, style: t(15), maxLines: 3,
              decoration: const InputDecoration(labelText: 'Notification lekha {score} {level}', labelStyle: TextStyle(color: Colors.white70))),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, height: 52, child: FilledButton(
              onPressed: () async {
                final r = await firestoreCreate('notification_queue',
                    {'app': widget.row.info.tag, 'title': widget.row.info.name, 'body': _c.text, 'message': _c.text, 'target': 'all'});
                setState(() => _msg = '$r\nGo server-e save hoyeche. Phone-e push jete Go server hosting chalu lagbe — APK-te secret rakha jay na. Hosting chalu hole status ekhane sent dekhabe.');
                _loadHistory();
              },
              child: const Text('Sob user-ke pathan (queue)'))),
          if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_msg, style: t(13, FontWeight.w700, const Color(0xFFFFC94D)))),
        ])),
        const SizedBox(height: 12),
        cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pathano notification (real history)', style: t(15, FontWeight.w900)),
          const SizedBox(height: 8),
          if (_history.isEmpty)
            Text('Ekhono notification pathano hoy ni.', style: t(13, FontWeight.w600, Colors.white60)),
          for (final h in _history.take(20))
            Padding(padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text('${h['clientTime'] ?? ''}\n${h['body'] ?? h['message'] ?? ''}\nStatus: ${h['status'] ?? 'queued'}${h['sentCount'] != null ? ' • ${h['sentCount']} phone-e geche' : ''}',
                    style: t(13, FontWeight.w600, Colors.white70))),
        ])),
      ]);
}

class _RemoteMini extends StatefulWidget {
  const _RemoteMini({required this.row});
  final GameRow row;
  @override
  State<_RemoteMini> createState() => _RemoteMiniState();
}

class _RemoteMiniState extends State<_RemoteMini> {
  final _c = TextEditingController(text: '10');
  final _pw = TextEditingController();
  String _msg = 'Remote Config load hocche…';
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await fetchRemoteConfig(widget.row.info);
    if (!mounted) return;
    setState(() {
      if (r.every != null) _c.text = '${r.every}';
      _msg = r.msg;
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        cardBox(Column(children: [
          Row(children: [
            AppLogo(info: widget.row.info, size: 40),
            const SizedBox(width: 10),
            Expanded(child: Text('${widget.row.info.name} Remote Config', style: t(16, FontWeight.w900))),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _c, keyboardType: TextInputType.number, style: t(16),
              decoration: const InputDecoration(labelText: 'Interstitial proti koy level-e', labelStyle: TextStyle(color: Colors.white70))),
          TextField(controller: _pw, obscureText: true, style: t(16),
              decoration: const InputDecoration(labelText: 'Owner Go server password (save korte)', labelStyle: TextStyle(color: Colors.white70))),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, height: 52, child: FilledButton(
              onPressed: _busy ? null : () async {
                final every = int.tryParse(_c.text.trim()) ?? 0;
                if (every < 1 || every > 1000) {
                  setState(() => _msg = '1 theke 1000-er moddhe number din.');
                  return;
                }
                setState(() => _busy = true);
                final p = await SharedPreferences.getInstance();
                final r = await saveRemoteConfig(widget.row.info, every,
                    ownerEmail: p.getString('owner_email') ?? '',
                    ownerPassword: _pw.text);
                if (!mounted) return;
                setState(() { _busy = false; _msg = r; });
              },
              child: Text(_busy ? 'Save hocche…' : 'Save korun'))),
          Padding(padding: const EdgeInsets.only(top: 10), child: Text(_msg, style: t(13, FontWeight.w700, const Color(0xFFFFC94D)))),
        ])),
      ]);
}
