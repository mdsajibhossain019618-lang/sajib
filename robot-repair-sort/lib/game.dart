// Robot Repair Sort — premium slate/mint/coral robot-lab sorter.
// Splash -> Home -> Level Select -> Game -> Win/Lose, More Games
// (50 logo+name boxes, remote Firestore list + bundled fallback),
// rewarded TEST power-ups (Extra Bin / Hint / Shuffle / +30s),
// banner, interstitial every 10 levels, separate Music/Sound
// toggles, background-e gele sound+timer pause. Dashboard nai.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'robot.dart';
import 'more_games.dart';
import 'push.dart';

/// Part kinds a robot can need: (name, light, dark) glossy pair.
const _parts = <(String, Color, Color)>[
  ('Gear', Color(0xFF2EE6A8), Color(0xFF0E9F7A)),
  ('Battery', Color(0xFFFF8A75), Color(0xFFE8503A)),
  ('Antenna', Color(0xFFFFC94D), Color(0xFFF59A00)),
  ('Wheel', Color(0xFF5EC8F2), Color(0xFF2B7CD3)),
  ('Chip', Color(0xFFB18CFF), Color(0xFF7B4FD3)),
  ('Claw', Color(0xFFFF8FC2), Color(0xFFD64F8C)),
];

class _Audio {
  final music = AudioPlayer();
  final sfx = AudioPlayer();
  bool musicOn = true;
  bool soundOn = true;
  bool _started = false;

  Future<void> startMusic() async {
    if (_started) {
      if (musicOn) await music.play();
      return;
    }
    _started = true;
    try {
      await music.setAsset('assets/audio/music.wav');
      await music.setLoopMode(LoopMode.one);
      await music.setVolume(0.5);
      if (musicOn) await music.play();
    } catch (_) {}
  }

  Future<void> play(String name) async {
    if (!soundOn) return;
    try {
      await sfx.setAsset('assets/audio/$name.wav');
      await sfx.play();
    } catch (_) {}
  }

  Future<void> pauseAll() async {
    try {
      await music.pause();
      await sfx.pause();
    } catch (_) {}
  }

  Future<void> resume() async {
    if (musicOn && _started) {
      try {
        await music.play();
      } catch (_) {}
    }
  }
}

enum _Screen { splash, home, levels, game, win, lose, moreGames }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _audio = _Audio();
  _Screen _screen = _Screen.splash;
  int _level = 1;
  int _unlocked = 1;
  int _coins = 0;
  int _best = 0;
  RobotGame? _game;
  int _secondsLeft = 0;
  Timer? _timer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  int? _hintBox;
  int? _wrongBox;
  bool _shuffled = false;
  int? _flyPart;
  int? _flyToBox;
  late final AnimationController _flyCtrl;
  late final AnimationController _beltCtrl;
  final List<_Particle> _particles = [];
  Timer? _particleTimer;
  List<MoreGame> _moreGames = kMoreGames;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _flyCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 450));
    _beltCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat();
    _loadPrefs();
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
        _audio.play('splash');
        _audio.startMusic();
      }
    });
    MoreGamesService.instance.refresh().then((g) {
      if (mounted) setState(() => _moreGames = g);
    });
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _level = p.getInt('level') ?? 1;
      _unlocked = p.getInt('unlocked') ?? _level;
      _coins = p.getInt('coins') ?? 0;
      _best = p.getInt('best') ?? 0;
      _audio.musicOn = p.getBool('music') ?? true;
      _audio.soundOn = p.getBool('sound') ?? true;
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('level', _level);
    await p.setInt('unlocked', _unlocked);
    await p.setInt('coins', _coins);
    await p.setInt('best', _best);
    await p.setBool('music', _audio.musicOn);
    await p.setBool('sound', _audio.soundOn);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _audio.resume();
    } else {
      _audio.pauseAll();
      if (_screen == _Screen.game && !_paused) {
        setState(() => _paused = true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _particleTimer?.cancel();
    _flyCtrl.dispose();
    _beltCtrl.dispose();
    _audio.music.dispose();
    _audio.sfx.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused || _screen != _Screen.game || _adBusy) return;
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 5 && _secondsLeft > 0) _audio.play('tick');
      if (_secondsLeft <= 0) _lose();
    });
  }

  void _startLevel(int level) {
    final g = RobotGame(level);
    setState(() {
      _level = level;
      _game = g;
      _secondsLeft = g.spec.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _hintBox = null;
      _wrongBox = null;
      _shuffled = false;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _audio.startMusic();
    _startTimer();
  }

  void _burst(Color color) {
    final rng = Random();
    for (var i = 0; i < 26; i++) {
      _particles.add(_Particle(
        x: 0.5 + (rng.nextDouble() - 0.5) * 0.3,
        y: 0.45,
        vx: (rng.nextDouble() - 0.5) * 0.02,
        vy: -rng.nextDouble() * 0.02 - 0.005,
        color: color,
        size: 4 + rng.nextDouble() * 7,
      ));
    }
    _particleTimer?.cancel();
    _particleTimer = Timer.periodic(const Duration(milliseconds: 30), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        for (final p in _particles) {
          p.x += p.vx;
          p.y += p.vy;
          p.vy += 0.0012;
          p.life -= 0.04;
        }
        _particles.removeWhere((p) => p.life <= 0);
      });
      if (_particles.isEmpty) t.cancel();
    });
  }

  void _tapBox(int box) {
    final g = _game;
    if (g == null || _paused || _adBusy || _flyPart != null) return;
    final part = g.front;
    final wasExtra = g.extraBinLeft > 0;
    final ok = g.trySort(box);
    if (!ok) {
      _audio.play('wrong');
      setState(() => _wrongBox = box);
      Future.delayed(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _wrongBox = null);
      });
      if (g.lost) _lose();
      return;
    }
    setState(() {
      _flyPart = part;
      _flyToBox = box;
      _hintBox = null;
    });
    _flyCtrl.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      g.bank();
      _audio.play(wasExtra ? 'extra' : 'pop');
      _burst(_parts[part].$2);
      setState(() {
        _flyPart = null;
        _flyToBox = null;
      });
      if (g.won) _win();
    });
  }

  void _win() {
    _timer?.cancel();
    final g = _game!;
    final stars = g.hearts >= 3 ? 3 : (g.hearts == 2 ? 2 : 1);
    setState(() {
      if (_level + 1 > _unlocked) _unlocked = _level + 1;
      _coins += 20 + stars * 10;
      if (g.score > _best) _best = g.score;
      _screen = _Screen.win;
    });
    _audio.play('win');
    _burst(const Color(0xFFFFD60A));
    Backend.instance.log('game_end',
        {'level': _level, 'score': g.score, 'result': 'win', 'stars': stars});
    PushService.instance.updateProfile(
        {'score': g.score, 'level': _level, 'game': 'Robot Repair Sort'});
    _savePrefs();
  }

  void _lose() {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    final g = _game!;
    setState(() => _screen = _Screen.lose);
    _audio.play('lose');
    Backend.instance
        .log('game_end', {'level': _level, 'score': g.score, 'result': 'lose'});
    if (g.score > _best) {
      _best = g.score;
      _savePrefs();
    }
  }

  void _nextLevel() {
    final next = _level + 1;
    _level = next;
    _savePrefs();
    Backend.instance.log('level_up', {'level': next});
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  void _rewarded(VoidCallback reward, [String what = 'powerup']) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log(what == 'second_chance' ? what : 'powerup',
            {'level': _level, 'powerup': what});
        reward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Ad load hoyni — internet on kore abar try korun.')));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const _FactoryBackground(),
          SafeArea(
            child: Column(
              children: [
                Expanded(child: _body()),
                const BannerAdBox(),
              ],
            ),
          ),
          if (_particles.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _ParticlePainter(_particles)),
              ),
            ),
          if (_adBusy)
            Container(
              color: Colors.black54,
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 14),
                    Text('Test ad load hocche…',
                        style: TextStyle(color: Colors.white, fontSize: 16)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    switch (_screen) {
      case _Screen.splash:
        return _splash();
      case _Screen.home:
        return _home();
      case _Screen.levels:
        return _levelSelect();
      case _Screen.game:
        return _gameScreen();
      case _Screen.win:
        return _endScreen(win: true);
      case _Screen.lose:
        return _endScreen(win: false);
      case _Screen.moreGames:
        return _moreGamesScreen();
    }
  }

  Widget _splash() {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.elasticOut,
        builder: (_, s, child) => Transform.scale(scale: s, child: child),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(36),
              child: Image.asset('assets/logo.png', width: 170, height: 170),
            ),
            const SizedBox(height: 20),
            const _Title(),
            const SizedBox(height: 10),
            const Text('Fix every robot, beat the belt!',
                style: TextStyle(color: Colors.white70, fontSize: 16)),
          ],
        ),
      ),
    );
  }

  Widget _home() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _pill(Icons.monetization_on, '$_coins', const Color(0xFFFFD60A)),
              _pill(Icons.emoji_events, 'Best $_best', const Color(0xFFFFC94D)),
            ],
          ),
          const SizedBox(height: 18),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.8, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutBack,
            builder: (_, s, child) => Transform.scale(scale: s, child: child),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(34),
              child: Image.asset('assets/logo.png', width: 150, height: 150),
            ),
          ),
          const SizedBox(height: 14),
          const _Title(),
          const SizedBox(height: 8),
          Text('Level $_level  •  front part-ta j robot-er dorkar take din',
              style: const TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 24),
          _bigButton(
            label: 'PLAY',
            icon: Icons.play_arrow_rounded,
            colors: const [Color(0xFF2EE6A8), Color(0xFF0E9F7A)],
            onTap: () {
              _audio.play('click');
              _startLevel(_level);
            },
          ),
          const SizedBox(height: 14),
          _bigButton(
            label: 'Level Select',
            icon: Icons.grid_view_rounded,
            colors: const [Color(0xFFFF8A75), Color(0xFFE8503A)],
            onTap: () {
              _audio.play('click');
              setState(() => _screen = _Screen.levels);
            },
          ),
          const SizedBox(height: 14),
          _bigButton(
            label: 'More Games',
            icon: Icons.sports_esports,
            colors: const [Color(0xFF5EC8F2), Color(0xFF2B7CD3)],
            onTap: () {
              _audio.play('click');
              setState(() => _screen = _Screen.moreGames);
              MoreGamesService.instance.refresh().then((g) {
                if (mounted) setState(() => _moreGames = g);
              });
            },
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _toggle(Icons.music_note, 'Music', _audio.musicOn, () {
                setState(() => _audio.musicOn = !_audio.musicOn);
                if (_audio.musicOn) {
                  _audio.startMusic();
                } else {
                  _audio.music.pause();
                }
                _savePrefs();
              }),
              const SizedBox(width: 12),
              _toggle(Icons.volume_up, 'Sound', _audio.soundOn, () {
                setState(() => _audio.soundOn = !_audio.soundOn);
                _savePrefs();
              }),
              const SizedBox(width: 12),
              _toggle(Icons.help_outline, 'How to', true, _howTo),
            ],
          ),
        ],
      ),
    );
  }

  void _howTo() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('How to Play'),
        content: const Text(
            'Belt-e robot part ashe — gear, battery, antenna, wheel, chip, claw. '
            'Front part-ta j robot-er dorkar (robot-er niche part-er nam lekha), '
            'sei robot-e tap korun. Combo barle score beshi! Wrong robot-e '
            'heart kombe. Time sesh howar age target part sort kore '
            'sob robot fix korun.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  Widget _bigButton({
    required String label,
    required IconData icon,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors),
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                  color: colors.last.withOpacity(0.55),
                  blurRadius: 18,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 34),
              const SizedBox(width: 10),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toggle(IconData icon, String label, bool on, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.white24,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon,
                size: 20, color: on ? const Color(0xFF0E9F7A) : Colors.white70),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: on ? const Color(0xFF0F172A) : Colors.white70)),
          ]),
        ),
      ),
    );
  }

  Widget _gameScreen() {
    final g = _game!;
    final spec = g.spec;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  _timer?.cancel();
                  setState(() => _screen = _Screen.home);
                },
                icon: const Icon(Icons.home, color: Colors.white, size: 28),
              ),
              Text('LEVEL $_level',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              _pill(Icons.star, '${g.score}', const Color(0xFFFFD60A)),
              const SizedBox(width: 8),
              Row(children: [
                for (var i = 0; i < 3; i++)
                  Icon(Icons.favorite,
                      size: 22,
                      color: i < g.hearts
                          ? const Color(0xFFFF6B5E)
                          : Colors.white24),
              ]),
              IconButton(
                onPressed: () => setState(() => _paused = !_paused),
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                    color: Colors.white, size: 28),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(children: [
            Icon(Icons.timer,
                color:
                    _secondsLeft <= 10 ? const Color(0xFFFF6B5E) : Colors.white,
                size: 20),
            const SizedBox(width: 4),
            Text('${_secondsLeft}s',
                style: TextStyle(
                    color: _secondsLeft <= 10
                        ? const Color(0xFFFF6B5E)
                        : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: g.sorted / spec.target,
                  minHeight: 12,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF2EE6A8)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text('${g.sorted}/${spec.target}',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ]),
          if (g.combo > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('COMBO x${g.combo} 🔥',
                  style: const TextStyle(
                      color: Color(0xFFFFD60A),
                      fontWeight: FontWeight.w900,
                      fontSize: 16)),
            ),
          const SizedBox(height: 10),
          Expanded(child: _belt(g)),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < spec.kinds; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _box(i, g)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _powerUp(Icons.inventory_2, 'Extra\nBin', () {
                _rewarded(() {
                  setState(() => g.extraBinLeft += 5);
                  _audio.play('extra');
                }, 'extra_bin');
              }),
              _powerUp(Icons.lightbulb, 'Hint', () {
                _rewarded(() {
                  setState(() => _hintBox = g.front);
                  _audio.play('hint');
                }, 'hint');
              }),
              _powerUp(Icons.shuffle, 'Shuffle', () {
                _rewarded(() {
                  setState(() {
                    g.shuffleUpcoming(DateTime.now().millisecondsSinceEpoch);
                    _shuffled = true;
                    _hintBox = null;
                  });
                  _audio.play('shuffle');
                  _burst(const Color(0xFF2EE6A8));
                }, 'shuffle');
              }),
              _powerUp(Icons.timer, '+30s', () {
                _rewarded(() {
                  setState(() => _secondsLeft += 30);
                  _audio.play('hint');
                }, 'plus_30s');
              }),
            ],
          ),
          if (_paused)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                onPressed: () => setState(() => _paused = false),
                child: const Text('▶ Resume',
                    style: TextStyle(color: Colors.white, fontSize: 18)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _belt(RobotGame g) {
    final visible = g.visible;
    return LayoutBuilder(builder: (context, c) {
      return Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: c.maxHeight * 0.32,
            height: 96,
            child: AnimatedBuilder(
              animation: _beltCtrl,
              builder: (_, __) => CustomPaint(
                painter: _BeltPainter(_beltCtrl.value, _shuffled),
              ),
            ),
          ),
          for (var i = 0; i < visible.length; i++)
            Positioned(
              left: 14 + i * (c.maxWidth - 90) / 5.2,
              top: c.maxHeight * 0.32 + (i == 0 ? -6 : 12),
              child: _PartView(
                kind: visible[i],
                size: i == 0 ? 84 : 62,
                front: i == 0,
                phase: i * 0.7,
              ),
            ),
          if (g.extraBinLeft > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: _pill(
                    Icons.inventory_2,
                    'Extra Bin x${g.extraBinLeft} — jekono robot!',
                    const Color(0xFF2EE6A8)),
              ),
            ),
          if (_flyPart != null && _flyToBox != null)
            AnimatedBuilder(
              animation: _flyCtrl,
              builder: (_, __) {
                final t = Curves.easeInOut.transform(_flyCtrl.value);
                final boxCount = g.spec.kinds;
                final targetX =
                    (c.maxWidth / boxCount) * (_flyToBox! + 0.5) - 32;
                final x = 14 + (targetX - 14) * t;
                final y = c.maxHeight * 0.32 -
                    6 +
                    (c.maxHeight - 70 - c.maxHeight * 0.32) * t -
                    sin(t * pi) * 60;
                return Positioned(
                  left: x,
                  top: y,
                  child: Transform.rotate(
                    angle: t * pi * 2,
                    child: _PartView(kind: _flyPart!, size: 64, front: true),
                  ),
                );
              },
            ),
        ],
      );
    });
  }

  Widget _box(int i, RobotGame g) {
    final (name, light, dark) = _parts[i];
    final hinted = _hintBox == i;
    final wrong = _wrongBox == i;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: wrong ? 1 : 0),
      duration: const Duration(milliseconds: 120),
      builder: (_, v, child) => Transform.translate(
          offset: Offset(sin(v * pi * 4) * 6 * v, 0), child: child),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _tapBox(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            height: 104,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(light, const Color(0xFF1E293B), 0.25)!,
                    Color.lerp(dark, const Color(0xFF0F172A), 0.35)!,
                  ]),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: hinted
                      ? const Color(0xFFFFD60A)
                      : light.withOpacity(0.85),
                  width: hinted ? 4 : 2),
              boxShadow: [
                BoxShadow(
                    color: dark.withOpacity(hinted ? 0.95 : 0.55),
                    blurRadius: hinted ? 24 : 12,
                    offset: const Offset(0, 6)),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CustomPaint(
                    size: const Size(46, 46), painter: _RobotPainter(i, light)),
                const SizedBox(height: 2),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CustomPaint(
                      size: const Size(18, 18),
                      painter: _PartPainter(i, false)),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13)),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _powerUp(IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.14),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white30),
              ),
              child: Column(children: [
                Icon(icon, color: const Color(0xFFFFD60A), size: 24),
                const SizedBox(height: 3),
                Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        height: 1.05)),
                const Text('TEST AD',
                    style: TextStyle(
                        color: Color(0xFF2EE6A8),
                        fontSize: 9,
                        fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _endScreen({required bool win}) {
    final g = _game!;
    final stars = g.hearts >= 3 ? 3 : (g.hearts == 2 ? 2 : 1);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(win ? '🤖✨' : '🔧💔', style: const TextStyle(fontSize: 52)),
            const SizedBox(height: 8),
            Text(win ? 'Level Complete!' : 'Game Over',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w900)),
            if (win) ...[
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 3; i++)
                  Icon(Icons.star,
                      size: 44,
                      color:
                          i < stars ? const Color(0xFFFFD60A) : Colors.white24),
              ]),
            ],
            const SizedBox(height: 12),
            Text('Score ${g.score}  •  Sorted ${g.sorted}/${g.spec.target}',
                style: const TextStyle(color: Colors.white70, fontSize: 17)),
            const SizedBox(height: 26),
            if (win)
              _bigButton(
                label: 'NEXT LEVEL',
                icon: Icons.arrow_forward_rounded,
                colors: const [Color(0xFF2EE6A8), Color(0xFF0E9F7A)],
                onTap: _nextLevel,
              )
            else if (!_secondChanceUsed)
              _bigButton(
                label: 'SECOND CHANCE',
                icon: Icons.favorite,
                colors: const [Color(0xFFFF8A75), Color(0xFFE8503A)],
                onTap: () {
                  _rewarded(() {
                    setState(() {
                      _secondChanceUsed = true;
                      g.hearts = 2;
                      _secondsLeft = max(_secondsLeft, 0) + 30;
                      _screen = _Screen.game;
                      _paused = false;
                    });
                    _startTimer();
                  }, 'second_chance');
                },
              ),
            const SizedBox(height: 12),
            _bigButton(
              label: win ? 'REPLAY' : 'TRY AGAIN',
              icon: Icons.replay,
              colors: const [Color(0xFF5EC8F2), Color(0xFF2B7CD3)],
              onTap: () => _startLevel(_level),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              child: const Text('Home',
                  style: TextStyle(color: Colors.white, fontSize: 18)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _levelSelect() {
    final shown = max(30, _unlocked + 5);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
          child: Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
            const Text('Level Select',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900)),
            const Spacer(),
            _pill(Icons.lock_open, '$_unlocked open', const Color(0xFF2EE6A8)),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(
              'Unlimited level — joto upore, toto beshi part kind, '
              'toto kom time. Level win korle porer-ta khulbe.',
              style: TextStyle(color: Colors.white70, fontSize: 14)),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: shown,
            itemBuilder: (_, i) {
              final lv = i + 1;
              final open = lv <= _unlocked;
              final current = lv == _level;
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: open
                      ? () {
                          _audio.play('click');
                          _startLevel(lv);
                        }
                      : null,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: open
                              ? (current
                                  ? const [Color(0xFFFF8A75), Color(0xFFE8503A)]
                                  : const [
                                      Color(0xFF2EE6A8),
                                      Color(0xFF0E9F7A)
                                    ])
                              : const [Color(0xFF334155), Color(0xFF1E293B)]),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: current
                              ? Colors.white
                              : Colors.white.withOpacity(0.25),
                          width: current ? 2.5 : 1),
                      boxShadow: [
                        if (open)
                          BoxShadow(
                              color: const Color(0xFF0E9F7A).withOpacity(0.45),
                              blurRadius: 10,
                              offset: const Offset(0, 4)),
                      ],
                    ),
                    child: Center(
                      child: open
                          ? Text('$lv',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900))
                          : const Icon(Icons.lock,
                              color: Colors.white38, size: 20),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _moreGamesScreen() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
          child: Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
            const Text('More Games',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900)),
            const Spacer(),
            _pill(Icons.sports_esports, '${_moreGames.length}',
                const Color(0xFF5EC8F2)),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: 0.82,
            ),
            itemCount: _moreGames.length,
            itemBuilder: (_, i) {
              final game = _moreGames[i];
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () async {
                    _audio.play('click');
                    Backend.instance
                        .log('more_games_click', {'game': game.name});
                    final uri = Uri.parse(game.storeUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.white24),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            game.logoAsset,
                            width: 64,
                            height: 64,
                            errorBuilder: (_, __, ___) => Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: game.colors),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Icon(moreGameSymbol(game),
                                  color: Colors.white, size: 34),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(game.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                height: 1.1)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title();
  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(colors: [
        Color(0xFF2EE6A8),
        Color(0xFFFFD60A),
        Color(0xFFFF6B5E),
      ]).createShader(r),
      child: const Text(
        'ROBOT REPAIR\nSORT',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: 40,
          height: 1.0,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

class _FactoryBackground extends StatelessWidget {
  const _FactoryBackground(); // robot lab
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF134E4A)],
        ),
      ),
      child: CustomPaint(painter: _DotsPainter(), size: Size.infinite),
    );
  }
}

class _DotsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    final colors = [
      const Color(0xFF2EE6A8),
      const Color(0xFFFF6B5E),
      const Color(0xFF5EC8F2),
      const Color(0xFFFFC94D),
    ];
    for (var i = 0; i < 70; i++) {
      final p = Paint()..color = colors[i % colors.length].withOpacity(0.16);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
        3 + rng.nextDouble() * 9,
        p,
      );
    }
    // Faint lab circuit traces.
    final trace = Paint()
      ..color = const Color(0xFF2EE6A8).withOpacity(0.10)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 14; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final path = Path()
        ..moveTo(x, y)
        ..lineTo(x + 40 + rng.nextDouble() * 60, y)
        ..lineTo(
            x + 40 + rng.nextDouble() * 60, y + (rng.nextBool() ? 34 : -34));
      canvas.drawPath(path, trace);
      canvas.drawCircle(Offset(x, y), 3.5,
          Paint()..color = const Color(0xFFFF6B5E).withOpacity(0.25));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _BeltPainter extends CustomPainter {
  _BeltPainter(this.t, this.boosted);
  final double t;
  final bool boosted;
  @override
  void paint(Canvas canvas, Size size) {
    final belt =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22));
    canvas.drawRRect(
        belt,
        Paint()
          ..shader = const LinearGradient(colors: [
            Color(0xFF1E293B),
            Color(0xFF475569),
            Color(0xFF1E293B),
          ]).createShader(Offset.zero & size));
    final stripe = Paint()
      ..color = (boosted ? const Color(0xFFFF6B5E) : const Color(0xFF2EE6A8))
          .withOpacity(0.55)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    const spacing = 46.0;
    final offset = (t * spacing) % spacing;
    for (var x = -spacing + offset; x < size.width + spacing; x += spacing) {
      canvas.drawLine(Offset(x, size.height - 16), Offset(x + 18, 16), stripe);
    }
    final roller = Paint()..color = const Color(0xFFFF8A75);
    for (var x = 24.0; x < size.width; x += 56) {
      canvas.drawCircle(Offset(x, size.height - 8), 7, roller);
      canvas.drawCircle(Offset(x, size.height - 8), 3,
          Paint()..color = const Color(0xFF0F172A));
    }
    canvas.drawRRect(
        belt,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white.withOpacity(0.35));
  }

  @override
  bool shouldRepaint(covariant _BeltPainter old) =>
      old.t != t || old.boosted != boosted;
}

class _PartView extends StatefulWidget {
  const _PartView(
      {required this.kind,
      required this.size,
      this.front = false,
      this.phase = 0});
  final int kind;
  final double size;
  final bool front;
  final double phase;
  @override
  State<_PartView> createState() => _PartViewState();
}

class _PartViewState extends State<_PartView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final bob = sin((_c.value + widget.phase) * pi) * 5;
        return Transform.translate(
          offset: Offset(0, bob),
          child: CustomPaint(
            size: Size(widget.size, widget.size),
            painter: _PartPainter(widget.kind, widget.front),
          ),
        );
      },
    );
  }
}

class _PartPainter extends CustomPainter {
  _PartPainter(this.kind, this.front);
  final int kind;
  final bool front;
  @override
  void paint(Canvas canvas, Size size) {
    final (_, light, dark) = _parts[kind];
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.34;
    if (front) {
      canvas.drawCircle(
          c,
          r * 1.5,
          Paint()
            ..color = light.withOpacity(0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
    }
    final fill = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.4, -0.5),
        colors: [Colors.white, light, dark],
        stops: const [0, 0.35, 1],
      ).createShader(Rect.fromCircle(center: c, radius: r * 1.3));
    final darkPaint = Paint()..color = dark;
    final stroke = Paint()
      ..color = dark
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    switch (kind) {
      case 0: // Gear
        for (var i = 0; i < 8; i++) {
          canvas.save();
          canvas.translate(c.dx, c.dy);
          canvas.rotate(i * pi / 4);
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(
                      center: Offset(0, -r * 0.95),
                      width: r * 0.42,
                      height: r * 0.55),
                  Radius.circular(r * 0.12)),
              darkPaint);
          canvas.restore();
        }
        canvas.drawCircle(c, r * 0.92, fill);
        canvas.drawCircle(
            c, r * 0.42, Paint()..color = const Color(0xFF0F172A));
        canvas.drawCircle(c, r * 0.42, stroke..strokeWidth = r * 0.14);
      case 1: // Battery
        final body = RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: r * 1.25, height: r * 1.9),
            Radius.circular(r * 0.28));
        canvas.drawRRect(body, fill);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: Offset(c.dx, c.dy - r * 1.05),
                    width: r * 0.55,
                    height: r * 0.3),
                Radius.circular(r * 0.1)),
            darkPaint);
        final bolt = Path()
          ..moveTo(c.dx + r * 0.18, c.dy - r * 0.62)
          ..lineTo(c.dx - r * 0.34, c.dy + r * 0.12)
          ..lineTo(c.dx - r * 0.02, c.dy + r * 0.12)
          ..lineTo(c.dx - r * 0.18, c.dy + r * 0.66)
          ..lineTo(c.dx + r * 0.36, c.dy - r * 0.1)
          ..lineTo(c.dx + r * 0.04, c.dy - r * 0.1)
          ..close();
        canvas.drawPath(bolt, Paint()..color = Colors.white);
      case 2: // Antenna
        canvas.drawLine(Offset(c.dx, c.dy + r * 1.05),
            Offset(c.dx, c.dy - r * 0.55), stroke..strokeWidth = r * 0.2);
        canvas.drawArc(
            Rect.fromCircle(
                center: Offset(c.dx, c.dy + r * 0.35), radius: r * 0.95),
            pi * 1.15,
            pi * 0.7,
            false,
            stroke..strokeWidth = r * 0.18);
        canvas.drawCircle(Offset(c.dx, c.dy - r * 0.8), r * 0.42, fill);
        canvas.drawCircle(
            Offset(c.dx, c.dy - r * 0.8),
            r * 0.42,
            Paint()
              ..color = light.withOpacity(0.45)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: Offset(c.dx, c.dy + r * 1.05),
                    width: r * 1.1,
                    height: r * 0.34),
                Radius.circular(r * 0.14)),
            darkPaint);
      case 3: // Wheel
        canvas.drawCircle(
            c, r * 1.05, Paint()..color = const Color(0xFF1E293B));
        canvas.drawCircle(c, r * 1.05, stroke..strokeWidth = r * 0.16);
        for (var i = 0; i < 5; i++) {
          final a = i * pi * 2 / 5 - pi / 2;
          canvas.drawLine(
              c,
              Offset(c.dx + cos(a) * r * 0.82, c.dy + sin(a) * r * 0.82),
              Paint()
                ..color = light
                ..strokeWidth = r * 0.24
                ..strokeCap = StrokeCap.round);
        }
        canvas.drawCircle(c, r * 0.4, fill);
        canvas.drawCircle(c, r * 0.16, darkPaint);
      case 4: // Chip
        for (var i = -1; i <= 1; i++) {
          final pin = Paint()..color = const Color(0xFFCBD5E1);
          canvas.drawRect(
              Rect.fromCenter(
                  center: Offset(c.dx + i * r * 0.55, c.dy - r * 1.02),
                  width: r * 0.2,
                  height: r * 0.42),
              pin);
          canvas.drawRect(
              Rect.fromCenter(
                  center: Offset(c.dx + i * r * 0.55, c.dy + r * 1.02),
                  width: r * 0.2,
                  height: r * 0.42),
              pin);
          canvas.drawRect(
              Rect.fromCenter(
                  center: Offset(c.dx - r * 1.02, c.dy + i * r * 0.55),
                  width: r * 0.42,
                  height: r * 0.2),
              pin);
          canvas.drawRect(
              Rect.fromCenter(
                  center: Offset(c.dx + r * 1.02, c.dy + i * r * 0.55),
                  width: r * 0.42,
                  height: r * 0.2),
              pin);
        }
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c, width: r * 1.7, height: r * 1.7),
                Radius.circular(r * 0.3)),
            fill);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c, width: r * 0.95, height: r * 0.95),
                Radius.circular(r * 0.2)),
            Paint()..color = const Color(0xFF0F172A).withOpacity(0.55));
        canvas.drawCircle(c, r * 0.2, Paint()..color = light);
      default: // Claw
        canvas.drawLine(
            Offset(c.dx, c.dy + r * 1.1), c, stroke..strokeWidth = r * 0.34);
        for (final dir in [-1, 1]) {
          final path = Path()
            ..moveTo(c.dx, c.dy)
            ..quadraticBezierTo(c.dx + dir * r * 1.05, c.dy - r * 0.35,
                c.dx + dir * r * 0.72, c.dy - r * 1.05);
          canvas.drawPath(
              path,
              Paint()
                ..color = dark
                ..style = PaintingStyle.stroke
                ..strokeWidth = r * 0.36
                ..strokeCap = StrokeCap.round);
          canvas.drawCircle(
              Offset(c.dx + dir * r * 0.72, c.dy - r * 1.05), r * 0.2, fill);
        }
        canvas.drawCircle(c, r * 0.42, fill);
        canvas.drawCircle(c, r * 0.17, darkPaint);
    }
    // Gloss highlight.
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(c.dx - r * 0.42, c.dy - r * 0.55),
            width: r * 0.55,
            height: r * 0.28),
        Paint()..color = Colors.white.withOpacity(0.75));
  }

  @override
  bool shouldRepaint(covariant _PartPainter old) =>
      old.kind != kind || old.front != front;
}

/// Glossy robot head for a repair bin; eyes glow in the colour of
/// the part this robot needs.
class _RobotPainter extends CustomPainter {
  _RobotPainter(this.kind, this.glow);
  final int kind;
  final Color glow;
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final w = size.width;
    // Antenna with glowing tip.
    canvas.drawLine(
        Offset(c.dx, c.dy - w * 0.3),
        Offset(c.dx, c.dy - w * 0.46),
        Paint()
          ..color = const Color(0xFFCBD5E1)
          ..strokeWidth = w * 0.05
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(
        Offset(c.dx, c.dy - w * 0.47), w * 0.07, Paint()..color = glow);
    // Ears.
    for (final dir in [-1, 1]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(
                  center: Offset(c.dx + dir * w * 0.42, c.dy),
                  width: w * 0.14,
                  height: w * 0.3),
              Radius.circular(w * 0.06)),
          Paint()..color = glow);
    }
    // Head shell.
    final head = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: w * 0.78, height: w * 0.66),
        Radius.circular(w * 0.2));
    canvas.drawRRect(
        head,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF8FAFC), Color(0xFF94A3B8)],
          ).createShader(Rect.fromCenter(center: c, width: w, height: w)));
    // Face screen.
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(c.dx, c.dy - w * 0.02),
                width: w * 0.6,
                height: w * 0.42),
            Radius.circular(w * 0.14)),
        Paint()..color = const Color(0xFF0F172A));
    // Glowing eyes + smile.
    for (final dir in [-1, 1]) {
      canvas.drawCircle(Offset(c.dx + dir * w * 0.15, c.dy - w * 0.08),
          w * 0.065, Paint()..color = glow);
      canvas.drawCircle(
          Offset(c.dx + dir * w * 0.15 - w * 0.02, c.dy - w * 0.1),
          w * 0.022,
          Paint()..color = Colors.white);
    }
    canvas.drawArc(
        Rect.fromCenter(
            center: Offset(c.dx, c.dy + w * 0.02),
            width: w * 0.3,
            height: w * 0.22),
        0.25,
        pi - 0.5,
        false,
        Paint()
          ..color = glow
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.045
          ..strokeCap = StrokeCap.round);
    // Cheek blush + gloss.
    for (final dir in [-1, 1]) {
      canvas.drawCircle(Offset(c.dx + dir * w * 0.26, c.dy + w * 0.08),
          w * 0.045, Paint()..color = const Color(0xFFFF6B5E).withOpacity(0.7));
    }
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(c.dx - w * 0.22, c.dy - w * 0.26),
            width: w * 0.3,
            height: w * 0.12),
        Paint()..color = Colors.white.withOpacity(0.85));
  }

  @override
  bool shouldRepaint(covariant _RobotPainter old) =>
      old.kind != kind || old.glow != glow;
}

class _Particle {
  _Particle(
      {required this.x,
      required this.y,
      required this.vx,
      required this.vy,
      required this.color,
      required this.size});
  double x, y, vx, vy, size;
  double life = 1;
  final Color color;
}

class _ParticlePainter extends CustomPainter {
  _ParticlePainter(this.particles);
  final List<_Particle> particles;
  @override
  void paint(Canvas canvas, Size size) {
    for (final p in particles) {
      canvas.drawCircle(
        Offset(p.x * size.width, p.y * size.height),
        p.size * p.life,
        Paint()..color = p.color.withOpacity(p.life.clamp(0, 1)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter old) => true;
}
