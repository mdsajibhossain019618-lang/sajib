// Prism Pop owner dashboard — clean, premium, built for thousands
// of Play Store users: bottom tabs (Overview / Players / Events),
// search, filters, sorting and pagination everywhere, animated
// count-up cards and charts. Data is live Firebase, clean only
// (install-er porer data; test/pseudo events never show).
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';

export 'data.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const DashboardApp());
}

const _bg = Color(0xFF171038);
const _card = Color(0xFF241B57);
const _accent = Color(0xFF7C5CFF);

class DashboardApp extends StatelessWidget {
  const DashboardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Games Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: _bg,
        colorScheme: const ColorScheme.dark(
          primary: _accent,
          surface: _card,
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xFF1E1650),
          indicatorColor: Color(0xFF3A2B8F),
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      home: const DashboardPage(),
    );
  }
}

String fmtTime(DateTime? t) {
  if (t == null) return '-';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.day}/${t.month} ${two(t.hour)}:${two(t.minute)}';
}

String fmtNum(int v) {
  if (v >= 100000) return '${(v / 100000).toStringAsFixed(1)}L';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
  return '$v';
}

/// Number that counts up smoothly when it changes.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, this.suffix = ''});
  final int value;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        '${fmtNum(v.round())}$suffix',
        style: const TextStyle(
            color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900),
      ),
    );
  }
}

/// Staggered fade + slide entrance for list items.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 350 + min(index, 12) * 45),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  List<GameEvent>? _rawEvents;
  String? _appFilter; // null = sob app ek sathe
  DashboardStats? get _stats => _rawEvents == null
      ? null
      : DashboardStats(_rawEvents!, appFilter: _appFilter);
  bool _hitLimit = false;
  String? _error;
  bool _loading = true;
  DateTime? _updatedAt;
  Timer? _timer;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final result = await fetchEvents();
      if (!mounted) return;
      setState(() {
        _rawEvents = result.events;
        _hitLimit = result.hitLimit;
        _error = null;
        _loading = false;
        _updatedAt = DateTime.now();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Data load hoy ni. Internet check kore refresh din.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2A1B6E), _bg, Color(0xFF0E0930)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            _header(),
            if (stats != null) _appSelector(stats),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Row(children: [
                  const Icon(Icons.cloud_off, color: Color(0xFFFF8A8A), size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(_error!,
                        style: const TextStyle(
                            color: Color(0xFFFF8A8A), fontSize: 13)),
                  ),
                  TextButton(onPressed: _refresh, child: const Text('Retry')),
                ]),
              ),
            Expanded(
              child: _loading && stats == null
                  ? const Center(
                      child: CircularProgressIndicator(color: Colors.white))
                  : stats == null
                      ? const Center(
                          child: Text('Kono data nai',
                              style: TextStyle(color: Colors.white70)))
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 350),
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween(
                                      begin: const Offset(0.04, 0),
                                      end: Offset.zero)
                                  .animate(anim),
                              child: child,
                            ),
                          ),
                          child: KeyedSubtree(
                            key: ValueKey(_tab),
                            child: switch (_tab) {
                              0 => _OverviewTab(
                                  stats: stats,
                                  hitLimit: _hitLimit,
                                  onRefresh: _refresh),
                              1 => _AppsTab(
                                  stats: stats,
                                  onSelect: (app) =>
                                      setState(() { _appFilter = app; _tab = 0; })),
                              2 => _PlayersTab(stats: stats),
                              3 => _NotifyTab(stats: stats),
                              _ => _EventsTab(stats: stats),
                            },
                          ),
                        ),
            ),
          ]),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined, color: Colors.white70),
              selectedIcon: Icon(Icons.dashboard, color: Colors.white),
              label: 'Overview'),
          NavigationDestination(
              icon: Icon(Icons.apps_outlined, color: Colors.white70),
              selectedIcon: Icon(Icons.apps, color: Colors.white),
              label: 'Apps'),
          NavigationDestination(
              icon: Icon(Icons.people_outline, color: Colors.white70),
              selectedIcon: Icon(Icons.people, color: Colors.white),
              label: 'Players'),
          NavigationDestination(
              icon: Icon(Icons.notifications_outlined, color: Colors.white70),
              selectedIcon: Icon(Icons.notifications, color: Colors.white),
              label: 'Notify'),
          NavigationDestination(
              icon: Icon(Icons.timeline_outlined, color: Colors.white70),
              selectedIcon: Icon(Icons.timeline, color: Colors.white),
              label: 'Events'),
        ],
      ),
    );
  }

  Widget _appSelector(DashboardStats stats) {
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
        children: [
          _appChip(null, 'Sob App', null, stats.totalPlayers),
          for (final app in stats.apps)
            _appChip(app, appLabelOf(app), appInfoOf(app)?.logo,
                stats.playersOf(app)),
        ],
      ),
    );
  }

  Widget _appChip(String? app, String label, String? logo, int players) {
    final selected = _appFilter == app;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        avatar: logo == null
            ? const Icon(Icons.sports_esports, size: 18, color: Colors.white)
            : ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(logo, width: 24, height: 24)),
        label: Text('$label ($players)'),
        selected: selected,
        onSelected: (_) => setState(() => _appFilter = app),
        labelStyle: TextStyle(
            color: selected ? Colors.white : Colors.white70,
            fontWeight: FontWeight.w800),
        selectedColor: const Color(0xFF22C55E),
        backgroundColor: Colors.white.withOpacity(0.08),
        side: BorderSide.none,
        showCheckmark: false,
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(
                colors: [Color(0xFFFF5C5C), Color(0xFFAA64FF)]),
          ),
          child: const Icon(Icons.sports_esports, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('My Games Dashboard',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w900)),
              Row(children: [
                _PulsingDot(ok: _error == null),
                const SizedBox(width: 6),
                Text(
                  _updatedAt == null
                      ? 'Live Firebase data'
                      : 'Live - updated ${fmtTime(_updatedAt)}',
                  style:
                      const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ]),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.refresh, color: Colors.white),
          onPressed: _refresh,
        ),
      ]),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.ok});
  final bool ok;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.ok ? const Color(0xFF46D26E) : const Color(0xFFFF5C5C);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: color.withOpacity(0.45 + 0.55 * _c.value),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: color.withOpacity(0.5 * _c.value), blurRadius: 7)
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Overview
// ---------------------------------------------------------------------
class _OverviewTab extends StatelessWidget {
  const _OverviewTab(
      {required this.stats, required this.hitLimit, required this.onRefresh});
  final DashboardStats stats;
  final bool hitLimit;
  final Future<void> Function() onRefresh;

  Widget _kpi(String label, int value, Color color, IconData icon, int i,
      {String suffix = ''}) {
    return FadeSlideIn(
      index: i,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.withOpacity(0.9), color.withOpacity(0.5)],
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: color.withOpacity(0.35),
                blurRadius: 14,
                offset: const Offset(0, 6))
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(height: 8),
            CountUp(value, suffix: suffix),
            Text(label,
                style: TextStyle(
                    color: Colors.white.withOpacity(0.92), fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, int i) => FadeSlideIn(
        index: i,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
          child: Text(title,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800)),
        ),
      );

  Widget _panel(Widget child, int i) => FadeSlideIn(
        index: i,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.07),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
          ),
          child: child,
        ),
      );

  Widget _bar(String label, int value, int total, Color color) {
    final frac = total == 0 ? 0.0 : value / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: Colors.white, fontSize: 13))),
          Text(fmtNum(value),
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: frac),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: 8,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final versions = s.playersByVersion.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.4,
            children: [
              _kpi('Ekhon khelche (5 min)', s.activeNow,
                  const Color(0xFF2FA84F), Icons.play_circle_fill, 0),
              _kpi('Aj kheleche', s.playersToday, const Color(0xFF1E88E5),
                  Icons.today, 1),
              _kpi('Mot player (install)', s.totalPlayers,
                  const Color(0xFF8E44AD), Icons.people, 2),
              _kpi('Aj notun install', s.newPlayersToday,
                  const Color(0xFFE91E8C), Icons.phone_android, 3),
              _kpi('Mot game session', s.sessions, const Color(0xFFF39C12),
                  Icons.sports_esports, 4),
              _kpi('Ajker session', s.sessionsToday, const Color(0xFF00A8A8),
                  Icons.bolt, 5),
              _kpi('Mot ad view', s.totalAdViews, const Color(0xFFE74C3C),
                  Icons.ads_click, 6),
              _kpi('Best score (L${s.bestLevel})', s.bestScore,
                  const Color(0xFF6C4CF1), Icons.emoji_events, 7),
            ],
          ),
          _section('App onujayi (sob app ek dashboard-e)', 8),
          _panel(
            Column(children: [
              for (final entry in s.perApp.entries) ...[
                Row(children: [
                  if (appInfoOf(entry.key) != null)
                    ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(appInfoOf(entry.key)!.logo,
                            width: 34, height: 34))
                  else
                    const Icon(Icons.sports_esports, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(appLabelOf(entry.key),
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900)),
                  ),
                  Text('${entry.value.players} player',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800)),
                ]),
                _infoRow('Session / Ad view / Best score',
                    '${entry.value.sessions} / ${entry.value.adViews} / ${entry.value.bestScore}'),
                const Divider(color: Colors.white12, height: 18),
              ],
              if (s.perApp.isEmpty)
                const Text('Data nai',
                    style: TextStyle(color: Colors.white54)),
            ]),
            9,
          ),
          _section('Ad view breakdown', 8),
          _panel(
            Column(children: [
              _bar('Banner', s.adViews('ad_banner'), s.totalAdViews,
                  const Color(0xFF32AAFF)),
              _bar('Interstitial (10 level por por)',
                  s.adViews('ad_interstitial'), s.totalAdViews,
                  const Color(0xFFFFAA28)),
              _bar('Rewarded', s.adViews('ad_rewarded'), s.totalAdViews,
                  const Color(0xFFFF5CA8)),
              const Divider(color: Colors.white12, height: 22),
              _infoRow('Player proti ad view',
                  s.adsPerPlayer.toStringAsFixed(1)),
              _infoRow('Mot khelar somoy',
                  '${(s.totalPlaySeconds / 60).toStringAsFixed(1)} min'),
              _infoRow('Gore ek game',
                  '${s.avgGameSeconds.toStringAsFixed(0)} sec'),
              _infoRow('Clean event (install er pore)', '${s.events.length}'),
              if (hitLimit)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Shesh $kEventLimit event dekhano hocche (hajar user er jonno fast rakha). Purono data Firebase-e ache.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
            ]),
            9,
          ),
          _section('Shesh 14 diner session', 10),
          _panel(_Chart(stats: s), 11),
          _section('App version onujayi player', 12),
          _panel(
            Column(children: [
              for (final v in versions)
                _bar('v${v.key}', v.value, s.totalPlayers, _accent),
              if (versions.isEmpty)
                const Text('Data nai',
                    style: TextStyle(color: Colors.white54)),
            ]),
            13,
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(
            child: Text(label,
                style: const TextStyle(color: Colors.white70, fontSize: 13))),
        Text(value,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart({required this.stats});
  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final days = stats.last14Days;
    final maxSessions = days.map((d) => d.sessions).fold(1, max);
    return SizedBox(
      height: 132,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < days.length; i++)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('${days[i].sessions}',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 10)),
                  const SizedBox(height: 4),
                  TweenAnimationBuilder<double>(
                    tween: Tween(
                        begin: 0,
                        end: 72 * days[i].sessions / maxSessions + 3),
                    duration: Duration(milliseconds: 600 + i * 50),
                    curve: Curves.easeOutCubic,
                    builder: (context, h, _) => Container(
                      width: 12,
                      height: h,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF32AAFF), Color(0xFFAA64FF)],
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('${days[i].day.day}/${days[i].day.month}',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 9)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Players: search + filters + sort + pagination (hajar user-ready)
// ---------------------------------------------------------------------
class _PlayersTab extends StatefulWidget {
  const _PlayersTab({required this.stats});
  final DashboardStats stats;

  @override
  State<_PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends State<_PlayersTab> {
  static const _pageSize = 20;
  String _query = '';
  String? _version;
  int? _activeDays;
  PlayerSort _sort = PlayerSort.recent;
  int _shown = _pageSize;

  void _resetPage() => _shown = _pageSize;

  @override
  Widget build(BuildContext context) {
    final all = widget.stats.players;
    final filtered = filterPlayers(
      all,
      query: _query,
      appVersion: _version,
      activeDays: _activeDays,
      sort: _sort,
    );
    final page = filtered.take(_shown).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: TextField(
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Player khujun (ID / phone / version)',
            hintStyle: const TextStyle(color: Colors.white38),
            prefixIcon: const Icon(Icons.search, color: Colors.white54),
            filled: true,
            fillColor: Colors.white.withOpacity(0.07),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
          onChanged: (v) => setState(() {
            _query = v;
            _resetPage();
          }),
        ),
      ),
      SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          children: [
            _chip('Sobai', _activeDays == null,
                () => setState(() { _activeDays = null; _resetPage(); })),
            _chip('Aj active', _activeDays == 1,
                () => setState(() { _activeDays = 1; _resetPage(); })),
            _chip('7 dine active', _activeDays == 7,
                () => setState(() { _activeDays = 7; _resetPage(); })),
            _chip('30 dine active', _activeDays == 30,
                () => setState(() { _activeDays = 30; _resetPage(); })),
            const SizedBox(width: 8),
            for (final v in widget.stats.appVersions)
              _chip('v$v', _version == v,
                  () => setState(() {
                        _version = _version == v ? null : v;
                        _resetPage();
                      })),
            PopupMenuButton<PlayerSort>(
              initialValue: _sort,
              onSelected: (v) => setState(() { _sort = v; _resetPage(); }),
              itemBuilder: (context) => const [
                PopupMenuItem(
                    value: PlayerSort.recent, child: Text('Shesh khela age')),
                PopupMenuItem(
                    value: PlayerSort.bestScore, child: Text('Best score')),
                PopupMenuItem(
                    value: PlayerSort.sessions, child: Text('Beshi session')),
                PopupMenuItem(
                    value: PlayerSort.adViews, child: Text('Beshi ad view')),
                PopupMenuItem(
                    value: PlayerSort.newestInstall,
                    child: Text('Notun install age')),
              ],
              child: Chip(
                avatar: const Icon(Icons.sort, size: 16, color: Colors.white),
                label: const Text('Sort',
                    style: TextStyle(color: Colors.white)),
                backgroundColor: Colors.white.withOpacity(0.10),
                side: BorderSide.none,
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
        child: Row(children: [
          Text(
            '${filtered.length} jon player'
            '${filtered.length != all.length ? ' (mot ${all.length})' : ''}'
            ' - dekhano hocche ${page.length}',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ]),
      ),
      Expanded(
        child: filtered.isEmpty
            ? const Center(
                child: Text('Kono player mile ni',
                    style: TextStyle(color: Colors.white54)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                itemCount: page.length + (page.length < filtered.length ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == page.length) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: OutlinedButton(
                        onPressed: () =>
                            setState(() => _shown += _pageSize),
                        child: Text(
                            'Aro dekhao (${filtered.length - page.length} baki)'),
                      ),
                    );
                  }
                  return FadeSlideIn(
                    index: i % _pageSize,
                    child: _PlayerTile(
                      player: page[i],
                      now: widget.stats.now,
                      onTap: () => _showPlayer(context, page[i]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        labelStyle: TextStyle(
            color: selected ? Colors.white : Colors.white70,
            fontWeight: FontWeight.w700),
        selectedColor: _accent,
        backgroundColor: Colors.white.withOpacity(0.08),
        side: BorderSide.none,
        showCheckmark: false,
      ),
    );
  }

  void _showPlayer(BuildContext context, PlayerRow p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF21165A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => _PlayerDetail(player: p),
    );
  }
}

class _PlayerTile extends StatelessWidget {
  const _PlayerTile(
      {required this.player, required this.now, required this.onTap});
  final PlayerRow player;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final active = p.activeWithin(const Duration(minutes: 5), now);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.07)),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Stack(children: [
          if (appInfoOf(p.app) != null)
            ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(appInfoOf(p.app)!.logo,
                    width: 44, height: 44))
          else
            CircleAvatar(
              backgroundColor: _accent.withOpacity(0.35),
              child: const Icon(Icons.person, color: Colors.white),
            ),
          if (active)
            const Positioned(
              right: 0,
              bottom: 0,
              child: CircleAvatar(
                  radius: 5, backgroundColor: Color(0xFF46D26E)),
            ),
        ]),
        title: Text('${p.appLabel} - Player ${p.shortId}',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
        subtitle: Text(
          'v${p.appVersion} - Session ${p.sessions} - Best ${p.bestScore} (L${p.bestLevel}) - Ad ${p.adViews}\n'
          'Install: ${fmtTime(p.firstSeen)} - Shesh: ${fmtTime(p.lastSeen)}',
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
        trailing:
            const Icon(Icons.chevron_right, color: Colors.white38),
      ),
    );
  }
}

class _PlayerDetail extends StatefulWidget {
  const _PlayerDetail({required this.player});
  final PlayerRow player;

  @override
  State<_PlayerDetail> createState() => _PlayerDetailState();
}

class _PlayerDetailState extends State<_PlayerDetail> {
  int _shown = 30;

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final events = p.events.take(_shown).toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 14),
          Text('Player ${p.shortId}',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(
            'Install: ${fmtTime(p.firstSeen)} - Shesh khela: ${fmtTime(p.lastSeen)}\n'
            '${p.appLabel} v${p.appVersion} - ${p.osVersion}',
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _statChip(Icons.sports_esports, '${p.sessions} session'),
            _statChip(Icons.emoji_events, 'Best ${p.bestScore} (L${p.bestLevel})'),
            _statChip(Icons.ads_click, '${p.adViews} ad view'),
            _statChip(Icons.timer,
                '${(p.playSeconds / 60).toStringAsFixed(1)} min kheleche'),
          ]),
          const Padding(
            padding: EdgeInsets.fromLTRB(0, 20, 0, 8),
            child: Text('Ei player er activity',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
          ),
          for (final e in events) _EventTile(event: e),
          if (events.length < p.events.length)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: OutlinedButton(
                onPressed: () => setState(() => _shown += 30),
                child: Text('Aro dekhao (${p.events.length - events.length} baki)'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statChip(IconData icon, String label) {
    return Chip(
      avatar: Icon(icon, size: 16, color: Colors.white),
      label: Text(label, style: const TextStyle(color: Colors.white)),
      backgroundColor: Colors.white.withOpacity(0.10),
      side: BorderSide.none,
    );
  }
}

// ---------------------------------------------------------------------
// Events: type filter + search + pagination
// ---------------------------------------------------------------------
class _EventsTab extends StatefulWidget {
  const _EventsTab({required this.stats});
  final DashboardStats stats;

  @override
  State<_EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends State<_EventsTab> {
  static const _pageSize = 50;
  String? _type;
  String _query = '';
  int _shown = _pageSize;

  static const _types = <String?, String>{
    null: 'Sob event',
    'install': 'Install',
    'app_open': 'App open',
    'game_start': 'Game start',
    'game_end': 'Game end',
    'level_up': 'Level up',
    'ad_banner': 'Banner ad',
    'ad_interstitial': 'Interstitial ad',
    'ad_rewarded': 'Rewarded ad',
    'spin_win': 'Spin win',
  };

  @override
  Widget build(BuildContext context) {
    final filtered = widget.stats.events.where((e) {
      if (_type != null && e.type != _type) return false;
      if (_query.isNotEmpty &&
          !e.deviceId.toLowerCase().contains(_query.toLowerCase()) &&
          !e.appLabel.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
    final page = filtered.take(_shown).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: TextField(
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Player ID diye khujun',
            hintStyle: const TextStyle(color: Colors.white38),
            prefixIcon: const Icon(Icons.search, color: Colors.white54),
            filled: true,
            fillColor: Colors.white.withOpacity(0.07),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
          onChanged: (v) => setState(() {
            _query = v;
            _shown = _pageSize;
          }),
        ),
      ),
      SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          children: [
            for (final entry in _types.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(entry.value),
                  selected: _type == entry.key,
                  onSelected: (_) => setState(() {
                    _type = entry.key;
                    _shown = _pageSize;
                  }),
                  labelStyle: TextStyle(
                      color: _type == entry.key
                          ? Colors.white
                          : Colors.white70,
                      fontWeight: FontWeight.w700),
                  selectedColor: _accent,
                  backgroundColor: Colors.white.withOpacity(0.08),
                  side: BorderSide.none,
                  showCheckmark: false,
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '${filtered.length} event - dekhano hocche ${page.length}',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ),
      ),
      Expanded(
        child: filtered.isEmpty
            ? const Center(
                child: Text('Kono event mile ni',
                    style: TextStyle(color: Colors.white54)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                itemCount: page.length + (page.length < filtered.length ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == page.length) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: OutlinedButton(
                        onPressed: () => setState(() => _shown += _pageSize),
                        child: Text(
                            'Aro dekhao (${filtered.length - page.length} baki)'),
                      ),
                    );
                  }
                  return FadeSlideIn(
                      index: i % 20, child: _EventTile(event: page[i]));
                },
              ),
      ),
    ]);
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event});
  final GameEvent event;

  (IconData, Color, String) get _meta => switch (event.type) {
        'install' => (Icons.download_done, const Color(0xFF46D26E), 'Install'),
        'app_open' => (Icons.open_in_new, const Color(0xFF32AAFF), 'App open'),
        'game_start' =>
          (Icons.play_arrow, const Color(0xFF2AD4C4), 'Game start'),
        'game_end' => (Icons.flag, const Color(0xFFFFAA28), 'Game end'),
        'level_up' =>
          (Icons.trending_up, const Color(0xFFFFDC3C), 'Level up'),
        'ad_banner' => (Icons.ads_click, const Color(0xFF32AAFF), 'Banner ad'),
        'ad_interstitial' =>
          (Icons.fullscreen, const Color(0xFFFFAA28), 'Interstitial ad'),
        'ad_rewarded' =>
          (Icons.card_giftcard, const Color(0xFFFF5CA8), 'Rewarded ad'),
        'spin_win' => (Icons.casino, const Color(0xFFAA64FF), 'Spin win'),
        _ => (Icons.circle, Colors.white54, event.type),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = _meta;
    final extra = [
      if (event.score != null) 'score ${event.score}',
      if (event.level != null) 'level ${event.level}',
      if (event.seconds != null) '${event.seconds}s',
    ].join(' - ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        CircleAvatar(
          radius: 17,
          backgroundColor: color.withOpacity(0.22),
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$label - ${event.appLabel} - ${event.shortId}',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
              if (extra.isNotEmpty)
                Text(extra,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          ),
        ),
        Text(fmtTime(event.time),
            style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Apps: all 52 logo+name, players after install, More Games add-new
// ---------------------------------------------------------------------
class _AppsTab extends StatefulWidget {
  const _AppsTab({required this.stats, required this.onSelect});
  final DashboardStats stats;
  final void Function(String?) onSelect;
  @override
  State<_AppsTab> createState() => _AppsTabState();
}

class _AppsTabState extends State<_AppsTab> {
  String _q = '';
  final _name = TextEditingController();
  final _pkg = TextEditingController();
  String _status = '';

  @override
  Widget build(BuildContext context) {
    final apps = kAppCatalog
        .where((a) => a.name.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
      const Text('Sob app (52) - logo + nam',
          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Text('Install kore app khullei player/data ekhane asbe. Data na thakle 0 dekhabe.',
            style: TextStyle(color: Colors.white60, fontSize: 12)),
      ),
      TextField(
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(hintText: 'App khujun',
            hintStyle: TextStyle(color: Colors.white38),
            prefixIcon: Icon(Icons.search, color: Colors.white54)),
        onChanged: (v) => setState(() => _q = v),
      ),
      const SizedBox(height: 12),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10,
            childAspectRatio: 0.82),
        itemCount: apps.length,
        itemBuilder: (context, i) {
          final a = apps[i];
          final players = widget.stats.playersOf(a.tag);
          return InkWell(
            onTap: () => widget.onSelect(a.tag),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.07),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: players > 0
                        ? const Color(0xFF46D26E)
                        : Colors.white12),
              ),
              child: Column(children: [
                ClipRRect(borderRadius: BorderRadius.circular(16),
                    child: Image.asset(a.logo, width: 64, height: 64)),
                const SizedBox(height: 6),
                Text(a.name, textAlign: TextAlign.center, maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white,
                        fontWeight: FontWeight.w800, fontSize: 12)),
                Text('$players player',
                    style: TextStyle(
                        color: players > 0
                            ? const Color(0xFF46D26E) : Colors.white54,
                        fontSize: 11, fontWeight: FontWeight.w700)),
              ]),
            ),
          );
        },
      ),
      const SizedBox(height: 22),
      const Text('More Games-e notun app add',
          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
      const Text('Publish hole ekhan theke add korle sob app-er More Games-e auto asbe (remote list).',
          style: TextStyle(color: Colors.white60, fontSize: 12)),
      TextField(controller: _name, style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(labelText: 'App er nam',
              labelStyle: TextStyle(color: Colors.white60))),
      TextField(controller: _pkg, style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(labelText: 'Package (com.sajib....)',
              labelStyle: TextStyle(color: Colors.white60))),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: () async {
          if (_name.text.trim().isEmpty || _pkg.text.trim().isEmpty) return;
          final r = await firestoreCreate('more_games', {
            'name': _name.text.trim(),
            'packageId': _pkg.text.trim(),
            'playStoreUrl':
                'https://play.google.com/store/apps/details?id=${_pkg.text.trim()}',
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          });
          if (mounted) setState(() => _status = r);
        },
        child: const Text('More Games-e add korun'),
      ),
      if (_status.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 8),
            child: Text(_status, style: const TextStyle(color: Colors.amber))),
    ]);
  }
}

// ---------------------------------------------------------------------
// Notify: select/all players, score/level template, queue push
// ---------------------------------------------------------------------
class _NotifyTab extends StatefulWidget {
  const _NotifyTab({required this.stats});
  final DashboardStats stats;
  @override
  State<_NotifyTab> createState() => _NotifyTabState();
}

class _NotifyTabState extends State<_NotifyTab> {
  final _selected = <String>{};
  bool _all = false;
  final _title = TextEditingController(text: '{game} - abar khelen!');
  final _body = TextEditingController(
      text: 'Apnar score {score}, Level {level}! Abar khelen, notun record korun!');
  String _status = '';

  @override
  Widget build(BuildContext context) {
    final players = widget.stats.players;
    final targets = _all
        ? players
        : players.where((p) => _selected.contains('${p.app}|${p.deviceId}')).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
      const Text('Notification pathan',
          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
      SwitchListTile(
        value: _all,
        onChanged: (v) => setState(() => _all = v),
        title: Text('Sob user (${players.length} jon)',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      ),
      if (!_all)
        for (final p in players.take(50))
          CheckboxListTile(
            value: _selected.contains('${p.app}|${p.deviceId}'),
            onChanged: (v) => setState(() => v == true
                ? _selected.add('${p.app}|${p.deviceId}')
                : _selected.remove('${p.app}|${p.deviceId}')),
            secondary: appInfoOf(p.app) == null
                ? null
                : ClipRRect(borderRadius: BorderRadius.circular(8),
                    child: Image.asset(appInfoOf(p.app)!.logo, width: 36, height: 36)),
            title: Text('${p.appLabel} - Player ${p.shortId}',
                style: const TextStyle(color: Colors.white)),
            subtitle: Text('Score ${p.bestScore} - Level ${p.bestLevel}',
                style: const TextStyle(color: Colors.white60)),
          ),
      TextField(controller: _title, style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(labelText: 'Title ({game} {score} {level} {name})',
              labelStyle: TextStyle(color: Colors.white60)),
          onChanged: (_) => setState(() {})),
      TextField(controller: _body, maxLines: 3, style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(labelText: 'Message',
              labelStyle: TextStyle(color: Colors.white60)),
          onChanged: (_) => setState(() {})),
      if (targets.isNotEmpty)
        Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Phone-e emon dekhabe:',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
            Text(renderTemplate(_title.text, targets.first),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            Text(renderTemplate(_body.text, targets.first),
                style: const TextStyle(color: Colors.white70)),
          ]),
        ),
      FilledButton(
        onPressed: targets.isEmpty
            ? null
            : () async {
                var ok = 0; var last = '';
                for (final p in targets) {
                  last = await firestoreCreate('notification_queue', {
                    'app': p.app,
                    'deviceId': p.deviceId,
                    'title': renderTemplate(_title.text, p),
                    'body': renderTemplate(_body.text, p),
                    'score': p.bestScore,
                    'level': p.bestLevel,
                    'status': 'queued',
                    'createdAt': DateTime.now().toUtc().toIso8601String(),
                  });
                  if (last.contains('save')) ok++;
                }
                if (mounted) {
                  setState(() => _status =
                      '$ok/${targets.length} jon-er jonno queue hoyeche. $last Push delivery-r jonno FCM backend/Cloud Function lagbe.');
                }
              },
        child: Text('Pathan (${targets.length} jon)'),
      ),
      if (_status.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 10),
            child: Text(_status, style: const TextStyle(color: Colors.amber))),
    ]);
  }
}
