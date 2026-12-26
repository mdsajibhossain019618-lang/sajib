// Burger Tower — premium ketchup-red/mustard/teal retro diner stacker.
// Splash -> Home -> Game -> Win/Lose, More Games (50 logo+name boxes,
// remote Firestore list + bundled fallback), rewarded TEST power-ups,
// banner in reserved space, interstitial every 10 levels, separate
// Music/Sound toggles, background-e gele music+SFX+timer bondho.
// App-er vitore dashboard nai — dashboard owner-only, alada.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'more_games.dart';
import 'push.dart';
import 'scoop.dart';

// (name, light, dark)
const _flavours = <(String, Color, Color)>[
  ('Patty', Color(0xFFB07A45), Color(0xFF5C3317)),
  ('Cheese', Color(0xFFFFC93C), Color(0xFFF07F13)),
  ('Lettuce', Color(0xFFA8E063), Color(0xFF3E8914)),
  ('Tomato', Color(0xFFFF7B6B), Color(0xFFD62828)),
  ('Onion', Color(0xFFE3C6FF), Color(0xFF7B2CBF)),
  ('Egg', Color(0xFFFFF6DE), Color(0xFFE0B96A)),
  ('Bacon', Color(0xFFFF8FA3), Color(0xFF9D0208)),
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
      await music.setVolume(0.45);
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
  int _unlocked = 1;
  int _coins = 0;
  int _best = 0;
  ScoopGame? _game;
  int _secondsLeft = 0;
  Timer? _timer;
  Timer? _swingTimer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;

  // Swinging scoop state.
  double _phase = 0;
  int _flavourIdx = 0;
  double _flavourClock = 0;
  int _hintLeft = 0;

  // Falling scoop animation state.
  int? _fallFlavour;
  double _fallFrom = 0; // offset -1..1 where it was dropped
  DropResult? _fallResult;
  late final AnimationController _fallCtrl;
  late final AnimationController _bobCtrl;
  String? _popup;
  int _popupKey = 0;
  bool _shake = false;

  final List<_Particle> _particles = [];
  Timer? _particleTimer;
  List<MoreGame> _moreGames = kMoreGames;

  double get _offset => sin(_phase);
  bool get _falling => _fallFlavour != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fallCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 460));
    _bobCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600))
      ..repeat(reverse: true);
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
      _unlocked = max(_level, p.getInt('unlocked') ?? 1);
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
      // Music resumes only if its toggle is on; the game itself
      // stays paused until the player taps Resume.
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
    _swingTimer?.cancel();
    _particleTimer?.cancel();
    _fallCtrl.dispose();
    _bobCtrl.dispose();
    _audio.music.dispose();
    _audio.sfx.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused || _screen != _Screen.game || _adBusy) return;
      setState(() {
        _secondsLeft--;
        if (_hintLeft > 0) _hintLeft--;
      });
      if (_secondsLeft <= 5 && _secondsLeft > 0) _audio.play('tick');
      if (_secondsLeft <= 0 && !(_game?.won ?? false)) _lose();
    });
    _swingTimer?.cancel();
    _swingTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || _paused || _screen != _Screen.game || _adBusy) return;
      final g = _game;
      if (g == null || _falling) return;
      final slow = _hintLeft > 0 ? 0.55 : 1.0;
      setState(() {
        _phase += 0.016 * g.spec.swaySpeed * slow;
        _flavourClock += 0.016 * (_hintLeft > 0 ? 0.7 : 1.0);
        if (_flavourClock >= g.spec.cycleSeconds) {
          _flavourClock = 0;
          _flavourIdx = (_flavourIdx + 1) % g.spec.flavours;
        }
      });
    });
  }

  void _startLevel(int level) {
    final g = ScoopGame(level);
    setState(() {
      _level = level;
      _game = g;
      _secondsLeft = g.spec.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _phase = 0;
      _flavourIdx = 0;
      _flavourClock = 0;
      _hintLeft = 0;
      _fallFlavour = null;
      _fallResult = null;
      _popup = null;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _audio.startMusic();
    _startTimer();
    _savePrefs();
  }

  void _burst(Color color, {double x = 0.5, double y = 0.55}) {
    final rng = Random();
    for (var i = 0; i < 30; i++) {
      _particles.add(_Particle(
        x: x + (rng.nextDouble() - 0.5) * 0.25,
        y: y,
        vx: (rng.nextDouble() - 0.5) * 0.022,
        vy: -rng.nextDouble() * 0.022 - 0.004,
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

  void _showPopup(String text) {
    setState(() {
      _popup = text;
      _popupKey++;
    });
  }

  void _drop() {
    final g = _game;
    if (g == null || _paused || _adBusy || _falling || g.won || g.lost) return;
    final flavour = g.perfectNext > 0 ? g.needed : _flavourIdx;
    final from = g.perfectNext > 0 ? 0.0 : _offset;
    final result = g.drop(_flavourIdx, _offset);
    if (result == DropResult.ignored) return;
    _audio.play('drop');
    setState(() {
      _fallFlavour = flavour;
      _fallFrom = from;
      _fallResult = result;
    });
    _fallCtrl.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      final ok = result == DropResult.perfect || result == DropResult.good;
      setState(() {
        _fallFlavour = null;
        _fallResult = null;
        // Next scoop starts cycling from the following flavour.
        _flavourIdx = (_flavourIdx + 1) % g.spec.flavours;
        _flavourClock = 0;
      });
      if (ok) {
        // Score lands only now, after the landing animation.
        final pts = g.bank();
        _audio.play(result == DropResult.perfect ? 'perfect' : 'pop');
        _burst(_flavours[flavour].$2);
        _showPopup(result == DropResult.perfect
            ? 'PERFECT +$pts'
            : '+$pts${g.combo > 1 ? '  x${g.combo}' : ''}');
      } else {
        _audio.play(result == DropResult.topple ? 'topple' : 'wrong');
        _burst(const Color(0xFFFF5964), y: 0.8);
        _showPopup(
            result == DropResult.topple ? 'TOPPLED! 💔' : 'Wrong ingredient! 💔');
        setState(() => _shake = true);
        Future.delayed(const Duration(milliseconds: 420), () {
          if (mounted) setState(() => _shake = false);
        });
      }
      if (g.won) {
        _win();
      } else if (g.lost) {
        _lose();
      }
    });
  }

  void _win() {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    final g = _game!;
    final stars = g.stars;
    setState(() {
      _coins += 20 + stars * 10;
      if (g.score > _best) _best = g.score;
      _unlocked = max(_unlocked, _level + 1);
      _screen = _Screen.win;
    });
    _audio.play('win');
    _burst(const Color(0xFFFFD60A), y: 0.35);
    _burst(const Color(0xFFFFC93C), x: 0.25, y: 0.4);
    _burst(const Color(0xFF2EC4B6), x: 0.75, y: 0.4);
    Backend.instance.log('game_end',
        {'level': _level, 'score': g.score, 'result': 'win', 'stars': stars});
    PushService.instance.updateProfile(
        {'score': g.score, 'level': _level, 'game': 'Burger Tower'});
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
    Backend.instance.log('level_up', {'level': next});
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  void _rewarded(String kind, VoidCallback reward) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('powerup', {'kind': kind, 'level': _level});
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
          const Positioned.fill(child: CustomPaint(painter: _ParlourPainter())),
          SafeArea(
            child: Column(
              children: [
                Expanded(child: _body()),
                // Fixed reserved banner space — never overlaps taps.
                const SizedBox(
                  height: 62,
                  child: Column(children: [
                    Text('TEST AD',
                        style: TextStyle(
                            color: Colors.white54,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2)),
                    BannerAdBox(),
                  ]),
                ),
              ],
            ),
          ),
          if (_particles.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _ParticlePainter(_particles)),
              ),
            ),
          if (_paused && _screen == _Screen.game) _pauseOverlay(),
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
              child: Image.asset('assets/logo.png', width: 175, height: 175),
            ),
            const SizedBox(height: 20),
            const _Title(),
            const SizedBox(height: 10),
            const Text('Stack the burger, serve the order!',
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
          _Entrance(
            delayMs: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _pill(
                    Icons.monetization_on, '$_coins', const Color(0xFFFFD60A)),
                _pill(
                    Icons.emoji_events, 'Best $_best', const Color(0xFFFFC93C)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Entrance(
            delayMs: 80,
            child: AnimatedBuilder(
              animation: _bobCtrl,
              builder: (_, child) => Transform.translate(
                offset: Offset(0, sin(_bobCtrl.value * pi) * -8),
                child: child,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(34),
                child: Image.asset('assets/logo.png', width: 148, height: 148),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _Entrance(delayMs: 160, child: _Title()),
          const SizedBox(height: 8),
          _Entrance(
            delayMs: 220,
            child: Text(
                'Level $_level  •  order ticket onujayi burger layer stack korun',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 15)),
          ),
          const SizedBox(height: 22),
          _Entrance(
            delayMs: 300,
            child: _bigButton(
              label: 'PLAY',
              icon: Icons.play_arrow_rounded,
              colors: const [Color(0xFFE63946), Color(0xFFB71C1C)],
              onTap: () {
                _audio.play('click');
                _startLevel(_level);
              },
            ),
          ),
          const SizedBox(height: 12),
          _Entrance(
            delayMs: 380,
            child: Row(children: [
              Expanded(
                child: _bigButton(
                  label: 'Levels',
                  icon: Icons.grid_view_rounded,
                  colors: const [Color(0xFFB07A45), Color(0xFF5C3317)],
                  small: true,
                  onTap: () {
                    _audio.play('click');
                    _levelSelect();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bigButton(
                  label: 'More Games',
                  icon: Icons.sports_esports,
                  colors: const [Color(0xFF2EC4B6), Color(0xFF0E7C86)],
                  small: true,
                  onTap: () {
                    _audio.play('click');
                    setState(() => _screen = _Screen.moreGames);
                    MoreGamesService.instance.refresh().then((g) {
                      if (mounted) setState(() => _moreGames = g);
                    });
                  },
                ),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          _Entrance(
            delayMs: 460,
            child: Row(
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
                const SizedBox(width: 10),
                _toggle(Icons.volume_up, 'Sound', _audio.soundOn, () {
                  setState(() => _audio.soundOn = !_audio.soundOn);
                  _savePrefs();
                }),
                const SizedBox(width: 10),
                _toggle(Icons.help_outline, 'How to', true, _howTo),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _levelSelect() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF3D0C0C),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Select Level',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('Unlocked: $_unlocked  •  unlimited levels',
              style: const TextStyle(color: Colors.white60)),
          const SizedBox(height: 16),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5, crossAxisSpacing: 10, mainAxisSpacing: 10),
              itemCount: _unlocked,
              itemBuilder: (_, i) {
                final lv = i + 1;
                final current = lv == _level;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      Navigator.pop(context);
                      _audio.play('click');
                      _startLevel(lv);
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            colors: current
                                ? const [Color(0xFFE63946), Color(0xFFB71C1C)]
                                : const [Color(0xFF6D1A1A), Color(0xFF451010)]),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: current
                                ? const Color(0xFFFFD60A)
                                : Colors.white24,
                            width: current ? 2.5 : 1),
                      ),
                      child: Center(
                        child: Text('$lv',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  void _howTo() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('How to Play 🍦'),
        content: const Text(
            'Uporer layer-ta swinging arm-e dole, ar ingredient ghure ghure bodlay. '
            'Order ticket-e next je ingredient lagbe, shei ingredient gold centre-e ashle DROP chap din.\n\n'
            '• Wrong ingredient drop = 1 heart kombe\n'
            '• Beshi side-e drop = tower topple, heart kombe\n'
            '• Dead centre = PERFECT, beshi score + combo x5\n'
            '• Shob order time-er moddhe complete korun!'),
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
    bool small = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Container(
          height: small ? 58 : 70,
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
              Icon(icon, color: Colors.white, size: small ? 26 : 34),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: small ? 18 : 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1)),
              ),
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
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.white24,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon,
                size: 20, color: on ? const Color(0xFFB71C1C) : Colors.white70),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: on ? const Color(0xFF3D0C0C) : Colors.white70)),
          ]),
        ),
      ),
    );
  }

  Widget _gameScreen() {
    final g = _game!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  _timer?.cancel();
                  _swingTimer?.cancel();
                  setState(() => _screen = _Screen.home);
                },
                icon: const Icon(Icons.home, color: Colors.white, size: 28),
              ),
              Text('LEVEL $_level',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              _pill(Icons.star, '${g.score}', const Color(0xFFFFD60A)),
              const SizedBox(width: 8),
              Row(children: [
                for (var i = 0; i < 3; i++)
                  Icon(Icons.favorite,
                      size: 21,
                      color: i < g.hearts
                          ? const Color(0xFFFF5964)
                          : Colors.white24),
              ]),
              IconButton(
                onPressed: () => setState(() => _paused = true),
                icon: const Icon(Icons.pause, color: Colors.white, size: 28),
              ),
            ],
          ),
          Row(children: [
            Icon(Icons.timer,
                color:
                    _secondsLeft <= 10 ? const Color(0xFFFF5964) : Colors.white,
                size: 20),
            const SizedBox(width: 4),
            Text('${_secondsLeft}s',
                style: TextStyle(
                    color: _secondsLeft <= 10
                        ? const Color(0xFFFF5964)
                        : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: g.spec.totalScoops == 0
                      ? 0
                      : (g.ordersDone * g.spec.scoopsPerOrder +
                              (g.won ? 0 : g.scoopIndex)) /
                          g.spec.totalScoops,
                  minHeight: 12,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF2EC4B6)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
                'Order ${min(g.ordersDone + 1, g.spec.orders)}/${g.spec.orders}',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 8),
          _ticket(g),
          if (g.combo > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('COMBO x${g.combo} 🔥',
                  style: const TextStyle(
                      color: Color(0xFFFFD60A),
                      fontWeight: FontWeight.w900,
                      fontSize: 15)),
            ),
          Expanded(child: _playArea(g)),
          _dropButton(g),
          const SizedBox(height: 10),
          Row(
            children: [
              _powerUp(Icons.auto_awesome, 'Perfect\nLayer', () {
                _rewarded('perfect_layer', () {
                  setState(() => g.perfectNext += 1);
                  _audio.play('golden');
                  _showPopup('Perfect Layer ready! ✨');
                });
              }),
              _powerUp(Icons.remove_circle_outline, 'Remove\nLayer', () {
                _rewarded('remove_layer', () {
                  setState(() => g.removeScoop());
                  _audio.play('hint');
                  _showPopup('Layer removed from ticket');
                  if (g.won) _win();
                });
              }),
              _powerUp(Icons.timer, 'Extra\n+20s', () {
                _rewarded('extra_time', () {
                  setState(() => _secondsLeft += 20);
                  _audio.play('hint');
                  _showPopup('+20 seconds ⏰');
                });
              }),
              _powerUp(Icons.lightbulb, 'Hint\n(slow)', () {
                _rewarded('hint', () {
                  setState(() => _hintLeft = 10);
                  _audio.play('hint');
                  _showPopup(
                      'Drop ${_flavours[g.needed < 0 ? 0 : g.needed].$1} at centre!');
                });
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ticket(ScoopGame g) {
    final ticket = g.ticket;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xFFFFF6DE), Color(0xFFFFF3D6)]),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.25),
              blurRadius: 10,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Row(children: [
        const Icon(Icons.receipt_long, color: Color(0xFF8A4B2A), size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < ticket.length; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                _MiniScoop(
                  flavour: ticket[i],
                  done: i < g.scoopIndex,
                  next: i == g.scoopIndex,
                  hinted: _hintLeft > 0 && i == g.scoopIndex,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          g.won ? 'DONE!' : 'Next: ${_flavours[g.needed].$1}',
          style: const TextStyle(
              color: Color(0xFF5C3317),
              fontWeight: FontWeight.w900,
              fontSize: 13),
        ),
      ]),
    );
  }

  Widget _playArea(ScoopGame g) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final h = c.maxHeight;
      final centreX = w / 2;
      final swingAmp = w / 2 - 52;
      const swingY = 58.0;
      const coneW = 92.0;
      const coneH = 104.0;
      final coneTopY = h - coneH - 6;
      // Scoops shrink a little on tall stacks so 8 always fit.
      final stackCount = max(g.stacked.length, g.spec.scoopsPerOrder);
      final scoopSize =
          min(76.0, (coneTopY - swingY - 70) / max(1, stackCount - 1) * 1.55)
              .clamp(44.0, 76.0);
      final stepY = scoopSize * 0.30;
      // Visual stack excludes the scoop currently falling onto it.
      var displayStack = g.stacked;
      if (_falling &&
          (_fallResult == DropResult.perfect ||
              _fallResult == DropResult.good) &&
          displayStack.isNotEmpty) {
        displayStack = displayStack.sublist(0, displayStack.length - 1);
      }
      double stackTopY(int count) =>
          coneTopY - scoopSize * 0.72 - max(0, count - 1) * stepY;
      final match = !_falling && (g.perfectNext > 0 || _flavourIdx == g.needed);
      final inPerfect = _offset.abs() <= ScoopGame.perfectZone;
      final guideColor = match && inPerfect
          ? const Color(0xFF7DE85C)
          : match
              ? const Color(0xFFFFD60A)
              : Colors.white38;

      return GestureDetector(
        onTap: _drop,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Centre guide + perfect zone.
            Positioned(
              left: centreX - 1,
              top: swingY + 40,
              bottom: coneH + 4,
              child: Container(width: 2, color: guideColor.withOpacity(0.55)),
            ),
            Positioned(
              left: centreX - scoopSize * 0.62,
              top: stackTopY(displayStack.length + 1) - 6,
              child: Container(
                width: scoopSize * 1.24,
                height: scoopSize * 1.24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: guideColor, width: 2.5),
                ),
              ),
            ),
            // Pendulum arm.
            if (!_falling)
              Positioned.fill(
                child: CustomPaint(
                  painter: _ArmPainter(
                    anchor: Offset(centreX, -6),
                    scoop: Offset(centreX + _offset * swingAmp, swingY),
                  ),
                ),
              ),
            // Swinging scoop.
            if (!_falling && !g.won)
              Positioned(
                left: centreX + _offset * swingAmp - 42,
                top: swingY - 42,
                child: Column(children: [
                  _ScoopView(
                      flavour: g.perfectNext > 0 ? g.needed : _flavourIdx,
                      size: 84,
                      glow: match),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.45),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                          color:
                              match ? const Color(0xFF7DE85C) : Colors.white38,
                          width: match ? 2 : 1),
                    ),
                    child: Text(
                      g.perfectNext > 0
                          ? 'PERFECT ✨'
                          : _flavours[_flavourIdx].$1,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w900),
                    ),
                  ),
                ]),
              ),
            // Stacked scoops on the cone.
            for (var i = 0; i < displayStack.length; i++)
              Positioned(
                left: centreX - scoopSize / 2,
                top: coneTopY - scoopSize * 0.72 - i * stepY,
                child: _ScoopView(flavour: displayStack[i], size: scoopSize),
              ),
            // Cone (shakes on wrong/topple).
            Positioned(
              left: centreX - coneW / 2,
              top: coneTopY,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: _shake ? 1 : 0),
                duration: const Duration(milliseconds: 400),
                builder: (_, v, child) => Transform.translate(
                    offset: Offset(sin(v * pi * 5) * 7 * (1 - v), 0),
                    child: child),
                child: const CustomPaint(
                    size: Size(coneW, coneH), painter: _ConePainter()),
              ),
            ),
            // Falling scoop.
            if (_falling)
              AnimatedBuilder(
                animation: _fallCtrl,
                builder: (_, __) {
                  final t = Curves.easeIn.transform(_fallCtrl.value);
                  final ok = _fallResult == DropResult.perfect ||
                      _fallResult == DropResult.good;
                  final startX = centreX + _fallFrom * swingAmp;
                  final endX = ok
                      ? centreX + _fallFrom * 16
                      : centreX + _fallFrom * (swingAmp + 26);
                  final endY = ok ? stackTopY(displayStack.length + 1) : h - 52;
                  final x = startX + (endX - startX) * t;
                  final y = (swingY - 42) + (endY - (swingY - 42)) * t;
                  final squash = (!ok && t > 0.85) ? 0.55 : 1.0;
                  return Positioned(
                    left: x - 42,
                    top: y,
                    child: Transform(
                      alignment: Alignment.bottomCenter,
                      transform: Matrix4.diagonal3Values(
                          squash == 1 ? 1 : 1.35, squash, 1),
                      child: _ScoopView(flavour: _fallFlavour!, size: 84),
                    ),
                  );
                },
              ),
            // Score popup.
            if (_popup != null)
              Positioned(
                left: 0,
                right: 0,
                top: h * 0.34,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_popupKey),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1100),
                    builder: (_, v, child) => Opacity(
                      opacity: v < 0.7 ? 1 : 1 - (v - 0.7) / 0.3,
                      child: Transform.translate(
                          offset: Offset(0, -44 * v), child: child),
                    ),
                    child: Center(
                      child: Text(_popup!,
                          style: const TextStyle(
                            color: Color(0xFFFFD60A),
                            fontSize: 27,
                            fontWeight: FontWeight.w900,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 8)
                            ],
                          )),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget _dropButton(ScoopGame g) {
    final match = g.perfectNext > 0 || _flavourIdx == g.needed;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: _drop,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 64,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: match
                    ? const [Color(0xFF7DE85C), Color(0xFF2A9D4F)]
                    : const [Color(0xFFE63946), Color(0xFFB71C1C)]),
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                  color: (match
                          ? const Color(0xFF2A9D4F)
                          : const Color(0xFFB71C1C))
                      .withOpacity(0.6),
                  blurRadius: 18,
                  offset: const Offset(0, 7)),
            ],
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.arrow_downward_rounded,
                color: Colors.white, size: 32),
            const SizedBox(width: 8),
            Text(
              g.perfectNext > 0
                  ? 'DROP — PERFECT!'
                  : 'DROP ${_flavours[_flavourIdx].$1.toUpperCase()}',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1),
            ),
          ]),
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
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.14),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white30),
              ),
              child: Column(children: [
                Icon(icon, color: const Color(0xFFFFD60A), size: 23),
                const SizedBox(height: 3),
                Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        height: 1.05)),
                const Text('TEST AD',
                    style: TextStyle(
                        color: Color(0xFF2EC4B6),
                        fontSize: 9,
                        fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pauseOverlay() {
    return Container(
      color: Colors.black54,
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 36),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF5C1616), Color(0xFF3D0C0C)]),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Paused ⏸',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 18),
            _bigButton(
              label: 'RESUME',
              icon: Icons.play_arrow_rounded,
              colors: const [Color(0xFF7DE85C), Color(0xFF2A9D4F)],
              onTap: () {
                _audio.play('click');
                setState(() => _paused = false);
                _audio.resume();
              },
            ),
            const SizedBox(height: 12),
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
                const SizedBox(width: 10),
                _toggle(Icons.volume_up, 'Sound', _audio.soundOn, () {
                  setState(() => _audio.soundOn = !_audio.soundOn);
                  _savePrefs();
                }),
              ],
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton(
                onPressed: () => _startLevel(_level),
                child: const Text('Restart',
                    style: TextStyle(color: Colors.white, fontSize: 17)),
              ),
              TextButton(
                onPressed: () {
                  _timer?.cancel();
                  _swingTimer?.cancel();
                  setState(() {
                    _paused = false;
                    _screen = _Screen.home;
                  });
                },
                child: const Text('Home',
                    style: TextStyle(color: Colors.white, fontSize: 17)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _endScreen({required bool win}) {
    final g = _game!;
    final stars = g.stars;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Entrance(
              delayMs: 0,
              child: Text(win ? '🍦🎉' : '💔',
                  style: const TextStyle(fontSize: 60)),
            ),
            const SizedBox(height: 8),
            _Entrance(
              delayMs: 100,
              child: Text(win ? 'Order Complete!' : 'Game Over',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w900)),
            ),
            if (win) ...[
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 3; i++)
                  _Entrance(
                    delayMs: 250 + i * 220,
                    child: Icon(Icons.star,
                        size: 48,
                        color: i < stars
                            ? const Color(0xFFFFD60A)
                            : Colors.white24),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            _Entrance(
              delayMs: 350,
              child: Text(
                  'Score ${g.score}  •  Orders ${g.ordersDone}/${g.spec.orders}'
                  '${win ? '  •  +${20 + stars * 10} coins' : ''}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 17)),
            ),
            const SizedBox(height: 26),
            if (win)
              _bigButton(
                label: 'NEXT LEVEL',
                icon: Icons.arrow_forward_rounded,
                colors: const [Color(0xFF2EC4B6), Color(0xFF0E7C86)],
                onTap: _nextLevel,
              )
            else if (!_secondChanceUsed) ...[
              _bigButton(
                label: 'SECOND CHANCE',
                icon: Icons.favorite,
                colors: const [Color(0xFFE63946), Color(0xFFB71C1C)],
                onTap: () {
                  _rewarded('second_chance', () {
                    Backend.instance.log('second_chance', {'level': _level});
                    setState(() {
                      _secondChanceUsed = true;
                      g.secondChance();
                      _secondsLeft = max(_secondsLeft, 0) + 30;
                      _screen = _Screen.game;
                      _paused = false;
                    });
                    _audio.play('golden');
                    _startTimer();
                  });
                },
              ),
              const Padding(
                padding: EdgeInsets.only(top: 5),
                child: Text('Rewarded TEST AD • +2 hearts, +30s',
                    style: TextStyle(color: Colors.white60, fontSize: 12)),
              ),
            ],
            const SizedBox(height: 12),
            _bigButton(
              label: win ? 'REPLAY' : 'TRY AGAIN',
              icon: Icons.replay,
              colors: const [Color(0xFFB07A45), Color(0xFF5C3317)],
              onTap: () => _startLevel(_level),
            ),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton(
                onPressed: () => setState(() => _screen = _Screen.home),
                child: const Text('Home',
                    style: TextStyle(color: Colors.white, fontSize: 18)),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _screen = _Screen.moreGames);
                  MoreGamesService.instance.refresh().then((games) {
                    if (mounted) setState(() => _moreGames = games);
                  });
                },
                child: const Text('More Games',
                    style: TextStyle(color: Colors.white, fontSize: 18)),
              ),
            ]),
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
                const Color(0xFF2EC4B6)),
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
              return _Entrance(
                delayMs: min(i * 35, 700),
                child: Material(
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
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Staggered fade+rise entrance.
class _Entrance extends StatefulWidget {
  const _Entrance({required this.delayMs, required this.child});
  final int delayMs;
  final Widget child;
  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance> {
  bool _show = false;
  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _show ? 1 : 0,
      duration: const Duration(milliseconds: 420),
      child: AnimatedSlide(
        offset: _show ? Offset.zero : const Offset(0, 0.12),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title();
  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [Color(0xFFFFD9E8), Color(0xFFE63946), Color(0xFFFFD60A)],
      ).createShader(r),
      child: const Text(
        'ICE CREAM\nSTACK',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: 42,
          height: 1.02,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

/// Glossy burger ingredient layer with per-type detail.
class _ScoopView extends StatelessWidget {
  const _ScoopView(
      {required this.flavour, required this.size, this.glow = false});
  final int flavour;
  final double size;
  final bool glow;
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: glow
          ? BoxDecoration(shape: BoxShape.circle, boxShadow: [
              BoxShadow(
                  color: const Color(0xFF7DE85C).withOpacity(0.75),
                  blurRadius: 24,
                  spreadRadius: 2),
            ])
          : null,
      child: CustomPaint(
        size: Size(size, size),
        painter: _ScoopPainter(flavour),
      ),
    );
  }
}

class _MiniScoop extends StatelessWidget {
  const _MiniScoop(
      {required this.flavour,
      required this.done,
      required this.next,
      this.hinted = false});
  final int flavour;
  final bool done;
  final bool next;
  final bool hinted;
  @override
  Widget build(BuildContext context) {
    final size = next ? 38.0 : 32.0;
    return Stack(alignment: Alignment.center, children: [
      Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: hinted
                ? const Color(0xFFFFB300)
                : next
                    ? const Color(0xFFB71C1C)
                    : Colors.transparent,
            width: next ? 3 : 0,
          ),
        ),
        child: Opacity(
          opacity: done ? 0.45 : 1,
          child: CustomPaint(
              size: Size(size, size), painter: _ScoopPainter(flavour)),
        ),
      ),
      if (done)
        const Icon(Icons.check_circle, color: Color(0xFF2A9D4F), size: 20),
    ]);
  }
}

class _ScoopPainter extends CustomPainter {
  _ScoopPainter(this.flavour);
  final int flavour;

  @override
  void paint(Canvas canvas, Size size) {
    final kind = flavour % _flavours.length;
    final (_, light, dark) = _flavours[kind];
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final slabW = w * 0.96;
    final slabH = h * 0.34;
    // Soft shadow under the layer.
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx, cy + slabH * 0.62),
            width: slabW * 0.92,
            height: slabH * 0.5),
        Paint()
          ..color = Colors.black.withOpacity(0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    final slab = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: slabW, height: slabH),
        Radius.circular(slabH * 0.5));
    canvas.drawRRect(
        slab,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [light, Color.lerp(light, dark, 0.55)!, dark],
          ).createShader(slab.outerRect));
    canvas.save();
    canvas.clipRRect(slab);
    final detail = Paint()..color = dark.withOpacity(0.55);
    switch (kind) {
      case 0: // Patty: grill marks.
        for (var i = 0; i < 5; i++) {
          final x = cx - slabW * 0.36 + i * slabW * 0.18;
          canvas.drawLine(Offset(x, cy - slabH * 0.34),
              Offset(x + slabW * 0.05, cy + slabH * 0.34),
              detail..strokeWidth = slabH * 0.14);
        }
      case 1: // Cheese: melted drips.
        for (var i = 0; i < 4; i++) {
          final x = cx - slabW * 0.34 + i * slabW * 0.22;
          canvas.drawCircle(Offset(x, cy + slabH * 0.42), slabH * 0.2,
              Paint()..color = Color.lerp(light, dark, 0.3)!);
        }
      case 2: // Lettuce: ruffled edge.
        for (var i = 0; i < 7; i++) {
          final x = cx - slabW * 0.42 + i * slabW * 0.14;
          canvas.drawCircle(Offset(x, cy + slabH * 0.34), slabH * 0.24,
              Paint()..color = Color.lerp(light, dark, 0.25)!);
        }
      case 3: // Tomato: seed pockets.
        for (var i = 0; i < 5; i++) {
          final x = cx - slabW * 0.34 + i * slabW * 0.17;
          canvas.drawOval(
              Rect.fromCenter(
                  center: Offset(x, cy),
                  width: slabW * 0.07,
                  height: slabH * 0.42),
              Paint()..color = Colors.white.withOpacity(0.5));
        }
      case 4: // Onion: rings.
        for (var i = 0; i < 4; i++) {
          final x = cx - slabW * 0.32 + i * slabW * 0.21;
          canvas.drawCircle(
              Offset(x, cy),
              slabH * 0.3,
              Paint()
                ..color = Colors.white.withOpacity(0.65)
                ..style = PaintingStyle.stroke
                ..strokeWidth = slabH * 0.1);
        }
      case 5: // Egg: golden yolk.
        canvas.drawCircle(
            Offset(cx, cy),
            slabH * 0.42,
            Paint()
              ..shader = const RadialGradient(
                center: Alignment(-0.4, -0.5),
                colors: [Color(0xFFFFD60A), Color(0xFFF07F13)],
              ).createShader(
                  Rect.fromCircle(center: Offset(cx, cy), radius: slabH * 0.42)));
      case 6: // Bacon: wavy fat stripes.
        for (var r = 0; r < 2; r++) {
          final path = Path();
          for (var x = 0.0; x <= slabW; x += 6) {
            final y = cy - slabH * 0.18 + r * slabH * 0.36 +
                sin(x / slabW * pi * 4 + r) * slabH * 0.09;
            if (x == 0) {
              path.moveTo(cx - slabW / 2 + x, y);
            } else {
              path.lineTo(cx - slabW / 2 + x, y);
            }
          }
          canvas.drawPath(
              path,
              Paint()
                ..color = Colors.white.withOpacity(0.7)
                ..style = PaintingStyle.stroke
                ..strokeWidth = slabH * 0.13
                ..strokeCap = StrokeCap.round);
        }
    }
    // Glossy top highlight.
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(cx - slabW * 0.18, cy - slabH * 0.3),
          width: slabW * 0.55,
          height: slabH * 0.34),
      Paint()..color = Colors.white.withOpacity(0.45),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScoopPainter old) => old.flavour != flavour;
}

class _ConePainter extends CustomPainter {
  const _ConePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Serving plate.
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w / 2, h * 0.62), width: w * 1.5, height: h * 0.34),
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF2EC4B6), Color(0xFF0E7C86)],
          ).createShader(Rect.fromLTWH(0, 0, w, h)));
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w / 2, h * 0.58), width: w * 1.28, height: h * 0.26),
        Paint()..color = Colors.white.withOpacity(0.85));
    // Bottom bun.
    final bun = RRect.fromRectAndCorners(
        Rect.fromLTWH(w * 0.04, h * 0.1, w * 0.92, h * 0.42),
        topLeft: Radius.circular(h * 0.2),
        topRight: Radius.circular(h * 0.2),
        bottomLeft: Radius.circular(h * 0.3),
        bottomRight: Radius.circular(h * 0.3));
    canvas.drawRRect(
        bun,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF7C873), Color(0xFFD98E3B), Color(0xFFA85F1D)],
          ).createShader(bun.outerRect));
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.36, h * 0.2), width: w * 0.5, height: h * 0.12),
        Paint()..color = Colors.white.withOpacity(0.45));
    // Sesame seeds.
    final rng = Random(7);
    for (var i = 0; i < 9; i++) {
      final x = w * 0.16 + rng.nextDouble() * w * 0.68;
      final y = h * 0.16 + rng.nextDouble() * h * 0.2;
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 7, height: 4),
          Paint()..color = const Color(0xFFFFF3D6));
    }
  }

  @override
  bool shouldRepaint(_ConePainter old) => false;
}

class _ArmPainter extends CustomPainter {
  _ArmPainter({required this.anchor, required this.scoop});
  final Offset anchor;
  final Offset scoop;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
        anchor,
        scoop + const Offset(0, -34),
        Paint()
          ..color = Colors.white.withOpacity(0.65)
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(anchor + const Offset(0, 8), 7,
        Paint()..color = const Color(0xFFFFD60A));
    // Scooper claw.
    canvas.drawArc(
      Rect.fromCircle(center: scoop + const Offset(0, -30), radius: 17),
      pi * 0.15,
      pi * 0.7,
      false,
      Paint()
        ..color = const Color(0xFFD9DEE8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_ArmPainter old) => old.scoop != scoop;
}

/// Diner backdrop: ketchup-red gradient, striped awning with
/// scallops, hanging lights, bokeh, chocolate counter.
class _ParlourPainter extends CustomPainter {
  const _ParlourPainter();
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
            Color(0xFF8E2323),
            Color(0xFF3D0C0C),
            Color(0xFF2E0D0D),
          ],
        ).createShader(rect),
    );
    // Bokeh diner glow.
    final rng = Random(42);
    for (var i = 0; i < 26; i++) {
      final p =
          Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height);
      final r = 14 + rng.nextDouble() * 46;
      canvas.drawCircle(
          p,
          r,
          Paint()
            ..color = [
              const Color(0xFFFFC93C),
              const Color(0xFF2EC4B6),
              const Color(0xFFFFD60A),
            ][i % 3]
                .withOpacity(0.07));
    }
    // Awning stripes + scalloped edge.
    const stripeW = 46.0;
    for (var x = 0.0, i = 0; x < size.width; x += stripeW, i++) {
      final color =
          i.isEven ? const Color(0xFFD62828) : const Color(0xFFFFF3D6);
      canvas.drawRect(Rect.fromLTWH(x, 0, stripeW, 44), Paint()..color = color);
      canvas.drawCircle(
          Offset(x + stripeW / 2, 44), stripeW / 2, Paint()..color = color);
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 6),
        Paint()..color = Colors.black.withOpacity(0.18));
    // Hanging string lights.
    final wire = Paint()
      ..color = Colors.white.withOpacity(0.35)
      ..strokeWidth = 1.6;
    for (var row = 0; row < 2; row++) {
      final y = 86.0 + row * 54;
      final path = Path()..moveTo(0, y);
      for (var x = 0.0; x <= size.width; x += 20) {
        path.lineTo(x, y + sin(x / size.width * pi * 3 + row) * 9);
      }
      canvas.drawPath(path, wire..style = PaintingStyle.stroke);
      for (var i = 0; i < 9; i++) {
        final x = (i + 0.5) * size.width / 9;
        final ly = y + sin(x / size.width * pi * 3 + row) * 9 + 7;
        canvas.drawCircle(
            Offset(x, ly),
            9,
            Paint()
              ..color = const Color(0xFFFFD60A).withOpacity(0.22)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawCircle(
            Offset(x, ly), 3.6, Paint()..color = const Color(0xFFFFE9A8));
      }
    }
    // Teal diner counter at the bottom.
    final counterY = size.height - 74;
    canvas.drawRect(
      Rect.fromLTWH(0, counterY, size.width, 74),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0E7C86), Color(0xFF073B40)],
        ).createShader(Rect.fromLTWH(0, counterY, size.width, 74)),
    );
    canvas.drawRect(Rect.fromLTWH(0, counterY, size.width, 7),
        Paint()..color = const Color(0xFFFFC93C).withOpacity(0.85));
  }

  @override
  bool shouldRepaint(_ParlourPainter old) => false;
}

class _Particle {
  _Particle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    required this.size,
  });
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
  bool shouldRepaint(_ParticlePainter old) => true;
}
