// Candy Conveyor — premium candy-factory sorter.
// Splash -> Home -> Game -> Win/Lose, More Games (50 logo+name boxes,
// remote Firestore list + bundled fallback), rewarded TEST power-ups,
// banner, interstitial every 10 levels, separate Music/Sound toggles,
// background-e gele sound bondho. App-er vitore dashboard nai.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'candy.dart';
import 'more_games.dart';
import 'push.dart';

const _flavours = <(String, Color, Color)>[
  ('Cherry', Color(0xFFFF4D6D), Color(0xFFC9184A)),
  ('Sky', Color(0xFF4CC9F0), Color(0xFF4361EE)),
  ('Lemon', Color(0xFFFFD60A), Color(0xFFF77F00)),
  ('Mint', Color(0xFF80ED99), Color(0xFF2A9D8F)),
  ('Grape', Color(0xFFC77DFF), Color(0xFF7B2CBF)),
  ('Orange', Color(0xFFFF9E4D), Color(0xFFE85D04)),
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

enum _Screen { splash, home, game, win, lose, moreGames }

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
  int _coins = 0;
  int _best = 0;
  CandyGame? _game;
  int _secondsLeft = 0;
  Timer? _timer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  int? _hintBox;
  int? _wrongBox;
  bool _slowBelt = false;
  int? _flyFlavour;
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
      _coins = p.getInt('coins') ?? 0;
      _best = p.getInt('best') ?? 0;
      _audio.musicOn = p.getBool('music') ?? true;
      _audio.soundOn = p.getBool('sound') ?? true;
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('level', _level);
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
    final g = CandyGame(level);
    setState(() {
      _level = level;
      _game = g;
      _secondsLeft = g.spec.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _hintBox = null;
      _wrongBox = null;
      _slowBelt = false;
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
    if (g == null || _paused || _adBusy || _flyFlavour != null) return;
    final flavour = g.front;
    final wasGolden = g.goldenLeft > 0;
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
      _flyFlavour = flavour;
      _flyToBox = box;
      _hintBox = null;
    });
    _flyCtrl.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      g.bank();
      _audio.play(wasGolden ? 'golden' : 'pop');
      _burst(_flavours[flavour].$2);
      setState(() {
        _flyFlavour = null;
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
      _coins += 20 + stars * 10;
      if (g.score > _best) _best = g.score;
      _screen = _Screen.win;
    });
    _audio.play('win');
    _burst(const Color(0xFFFFD60A));
    Backend.instance.log('game_end',
        {'level': _level, 'score': g.score, 'result': 'win', 'stars': stars});
    PushService.instance.updateProfile(
        {'score': g.score, 'level': _level, 'game': 'Candy Conveyor'});
    _savePrefs();
  }

  void _lose() {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    final g = _game!;
    setState(() => _screen = _Screen.lose);
    _audio.play('lose');
    Backend.instance.log(
        'game_end', {'level': _level, 'score': g.score, 'result': 'lose'});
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

  void _rewarded(VoidCallback reward) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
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
            const Text('Sort the sweets, beat the belt!',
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
              _pill(Icons.monetization_on, '$_coins',
                  const Color(0xFFFFD60A)),
              _pill(
                  Icons.emoji_events, 'Best $_best', const Color(0xFFFF9E4D)),
            ],
          ),
          const SizedBox(height: 18),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.8, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutBack,
            builder: (_, s, child) =>
                Transform.scale(scale: s, child: child),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(34),
              child: Image.asset('assets/logo.png', width: 150, height: 150),
            ),
          ),
          const SizedBox(height: 14),
          const _Title(),
          const SizedBox(height: 8),
          Text('Level $_level  •  front candy-ta matching box-e pathan',
              style: const TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 24),
          _bigButton(
            label: 'PLAY',
            icon: Icons.play_arrow_rounded,
            colors: const [Color(0xFFFF5D8F), Color(0xFFC9184A)],
            onTap: () {
              _audio.play('click');
              _startLevel(_level);
            },
          ),
          const SizedBox(height: 14),
          _bigButton(
            label: 'More Games',
            icon: Icons.sports_esports,
            colors: const [Color(0xFF4CC9F0), Color(0xFF4361EE)],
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
            'Belt-er front candy-ta dekhen, niche same colour-er box-e tap korun. '
            'Combo barle score beshi! Wrong box-e heart kombe. '
            'Time sesh howar age target candy sort korun.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK')),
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
                size: 20,
                color: on ? const Color(0xFF7B2CBF) : Colors.white70),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: on ? const Color(0xFF3A0CA3) : Colors.white70)),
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
                          ? const Color(0xFFFF4D6D)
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
                color: _secondsLeft <= 10
                    ? const Color(0xFFFF4D6D)
                    : Colors.white,
                size: 20),
            const SizedBox(width: 4),
            Text('${_secondsLeft}s',
                style: TextStyle(
                    color: _secondsLeft <= 10
                        ? const Color(0xFFFF4D6D)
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
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF80ED99)),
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
              for (var i = 0; i < spec.colors; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _box(i, g)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _powerUp(Icons.card_giftcard, 'Golden\nBox', () {
                _rewarded(() {
                  setState(() => g.goldenLeft += 5);
                  _audio.play('golden');
                });
              }),
              _powerUp(Icons.lightbulb, 'Hint', () {
                _rewarded(() {
                  setState(() => _hintBox = g.front);
                  _audio.play('hint');
                });
              }),
              _powerUp(Icons.slow_motion_video, 'Slow\nBelt', () {
                _rewarded(() {
                  setState(() => _slowBelt = true);
                  _audio.play('hint');
                });
              }),
              _powerUp(Icons.timer, '+15s', () {
                _rewarded(() {
                  setState(() => _secondsLeft += 15);
                  _audio.play('hint');
                });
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

  Widget _belt(CandyGame g) {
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
                painter: _BeltPainter(_beltCtrl.value, _slowBelt),
              ),
            ),
          ),
          for (var i = 0; i < visible.length; i++)
            Positioned(
              left: 14 + i * (c.maxWidth - 90) / 5.2,
              top: c.maxHeight * 0.32 + (i == 0 ? -6 : 12),
              child: _CandyView(
                flavour: visible[i],
                size: i == 0 ? 84 : 62,
                front: i == 0,
                phase: i * 0.7,
              ),
            ),
          if (g.goldenLeft > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: _pill(Icons.card_giftcard,
                    'Golden Box x${g.goldenLeft} — jekono box!',
                    const Color(0xFFFFD60A)),
              ),
            ),
          if (_flyFlavour != null && _flyToBox != null)
            AnimatedBuilder(
              animation: _flyCtrl,
              builder: (_, __) {
                final t = Curves.easeInOut.transform(_flyCtrl.value);
                final boxCount = g.spec.colors;
                final targetX =
                    (c.maxWidth / boxCount) * (_flyToBox! + 0.5) - 32;
                final x = 14 + (targetX - 14) * t;
                final y = c.maxHeight * 0.32 - 6 +
                    (c.maxHeight - 70 - c.maxHeight * 0.32) * t -
                    sin(t * pi) * 60;
                return Positioned(
                  left: x,
                  top: y,
                  child: Transform.rotate(
                    angle: t * pi * 2,
                    child:
                        _CandyView(flavour: _flyFlavour!, size: 64, front: true),
                  ),
                );
              },
            ),
        ],
      );
    });
  }

  Widget _box(int i, CandyGame g) {
    final (name, light, dark) = _flavours[i];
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
            height: 92,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [light, dark]),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: hinted
                      ? const Color(0xFFFFD60A)
                      : Colors.white.withOpacity(0.5),
                  width: hinted ? 4 : 2),
              boxShadow: [
                BoxShadow(
                    color: dark.withOpacity(hinted ? 0.9 : 0.5),
                    blurRadius: hinted ? 22 : 10,
                    offset: const Offset(0, 6)),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.inventory_2, color: Colors.white, size: 30),
                const SizedBox(height: 4),
                Text(name,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 14)),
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
                        color: Color(0xFF80ED99),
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
            Text(win ? '🎉' : '💔', style: const TextStyle(fontSize: 64)),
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
                      color: i < stars
                          ? const Color(0xFFFFD60A)
                          : Colors.white24),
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
                colors: const [Color(0xFF80ED99), Color(0xFF2A9D8F)],
                onTap: _nextLevel,
              )
            else if (!_secondChanceUsed)
              _bigButton(
                label: 'SECOND CHANCE',
                icon: Icons.favorite,
                colors: const [Color(0xFFFF5D8F), Color(0xFFC9184A)],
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
                  });
                },
              ),
            const SizedBox(height: 12),
            _bigButton(
              label: win ? 'REPLAY' : 'TRY AGAIN',
              icon: Icons.replay,
              colors: const [Color(0xFF4CC9F0), Color(0xFF4361EE)],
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
                const Color(0xFF4CC9F0)),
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
        Color(0xFFFF5D8F),
        Color(0xFFFFD60A),
        Color(0xFF4CC9F0),
      ]).createShader(r),
      child: const Text(
        'CANDY\nCONVEYOR',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: 44,
          height: 1.0,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

class _FactoryBackground extends StatelessWidget {
  const _FactoryBackground();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3A0CA3), Color(0xFF7209B7), Color(0xFFB5179E)],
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
      const Color(0xFFFF5D8F),
      const Color(0xFFFFD60A),
      const Color(0xFF4CC9F0),
      const Color(0xFF80ED99),
    ];
    for (var i = 0; i < 70; i++) {
      final p = Paint()..color = colors[i % colors.length].withOpacity(0.16);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
        3 + rng.nextDouble() * 9,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _BeltPainter extends CustomPainter {
  _BeltPainter(this.t, this.slow);
  final double t;
  final bool slow;
  @override
  void paint(Canvas canvas, Size size) {
    final belt =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22));
    canvas.drawRRect(
        belt,
        Paint()
          ..shader = const LinearGradient(colors: [
            Color(0xFF2B2D42),
            Color(0xFF4A4E69),
            Color(0xFF2B2D42),
          ]).createShader(Offset.zero & size));
    final stripe = Paint()
      ..color = (slow ? const Color(0xFF4CC9F0) : const Color(0xFFFFD60A))
          .withOpacity(0.55)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    const spacing = 46.0;
    final offset = (t * spacing) % spacing;
    for (var x = -spacing + offset; x < size.width + spacing; x += spacing) {
      canvas.drawLine(Offset(x, size.height - 16), Offset(x + 18, 16), stripe);
    }
    final roller = Paint()..color = const Color(0xFF8D99AE);
    for (var x = 24.0; x < size.width; x += 56) {
      canvas.drawCircle(Offset(x, size.height - 8), 7, roller);
      canvas.drawCircle(
          Offset(x, size.height - 8), 3, Paint()..color = const Color(0xFF2B2D42));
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
      old.t != t || old.slow != slow;
}

class _CandyView extends StatefulWidget {
  const _CandyView(
      {required this.flavour, required this.size, this.front = false, this.phase = 0});
  final int flavour;
  final double size;
  final bool front;
  final double phase;
  @override
  State<_CandyView> createState() => _CandyViewState();
}

class _CandyViewState extends State<_CandyView>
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
            painter: _CandyPainter(widget.flavour, widget.front),
          ),
        );
      },
    );
  }
}

class _CandyPainter extends CustomPainter {
  _CandyPainter(this.flavour, this.front);
  final int flavour;
  final bool front;
  @override
  void paint(Canvas canvas, Size size) {
    final (_, light, dark) = _flavours[flavour];
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.30;
    if (front) {
      canvas.drawCircle(
          c,
          r * 1.45,
          Paint()
            ..color = light.withOpacity(0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
    }
    final twist = Paint()..color = dark;
    for (final dir in [-1, 1]) {
      final path = Path()
        ..moveTo(c.dx + dir * r * 0.8, c.dy)
        ..lineTo(c.dx + dir * r * 1.65, c.dy - r * 0.75)
        ..lineTo(c.dx + dir * r * 1.5, c.dy)
        ..lineTo(c.dx + dir * r * 1.65, c.dy + r * 0.75)
        ..close();
      canvas.drawPath(path, twist);
    }
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.4, -0.5),
            colors: [Colors.white, light, dark],
            stops: const [0, 0.35, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r)));
    final stripe = Paint()
      ..color = Colors.white.withOpacity(0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.22
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    for (var i = -1; i <= 1; i++) {
      canvas.drawArc(
          Rect.fromCircle(center: Offset(c.dx + i * r * 0.9, c.dy), radius: r * 0.85),
          -1.1,
          2.2,
          false,
          stripe);
    }
    canvas.restore();
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(c.dx - r * 0.38, c.dy - r * 0.45),
            width: r * 0.55,
            height: r * 0.3),
        Paint()..color = Colors.white.withOpacity(0.85));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Colors.white.withOpacity(0.8));
  }

  @override
  bool shouldRepaint(covariant _CandyPainter old) =>
      old.flavour != flavour || old.front != front;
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
