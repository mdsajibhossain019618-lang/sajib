// Hot Air Balloon Pop UI: splash, home, how-to, level select,
// more-games, sky board, win/lose/pause popups. Dawn-sky theme:
// peach-to-azure gradient, drifting clouds, rolling hills, glossy
// striped balloons (each colour also has its own symbol, so the
// game stays playable for colour-blind players).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'balloon.dart';
import 'backend.dart';
import 'more_games.dart';

const _ink = Color(0xFF123A5C);
const _sky = Color(0xFF2E9BE6);
const _peach = Color(0xFFFF9E64);
const _coral = Color(0xFFFF5C7A);
const _cream = Color(0xFFFFF8EC);
const _gold = Color(0xFFFFC94D);

const _balloonColors = <Color>[
  Color(0xFFFF5252), // red
  Color(0xFF3D9BFF), // blue
  Color(0xFF2ED573), // green
  Color(0xFF9B6BFF), // purple
  Color(0xFFFF9F2E), // orange
  Color(0xFFFF6BCB), // pink
];
const _balloonIcons = <IconData>[
  Icons.favorite,
  Icons.water_drop,
  Icons.eco,
  Icons.star,
  Icons.wb_sunny,
  Icons.local_florist,
];

enum _Screen { splash, home, howTo, levels, moreGames, playing }

class _Balloon {
  _Balloon(this.id, this.color, this.x, this.y, this.speed, this.phase,
      this.size);
  final int id;
  final int color;
  double x; // 0..1 across the sky
  double y; // 0 = bottom, 1 = top (fraction of sky height)
  final double speed;
  final double phase;
  final double size;
}

class _Particle {
  _Particle(this.x, this.y, this.vx, this.vy, this.color, this.life);
  double x, y, vx, vy, life;
  final Color color;
}

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  bool _musicOn = true;
  bool _soundOn = true;
  bool _inForeground = true;
  bool _musicReady = false;
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  late final AnimationController _pulseAnim;
  late final AnimationController _popAnim;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  int _coins = 0;
  int _best = 0;
  int _unlocked = 1;
  Map<int, int> _stars = {};
  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  // --- current level state ---
  int _level = 1;
  LevelSpec _spec = LevelSpec.forLevel(1);
  final List<_Balloon> _balloons = [];
  final List<_Particle> _particles = [];
  final Random _rng = Random();
  int _nextId = 0;
  int _popped = 0;
  int _score = 0;
  int _combo = 0;
  double _comboTimer = 0;
  double _timeLeft = 40;
  double _spawnTimer = 0;
  double _idleTimer = 0;
  double _slowTimer = 0;
  double _shake = 0;
  bool _paused = false;
  bool _ended = false;
  bool _won = false;
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  String _toast = '';
  double _toastTimer = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat(reverse: true);
    _popAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 320));
    _ticker = createTicker(_onTick)..start();
    _loadPrefs();
    _startMusic();
    Timer(const Duration(milliseconds: 2200), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
      }
    });
    Backend.instance.log('app_open');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _pulseAnim.dispose();
    _popAnim.dispose();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    if (fg == _inForeground) return;
    _inForeground = fg;
    if (!fg) {
      // Background: music + sfx stop, clock pauses (ticker checks fg).
      _music.pause().catchError((_) {});
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
      }
    } else if (_musicOn && _musicReady) {
      _music.play().catchError((_) {});
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      if (!mounted) return;
      setState(() {
        _musicOn = prefs.getBool('music_on') ?? true;
        _soundOn = prefs.getBool('sound_on') ?? true;
        _coins = prefs.getInt('coins') ?? 0;
        _best = prefs.getInt('best_score') ?? 0;
        _unlocked = prefs.getInt('unlocked') ?? 1;
        final raw = prefs.getString('stars');
        if (raw != null) {
          final m = jsonDecode(raw) as Map<String, dynamic>;
          _stars = {
            for (final e in m.entries) int.parse(e.key): e.value as int
          };
        }
      });
      if (_musicOn && _musicReady && _inForeground) {
        _music.play().catchError((_) {});
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = _prefs ?? await SharedPreferences.getInstance();
      _prefs = p;
      await p.setBool('music_on', _musicOn);
      await p.setBool('sound_on', _soundOn);
      await p.setInt('coins', _coins);
      await p.setInt('best_score', _best);
      await p.setInt('unlocked', _unlocked);
      await p.setString('stars',
          jsonEncode({for (final e in _stars.entries) '${e.key}': e.value}));
    } catch (_) {}
  }

  Future<void> _startMusic() async {
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.5);
      _musicReady = true;
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  void _sfx(String name) {
    if (!_soundOn || !_inForeground) return;
    final player = _sfxPool[_sfxNext++ % _sfxPool.length];
    () async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.play();
      } catch (_) {}
    }();
  }

  void _toggleMusic() {
    setState(() => _musicOn = !_musicOn);
    if (_musicOn && _musicReady && _inForeground) {
      _music.play().catchError((_) {});
    } else {
      _music.pause().catchError((_) {});
    }
    _save();
    _sfx('click');
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    _save();
    _sfx('click');
  }

  // ---------------- gameplay ----------------

  void _startLevel(int level) {
    _level = level;
    _spec = LevelSpec.forLevel(level);
    _balloons.clear();
    _particles.clear();
    _popped = 0;
    _score = 0;
    _combo = 0;
    _comboTimer = 0;
    _timeLeft = _spec.seconds.toDouble();
    _spawnTimer = 0;
    _idleTimer = 0;
    _slowTimer = 0;
    _paused = false;
    _ended = false;
    _won = false;
    _secondChanceUsed = false;
    _toast = '';
    // A few balloons already in the sky so play starts instantly.
    for (var i = 0; i < 4; i++) {
      _spawn(y: 0.05 + i * 0.16);
    }
    setState(() => _screen = _Screen.playing);
    Backend.instance.log('level_start', {'level': level});
  }

  void _spawn({double y = -0.12}) {
    final color = pickSpawnColor(_spec, _rng);
    _balloons.add(_Balloon(
      _nextId++,
      color,
      0.08 + _rng.nextDouble() * 0.84,
      y,
      0.085 + _rng.nextDouble() * 0.045,
      _rng.nextDouble() * pi * 2,
      62 + _rng.nextDouble() * 26,
    ));
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (!_inForeground || _screen != _Screen.playing || _paused || _ended) {
      return;
    }
    final step = min(dt, 0.05);
    _spawnTimer -= step;
    if (_spawnTimer <= 0 && _balloons.length < 14) {
      _spawn();
      _spawnTimer = _spec.spawnEvery;
    }
    final slow = _slowTimer > 0 ? 0.45 : 1.0;
    if (_slowTimer > 0) _slowTimer -= step;
    for (final b in _balloons) {
      b.y += b.speed * _spec.speed * slow * step;
    }
    _balloons.removeWhere((b) => b.y > 1.15);
    for (final p in _particles) {
      p.life -= step * 1.6;
      p.x += p.vx * step;
      p.y += p.vy * step;
      p.vy -= step * 0.35;
    }
    _particles.removeWhere((p) => p.life <= 0);
    if (_comboTimer > 0) {
      _comboTimer -= step;
      if (_comboTimer <= 0) _combo = 0;
    }
    _idleTimer += step;
    if (_shake > 0) _shake = max(0, _shake - step * 3);
    if (_toastTimer > 0) {
      _toastTimer -= step;
      if (_toastTimer <= 0) _toast = '';
    }
    _timeLeft -= step;
    if (_timeLeft <= 0) {
      _timeLeft = 0;
      _finish(false);
    }
    if (mounted) setState(() {});
  }

  void _burst(_Balloon b, Color color) {
    for (var i = 0; i < 14; i++) {
      final a = _rng.nextDouble() * pi * 2;
      final v = 0.12 + _rng.nextDouble() * 0.25;
      _particles.add(_Particle(b.x, b.y, cos(a) * v, sin(a) * v + 0.08,
          color, 0.7 + _rng.nextDouble() * 0.5));
    }
  }

  void _showToast(String text) {
    _toast = text;
    _toastTimer = 1.6;
  }

  void _popBalloon(_Balloon b) {
    if (_paused || _ended || _adBusy) return;
    _balloons.remove(b);
    _idleTimer = 0;
    if (b.color == kStorm) {
      _combo = 0;
      _timeLeft = max(0, _timeLeft - 5);
      _shake = 1;
      _burst(b, const Color(0xFF455A6B));
      _sfx('wrong');
      _showToast('Storm balloon! -5s');
    } else if (b.color == kGolden) {
      _score += popScore(b.color, _combo, _spec.targetColor);
      _timeLeft += 3;
      _burst(b, _gold);
      _sfx('coin');
      _showToast('Golden! +50  +3s');
    } else if (b.color == _spec.targetColor) {
      _combo++;
      _comboTimer = 2.5;
      _popped++;
      _score += popScore(b.color, _combo, _spec.targetColor);
      _burst(b, _balloonColors[b.color]);
      _sfx('pop');
      if (_combo >= 3) _showToast('Combo x$_combo!');
      if (_popped >= _spec.target) {
        _finish(true);
        return;
      }
    } else {
      _combo = 0;
      _score += popScore(b.color, 0, _spec.targetColor);
      _burst(b, _balloonColors[b.color]);
      _sfx('snap');
    }
    if (mounted) setState(() {});
  }

  void _finish(bool won) {
    if (_ended) return;
    _ended = true;
    _won = won;
    if (won) {
      final stars = starsForWin(_timeLeft.ceil(), _spec.seconds);
      _coins += coinsForWin(_level, stars);
      if ((_stars[_level] ?? 0) < stars) _stars[_level] = stars;
      if (_unlocked < _level + 1) _unlocked = _level + 1;
      _sfx('win');
      Future.delayed(const Duration(milliseconds: 350), () => _sfx('coin'));
      Backend.instance
          .log('level_win', {'level': _level, 'score': _score, 'stars': stars});
    } else {
      _sfx('lose');
      Backend.instance.log('level_lose', {'level': _level, 'score': _score});
    }
    if (_score > _best) _best = _score;
    _save();
    _popAnim.forward(from: 0);
    if (mounted) setState(() {});
  }

  void _nextLevel() {
    final next = _level + 1;
    if (next % 10 == 0) {
      // Interstitial every 10 levels, then straight into the level.
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  void _rewarded(VoidCallback onReward, String what) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('rewarded', {'what': what, 'level': _level});
        onReward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _showToast('Ad not ready, try again');
      },
    );
  }

  Future<void> _openMoreGames() async {
    _sfx('click');
    setState(() {
      _screen = _Screen.moreGames;
      _moreGamesLoading = true;
    });
    final cached = await MoreGamesService.instance.cached();
    if (mounted) setState(() => _moreGames = cached);
    final fresh = await MoreGamesService.instance.refresh();
    if (mounted) {
      setState(() {
        _moreGames = fresh;
        _moreGamesLoading = false;
      });
    }
  }

  // ---------------- shared UI ----------------

  Widget _bg({required Widget child}) => Stack(children: [
        const Positioned.fill(child: CustomPaint(painter: _SkyPainter())),
        SafeArea(child: child),
      ]);

  Widget _title(String text, double size) => Text(text,
      textAlign: TextAlign.center,
      style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: _cream,
          letterSpacing: 0.5,
          shadows: const [
            Shadow(color: _coral, blurRadius: 18),
            Shadow(color: Colors.black38, offset: Offset(0, 3), blurRadius: 6),
          ]));

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {List<Color> colors = const [_coral, _peach]}) {
    return AnimatedBuilder(
      animation: _pulseAnim,
      builder: (_, child) =>
          Transform.scale(scale: 1 + _pulseAnim.value * 0.025, child: child),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 34),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors),
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                  color: colors.first.withOpacity(0.55),
                  blurRadius: 22,
                  offset: const Offset(0, 6)),
            ],
            border: Border.all(color: Colors.white54, width: 1.5),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 28),
            const SizedBox(width: 10),
            Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1)),
          ]),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap,
      {bool active = true}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 12 : 16),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(active ? 0.22 : 0.10),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white54),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              color: active ? Colors.white : Colors.white54, size: 22),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 7),
            Text(label,
                style: TextStyle(
                    color: active ? Colors.white : Colors.white54,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
          ],
        ]),
      ),
    );
  }

  Widget _statChip(IconData icon, String label, Color color) => Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: _ink.withOpacity(0.45),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white38),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(width: 6),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900)),
        ]),
      );

  Widget _soundChips() => Row(mainAxisSize: MainAxisSize.min, children: [
        _chip(_musicOn ? Icons.music_note : Icons.music_off, 'Music',
            _toggleMusic,
            active: _musicOn),
        const SizedBox(width: 10),
        _chip(_soundOn ? Icons.volume_up : Icons.volume_off, 'Sound',
            _toggleSound,
            active: _soundOn),
      ]);

  // ---------------- screens ----------------

  Widget _splash() => _bg(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedBuilder(
              animation: _pulseAnim,
              builder: (_, child) => Transform.translate(
                  offset: Offset(0, -10 * _pulseAnim.value), child: child),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: Image.asset('assets/logo.png',
                    width: 190, height: 190, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 26),
            _title('Hot Air\nBalloon Pop', 40),
            const SizedBox(height: 18),
            const SizedBox(
                width: 34,
                height: 34,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 3)),
          ]),
        ),
      );

  Widget _home() => _bg(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              _statChip(Icons.monetization_on, '$_coins', _gold),
              const SizedBox(width: 8),
              _statChip(Icons.emoji_events, '$_best', _peach),
              const Spacer(),
              _chip(Icons.sports_esports, 'More Games', _openMoreGames),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                const SizedBox(height: 18),
                AnimatedBuilder(
                  animation: _pulseAnim,
                  builder: (_, child) => Transform.translate(
                      offset: Offset(0, -8 * _pulseAnim.value), child: child),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(32),
                    child: Image.asset('assets/logo.png',
                        width: 165, height: 165, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(height: 16),
                _title('Hot Air Balloon Pop', 34),
                const SizedBox(height: 6),
                const Text('Pop the right balloons before time runs out!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black38, blurRadius: 6)])),
                const SizedBox(height: 26),
                _bigButton('PLAY  Level $_unlocked', Icons.play_arrow, () {
                  _sfx('select');
                  _startLevel(_unlocked);
                }),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _chip(Icons.grid_view, 'Levels', () {
                    _sfx('click');
                    setState(() => _screen = _Screen.levels);
                  }),
                  const SizedBox(width: 10),
                  _chip(Icons.help_outline, 'How to Play', () {
                    _sfx('click');
                    setState(() => _screen = _Screen.howTo);
                  }),
                ]),
                const SizedBox(height: 16),
                _soundChips(),
                const SizedBox(height: 20),
              ]),
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _howTo() => _bg(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(children: [
              _chip(Icons.arrow_back, 'Back', () {
                _sfx('click');
                setState(() => _screen = _Screen.home);
              }),
              const SizedBox(width: 12),
              _title('How to Play', 26),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.92),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _howRow(Icons.touch_app, _coral,
                          'Tap balloons to pop them as they float up.'),
                      _howRow(Icons.flag, _sky,
                          'Pop the target colour shown at the top — fill the bar before the clock ends.'),
                      _howRow(Icons.bolt, _ink,
                          'Dark storm balloons steal 5 seconds. Do not pop them!'),
                      _howRow(Icons.star, _gold,
                          'Golden balloons give +50 points and +3 seconds.'),
                      _howRow(Icons.local_fire_department, _peach,
                          'Pop target balloons quickly in a row for combo bonus points.'),
                      _howRow(Icons.card_giftcard, const Color(0xFF2ED573),
                          'Watch a short ad for +10s, Slow Sky, or a Second Chance.'),
                    ]),
              ),
            ),
          ),
          _bigButton('PLAY', Icons.play_arrow, () {
            _sfx('select');
            _startLevel(_unlocked);
          }),
          const SizedBox(height: 14),
          const BannerAdBox(),
        ]),
      );

  Widget _howRow(IconData icon, Color color, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: 21,
              backgroundColor: color.withOpacity(0.18),
              child: Icon(icon, color: color, size: 23)),
          const SizedBox(width: 14),
          Expanded(
              child: Text(text,
                  style: const TextStyle(
                      color: _ink, fontSize: 17, fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _levels() => _bg(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(children: [
              _chip(Icons.arrow_back, 'Back', () {
                _sfx('click');
                setState(() => _screen = _Screen.home);
              }),
              const SizedBox(width: 12),
              _title('Levels', 26),
              const Spacer(),
              _statChip(Icons.monetization_on, '$_coins', _gold),
            ]),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.92),
              itemCount: 90,
              itemBuilder: (_, i) {
                final level = i + 1;
                final locked = level > _unlocked;
                final stars = _stars[level] ?? 0;
                return GestureDetector(
                  onTap: locked
                      ? () => _sfx('wrong')
                      : () {
                          _sfx('select');
                          _startLevel(level);
                        },
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: locked
                              ? const [Color(0xFF8FA9BC), Color(0xFF6E8AA0)]
                              : const [_sky, Color(0xFF7A5CFF)]),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white54),
                      boxShadow: const [
                        BoxShadow(
                            color: Colors.black26,
                            blurRadius: 8,
                            offset: Offset(0, 4))
                      ],
                    ),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (locked)
                            const Icon(Icons.lock,
                                color: Colors.white70, size: 26)
                          else
                            Text('$level',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var s = 0; s < 3; s++)
                                  Icon(Icons.star,
                                      size: 15,
                                      color: s < stars
                                          ? _gold
                                          : Colors.white38),
                              ]),
                        ]),
                  ),
                );
              },
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _moreGamesScreen() => _bg(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(children: [
              _chip(Icons.arrow_back, 'Back', () {
                _sfx('click');
                setState(() => _screen = _Screen.home);
              }),
              const SizedBox(width: 12),
              _title('More Games', 26),
              if (_moreGamesLoading) ...[
                const SizedBox(width: 10),
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2)),
              ],
            ]),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.82),
              itemCount: _moreGames.length,
              itemBuilder: (_, i) {
                final game = _moreGames[i];
                return GestureDetector(
                  onTap: () async {
                    _sfx('click');
                    Backend.instance.log('more_game_tap', {'game': game.name});
                    try {
                      await launchUrl(Uri.parse(game.storeUrl),
                          mode: LaunchMode.externalApplication);
                    } catch (_) {}
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.20),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white54),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Column(children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset(game.logoAsset,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                    decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                            colors: game.colors)),
                                    child: Icon(moreGameSymbol(game),
                                        color: Colors.white, size: 44),
                                  )),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(game.name,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              shadows: [
                                Shadow(color: Colors.black38, blurRadius: 4)
                              ])),
                    ]),
                  ),
                );
              },
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  // ---------------- playing ----------------

  Color _colorOf(int c) => c == kStorm
      ? const Color(0xFF37474F)
      : c == kGolden
          ? _gold
          : _balloonColors[c];

  Widget _balloonWidget(_Balloon b, double skyW, double skyH, double t) {
    final sway = sin(t * 1.6 + b.phase) * 10;
    final left = b.x * skyW - b.size / 2 + sway;
    final bottom = b.y * skyH - b.size * 0.62;
    final hintGlow =
        _idleTimer > 5 && b.color == _spec.targetColor && !_ended;
    return Positioned(
      left: left,
      bottom: bottom,
      width: b.size,
      height: b.size * 1.24,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _popBalloon(b),
        child: CustomPaint(
          painter: _BalloonPainter(_colorOf(b.color), b.color, hintGlow),
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: b.size * 0.22),
              child: Icon(
                b.color == kStorm
                    ? Icons.thunderstorm
                    : b.color == kGolden
                        ? Icons.star
                        : _balloonIcons[b.color],
                color: Colors.white.withOpacity(0.92),
                size: b.size * 0.34,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _playing() {
    final progress = (_popped / _spec.target).clamp(0.0, 1.0);
    final timeFrac = (_timeLeft / _spec.seconds).clamp(0.0, 1.0);
    final shakeX = _shake > 0 ? sin(_shake * 40) * 6 * _shake : 0.0;
    return _bg(
      child: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
            child: Row(children: [
              _chip(Icons.pause, '', () {
                if (_ended) return;
                _sfx('click');
                setState(() => _paused = true);
                _popAnim.forward(from: 0);
              }),
              const SizedBox(width: 10),
              _statChip(Icons.flag, 'Level $_level', _peach),
              const Spacer(),
              _statChip(Icons.monetization_on, '$_coins', _gold),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(_balloonIcons[_spec.targetColor],
                      color: _balloonColors[_spec.targetColor], size: 20),
                  const SizedBox(width: 6),
                  Text(
                      '${kColorNames[_spec.targetColor]}  $_popped/${_spec.target}',
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w900)),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 14,
                    backgroundColor: Colors.white38,
                    valueColor: AlwaysStoppedAnimation<Color>(
                        _balloonColors[_spec.targetColor]),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _statChip(Icons.timer, '${_timeLeft.ceil()}s',
                  _timeLeft < 10 ? _coral : Colors.white),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: timeFrac,
                minHeight: 7,
                backgroundColor: Colors.white30,
                valueColor: AlwaysStoppedAnimation<Color>(
                    _timeLeft < 10 ? _coral : _gold),
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final t = DateTime.now().millisecondsSinceEpoch / 1000.0;
              return Transform.translate(
                offset: Offset(shakeX, 0),
                child: Stack(clipBehavior: Clip.none, children: [
                  for (final b in _balloons)
                    _balloonWidget(b, box.maxWidth, box.maxHeight, t),
                  for (final p in _particles)
                    Positioned(
                      left: p.x * box.maxWidth - 5,
                      bottom: p.y * box.maxHeight - 5,
                      child: Opacity(
                        opacity: p.life.clamp(0.0, 1.0),
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                              color: p.color, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                  if (_toast.isNotEmpty)
                    Positioned(
                      top: 26,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 9),
                          decoration: BoxDecoration(
                            color: _ink.withOpacity(0.75),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Text(_toast,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ),
                  if (_combo >= 2 && !_ended)
                    Positioned(
                      top: 74,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Text('COMBO x$_combo',
                            style: const TextStyle(
                                color: _gold,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                shadows: [
                                  Shadow(color: Colors.black45, blurRadius: 8)
                                ])),
                      ),
                    ),
                ]),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _chip(Icons.timer_outlined, '+10s Ad', () {
                    if (_ended || _paused) return;
                    _rewarded(() => setState(() => _timeLeft += 10),
                        'extra_time');
                  }),
                  _chip(Icons.slow_motion_video, 'Slow Sky', () {
                    if (_ended || _paused) return;
                    _rewarded(() {
                      setState(() => _slowTimer = 10);
                      _sfx('hint');
                    }, 'slow_sky');
                  }),
                  _statChip(Icons.stars, '$_score', _gold),
                ]),
          ),
          const BannerAdBox(),
        ]),
        if (_paused && !_ended) _pausePopup(),
        if (_ended) _endPopup(),
        if (_adBusy)
          Container(
            color: Colors.black45,
            child: const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: Colors.white),
                SizedBox(height: 14),
                Text('Loading ad...',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _popupCard(List<Widget> children) => Container(
        color: Colors.black45,
        child: Center(
          child: ScaleTransition(
            scale: CurvedAnimation(parent: _popAnim, curve: Curves.elasticOut),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 30),
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF2E9BE6), Color(0xFF7A5CFF)]),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: Colors.white54, width: 1.5),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black38,
                      blurRadius: 26,
                      offset: Offset(0, 10))
                ],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      );

  Widget _pausePopup() => _popupCard([
        _title('Paused', 30),
        const SizedBox(height: 18),
        _soundChips(),
        const SizedBox(height: 20),
        _bigButton('RESUME', Icons.play_arrow, () {
          _sfx('click');
          setState(() => _paused = false);
        }),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _chip(Icons.replay, 'Restart', () {
            _sfx('click');
            _startLevel(_level);
          }),
          const SizedBox(width: 10),
          _chip(Icons.home, 'Home', () {
            _sfx('click');
            setState(() {
              _paused = false;
              _screen = _Screen.home;
            });
          }),
        ]),
      ]);

  Widget _endPopup() {
    final stars = _won ? starsForWin(_timeLeft.ceil(), _spec.seconds) : 0;
    return _popupCard([
      Text(_won ? '🎈' : '⏰', style: const TextStyle(fontSize: 52)),
      const SizedBox(height: 6),
      _title(_won ? 'Level Complete!' : 'Time Up!', 30),
      const SizedBox(height: 10),
      if (_won)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var s = 0; s < 3; s++)
            Icon(Icons.star,
                size: 40, color: s < stars ? _gold : Colors.white38),
        ]),
      const SizedBox(height: 8),
      Text(
          _won
              ? 'Score $_score   •   +${coinsForWin(_level, stars)} coins'
              : 'Popped $_popped of ${_spec.target} ${kColorNames[_spec.targetColor]} balloons',
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
      const SizedBox(height: 20),
      if (_won)
        _bigButton('NEXT LEVEL', Icons.arrow_forward, () {
          _sfx('levelup');
          _nextLevel();
        })
      else if (!_secondChanceUsed)
        _bigButton('SECOND CHANCE +15s', Icons.card_giftcard, () {
          _rewarded(() {
            setState(() {
              _ended = false;
              _secondChanceUsed = true;
              _timeLeft += 15;
              _idleTimer = 0;
            });
          }, 'second_chance');
        }),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _chip(Icons.replay, 'Retry', () {
          _sfx('click');
          _startLevel(_level);
        }),
        const SizedBox(width: 10),
        _chip(Icons.home, 'Home', () {
          _sfx('click');
          setState(() => _screen = _Screen.home);
        }),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_paused) {
          setState(() => _paused = false);
        } else if (_screen == _Screen.playing && !_ended) {
          setState(() => _paused = true);
          _popAnim.forward(from: 0);
        } else if (_screen != _Screen.home && _screen != _Screen.splash) {
          setState(() => _screen = _Screen.home);
        }
      },
      child: Scaffold(
        body: switch (_screen) {
          _Screen.splash => _splash(),
          _Screen.home => _home(),
          _Screen.howTo => _howTo(),
          _Screen.levels => _levels(),
          _Screen.moreGames => _moreGamesScreen(),
          _Screen.playing => _playing(),
        },
      ),
    );
  }
}

/// Dawn sky: peach horizon to azure top, sun glow, drifting clouds,
/// rolling green hills at the bottom.
class _SkyPainter extends CustomPainter {
  const _SkyPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF3D8BFF),
              Color(0xFF6FC3FF),
              Color(0xFFFFC9A3),
              Color(0xFFFF9E64),
            ],
            stops: [0.0, 0.45, 0.8, 1.0],
          ).createShader(rect));
    // Sun glow top-right.
    final sun = Offset(size.width * 0.82, size.height * 0.14);
    canvas.drawCircle(
        sun,
        90,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFFE9A8).withOpacity(0.95),
            const Color(0xFFFFE9A8).withOpacity(0.0),
          ]).createShader(Rect.fromCircle(center: sun, radius: 90)));
    canvas.drawCircle(sun, 34, Paint()..color = const Color(0xFFFFF3C4));
    // Clouds.
    final cloud = Paint()..color = Colors.white.withOpacity(0.85);
    void drawCloud(double x, double y, double s) {
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 120 * s, height: 38 * s),
          cloud);
      canvas.drawCircle(Offset(x - 34 * s, y + 4 * s), 24 * s, cloud);
      canvas.drawCircle(Offset(x + 6 * s, y - 12 * s), 30 * s, cloud);
      canvas.drawCircle(Offset(x + 42 * s, y + 5 * s), 22 * s, cloud);
    }

    drawCloud(size.width * 0.22, size.height * 0.12, 1.0);
    drawCloud(size.width * 0.62, size.height * 0.26, 0.75);
    drawCloud(size.width * 0.15, size.height * 0.42, 0.6);
    drawCloud(size.width * 0.88, size.height * 0.5, 0.65);
    drawCloud(size.width * 0.45, size.height * 0.62, 0.5);
    // Hills.
    final hill = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.93)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.86,
          size.width * 0.55, size.height * 0.93)
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.99,
          size.width, size.height * 0.92)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(hill, Paint()..color = const Color(0xFF3FAE5A));
    final hill2 = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.97)
      ..quadraticBezierTo(size.width * 0.4, size.height * 0.91,
          size.width * 0.75, size.height * 0.97)
      ..quadraticBezierTo(
          size.width * 0.92, size.height * 1.0, size.width, size.height * 0.96)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(hill2, Paint()..color = const Color(0xFF2E8B47));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Glossy striped hot-air balloon with basket and ropes.
class _BalloonPainter extends CustomPainter {
  const _BalloonPainter(this.color, this.kind, this.glow);
  final Color color;
  final int kind;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final envH = h * 0.78;
    final envRect = Rect.fromLTWH(2, 2, w - 4, envH);
    if (glow) {
      canvas.drawOval(
          envRect.inflate(9),
          Paint()
            ..color = _gold.withOpacity(0.55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    }
    // Envelope with vertical stripes (clipped to the balloon shape).
    final path = Path()
      ..moveTo(w / 2, envH + 4)
      ..cubicTo(w * 0.08, envH * 0.82, 0, envH * 0.55, 0, envH * 0.38)
      ..cubicTo(0, envH * 0.12, w * 0.22, 0, w / 2, 0)
      ..cubicTo(w * 0.78, 0, w, envH * 0.12, w, envH * 0.38)
      ..cubicTo(w, envH * 0.55, w * 0.92, envH * 0.82, w / 2, envH + 4)
      ..close();
    canvas.save();
    canvas.clipPath(path);
    canvas.drawRect(
        envRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(color, Colors.white, 0.45)!,
              color,
              Color.lerp(color, Colors.black, 0.25)!,
            ],
          ).createShader(envRect));
    final stripe = Paint()
      ..color = Colors.white.withOpacity(kind == kStorm ? 0.10 : 0.28);
    for (final fx in [0.22, 0.5, 0.78]) {
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(w * fx, envH / 2),
              width: w * 0.20,
              height: envH * 1.05),
          stripe);
    }
    // Gloss highlight.
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.32, envH * 0.26),
            width: w * 0.30,
            height: envH * 0.34),
        Paint()..color = Colors.white.withOpacity(0.45));
    canvas.restore();
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.black.withOpacity(0.18));
    // Ropes + basket.
    final rope = Paint()
      ..color = const Color(0xFF6D4C2F)
      ..strokeWidth = 1.6;
    final basketTop = h * 0.90;
    canvas.drawLine(Offset(w * 0.38, envH), Offset(w * 0.40, basketTop), rope);
    canvas.drawLine(Offset(w * 0.62, envH), Offset(w * 0.60, basketTop), rope);
    final basket = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.34, basketTop, w * 0.32, h - basketTop - 1),
        const Radius.circular(3));
    canvas.drawRRect(
        basket,
        Paint()
          ..shader = const LinearGradient(
                  colors: [Color(0xFFB07B45), Color(0xFF7A4E26)])
              .createShader(basket.outerRect));
  }

  @override
  bool shouldRepaint(covariant _BalloonPainter old) =>
      old.color != color || old.glow != glow || old.kind != kind;
}
