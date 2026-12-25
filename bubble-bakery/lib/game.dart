// Bubble Bakery UI: splash, home, how-to-play, more-games,
// bubble-shooter board, win/lose end screens. Cream / blush / mint
// patisserie theme, glossy pastry bubbles, staggered entrance,
// confetti, aim guide with wall bounce.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'bakery.dart';
import 'more_games.dart';
import 'push.dart';

const _cream = Color(0xFFFFF3E2);
const _blush = Color(0xFFFFD9E4);
const _choco = Color(0xFF5B3427);
const _pink = Color(0xFFFF5C8A);
const _mint = Color(0xFF2ED3A6);
const _gold = Color(0xFFFFB62E);

/// Glossy pastry bubble colours (flavour index order in bakery.dart).
const _flavours = <Color>[
  Color(0xFFFF5C8A), // strawberry
  Color(0xFF2ED3A6), // mint
  Color(0xFFFFC93C), // lemon
  Color(0xFF4A8DFF), // blueberry
  Color(0xFF9B6BFF), // grape
  Color(0xFF9A5B33), // cocoa
];
const _flavourIcons = <IconData>[
  Icons.favorite,
  Icons.eco,
  Icons.wb_sunny,
  Icons.circle,
  Icons.bubble_chart,
  Icons.cookie,
];

enum _Screen { splash, home, howTo, moreGames, playing }

enum _ShotKind { normal, rainbow, bomb }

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
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  int _selectedLevel = 1;
  int _bestScore = 0;
  int _bestLevel = 1;
  int _coins = 0;

  // --- current game ---
  BakeryBoard? _board;
  final Random _rng = Random();
  int _level = 1;
  int _score = 0;
  int _combo = 0;
  DateTime? _lastPopAt;
  int _poppedTotal = 0;
  int _secondsLeft = 0;
  int _totalSeconds = 1;
  int _shotsSinceDescend = 0;
  int _current = 0;
  int _next = 1;
  _ShotKind _shotKind = _ShotKind.normal;
  bool _aimGuide = false;
  double _aimAngle = 0; // radians from vertical, -1.25..1.25
  bool _aiming = false;
  Offset? _projectile; // board units (bubble diameter = 1)
  Offset _velocity = Offset.zero;
  Timer? _flight;
  Set<(int, int)> _popping = {};
  bool _resolving = false;
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  Timer? _timer;
  final List<({int id, String text, double x, double y})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _popAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.instance.foregroundMessage.addListener(_onPush);
    _loadPrefs();
    Future.delayed(const Duration(milliseconds: 1900), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
      }
    });
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    if (msg == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(pushToastText(
          title: msg.notification?.title,
          body: msg.notification?.body,
          data: msg.data)),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Background/inactive: music AND sfx stop. Resume music only if
    // the music toggle is on. Timer/flight pause too (fair play).
    if (state == AppLifecycleState.resumed) {
      _inForeground = true;
      if (_musicOn) _music.play();
    } else {
      _inForeground = false;
      _music.pause();
      for (final p in _sfxPool) {
        p.pause();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _flight?.cancel();
    _boardAnim.dispose();
    _pulseAnim.dispose();
    _confettiAnim.dispose();
    _popAnim.dispose();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    if (!mounted) return;
    setState(() {
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
      _bestScore = prefs.getInt('best_score') ?? 0;
      _bestLevel = prefs.getInt('best_level') ?? 1;
      _coins = prefs.getInt('coins') ?? 0;
      _selectedLevel = _bestLevel;
    });
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _bestLevel});
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setBool('music', _musicOn);
    await prefs.setBool('sound', _soundOn);
    await prefs.setInt('best_score', _bestScore);
    await prefs.setInt('best_level', _bestLevel);
    await prefs.setInt('coins', _coins);
  }

  void _playSfx(String name) {
    if (!_soundOn || !_inForeground) return;
    final player = _sfxPool[_sfxNext++ % _sfxPool.length];
    () async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.setVolume(0.95);
        await player.play();
      } catch (_) {}
    }();
  }

  void _toggleMusic() {
    setState(() => _musicOn = !_musicOn);
    if (_musicOn && _inForeground) {
      _music.play();
    } else {
      _music.pause();
    }
    _savePrefs();
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        p.pause();
      }
    } else {
      _playSfx('click');
    }
    _savePrefs();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 1700),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 64),
    ));
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    final board = buildBoard(level);
    _timer?.cancel();
    _flight?.cancel();
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _board = board;
      _score = 0;
      _combo = 0;
      _lastPopAt = null;
      _poppedTotal = 0;
      _secondsLeft = board.spec.seconds;
      _totalSeconds = board.spec.seconds;
      _shotsSinceDescend = 0;
      _current = nextFlavour(board, _rng);
      _next = nextFlavour(board, _rng);
      _shotKind = _ShotKind.normal;
      _aimGuide = false;
      _aimAngle = 0;
      _aiming = false;
      _projectile = null;
      _popping = {};
      _resolving = false;
      _ended = false;
      _won = false;
      _loseReason = '';
      _secondChanceUsed = false;
      _popups.clear();
    });
    _boardAnim.forward(from: 0);
    _playSfx('levelup');
    Backend.instance.log('game_start', {'level': level});
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _ended || !_inForeground || _adBusy) return;
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 5 && _secondsLeft > 0) _playSfx('click');
      if (_secondsLeft <= 0) {
        _lose('Time up! The bakery shelf is still full.');
      }
    });
  }

  void _lose(String reason) {
    if (_ended) return;
    _flight?.cancel();
    setState(() {
      _ended = true;
      _won = false;
      _loseReason = reason;
      _projectile = null;
    });
    _playSfx('lose');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
  }

  void _win() {
    final bonus = _secondsLeft * 10;
    final coinGain = 20 + _level * 2;
    setState(() {
      _score += bonus;
      _coins += coinGain;
      _ended = true;
      _won = true;
    });
    if (_score > _bestScore) _bestScore = _score;
    if (_level + 1 > _bestLevel) _bestLevel = _level + 1;
    _savePrefs();
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _bestLevel});
    _confettiAnim.forward(from: 0);
    _playSfx('win');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    Backend.instance.log('level_up', {'level': _level + 1});
  }

  void _nextLevel() {
    _playSfx('click');
    final next = _level + 1;
    // Interstitial every 10 levels (after clearing 10, 20, 30...).
    if (_level % 10 == 0) {
      setState(() => _adBusy = true);
      Ads.instance.showInterstitial(() {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  Offset get _shooterPos {
    final board = _board!;
    return Offset(board.cols / 2 + 0.25, board.spec.maxRows * 0.87 + 1.15);
  }

  void _shoot() {
    final board = _board;
    if (board == null || _ended || _adBusy || _resolving) return;
    if (_projectile != null) return;
    const speed = 15.0; // board units per second
    setState(() {
      _projectile = _shooterPos;
      _velocity = Offset(sin(_aimAngle) * speed, -cos(_aimAngle) * speed);
      _aiming = false;
    });
    _playSfx('shoot');
    _flight?.cancel();
    _flight = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || _ended || !_inForeground) return;
      _stepFlight(0.016);
    });
  }

  void _stepFlight(double dt) {
    final board = _board!;
    var pos = _projectile!;
    var vel = _velocity;
    pos = pos + vel * dt;
    final maxX = board.cols + 0.5 - 0.5;
    if (pos.dx < 0.5) {
      pos = Offset(1.0 - pos.dx, pos.dy);
      vel = Offset(-vel.dx, vel.dy);
    } else if (pos.dx > maxX) {
      pos = Offset(2 * maxX - pos.dx, pos.dy);
      vel = Offset(-vel.dx, vel.dy);
    }
    _velocity = vel;
    if (projectileHits(board, pos.dx, pos.dy)) {
      _flight?.cancel();
      _land(pos);
      return;
    }
    setState(() => _projectile = pos);
  }

  void _land(Offset pos) {
    final board = _board!;
    final cell = landingCell(board, pos.dx, pos.dy);
    setState(() {
      _projectile = null;
      _resolving = true;
    });
    if (cell == null) {
      _afterShot(
          const ShotResult(popped: {}, dropped: {}, placed: true), pos);
      return;
    }
    final (r, c) = cell;
    final result = switch (_shotKind) {
      _ShotKind.bomb => resolveBomb(board, r, c),
      _ShotKind.rainbow => resolveShot(board, r, c, _current, wild: true),
      _ShotKind.normal => resolveShot(board, r, c, _current),
    };
    if (result.totalCleared > 0) {
      // Pop animation first; score/combo land AFTER it.
      setState(() => _popping = {...result.popped, ...result.dropped});
      _popAnim.forward(from: 0);
      _playSfx(_shotKind == _ShotKind.bomb ? 'bomb' : 'match');
    } else {
      _playSfx('select');
    }
    Future.delayed(const Duration(milliseconds: 400), () {
      if (!mounted || _ended) return;
      _afterShot(result, pos);
    });
  }

  void _afterShot(ShotResult result, Offset pos) {
    final board = _board!;
    setState(() {
      _popping = {};
      _resolving = false;
      _shotKind = _ShotKind.normal;
    });
    if (result.totalCleared > 0) {
      final now = DateTime.now();
      final sinceLast = _lastPopAt == null
          ? 99.0
          : now.difference(_lastPopAt!).inMilliseconds / 1000.0;
      final combo = _combo == 0 ? 1 : nextCombo(_combo, sinceLast);
      _lastPopAt = now;
      final gained =
          popScore(result.popped.length, result.dropped.length, combo);
      setState(() {
        _combo = combo;
        _score += gained;
        _poppedTotal += result.totalCleared;
        _shotsSinceDescend = 0;
        _popups.add((
          id: _popupSeq++,
          text: combo > 1 ? '+$gained  COMBO x$combo' : '+$gained',
          x: pos.dx,
          y: pos.dy,
        ));
      });
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) {
          setState(() => _popups.removeWhere((p) => p.id < _popupSeq - 2));
        }
      });
    } else {
      setState(() {
        _combo = 0;
        _shotsSinceDescend++;
      });
      if (_shotsSinceDescend >= board.spec.descendEvery) {
        _shotsSinceDescend = 0;
        final crossed = descendRow(board);
        _playSfx('wrong');
        setState(() {});
        if (crossed) {
          _lose('The bubbles crossed the counter line!');
          return;
        }
        _toast('New row! Pop bubbles to stop the shelf sinking.');
      }
    }
    setState(() {
      _current = _next;
      _next = nextFlavour(board, _rng);
      if (board.bubbleCount > 0 &&
          !board.presentFlavours.contains(_current)) {
        _current = nextFlavour(board, _rng);
      }
    });
    if (_poppedTotal >= board.spec.targetPops || board.bubbleCount == 0) {
      _win();
    } else if (board.crossedDanger) {
      _lose('The bubbles crossed the counter line!');
    }
  }

  // ---------------- power-ups (rewarded TEST ads) ----------------

  void _powerUp(String kind) {
    if (_ended || _adBusy || _resolving || _projectile != null) return;
    _playSfx('click');
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('powerup', {'kind': kind, 'level': _level});
        switch (kind) {
          case 'guide':
            setState(() => _aimGuide = true);
            _playSfx('hint');
            _toast('Aim Guide on! Long dotted line shows the bounce.');
          case 'rainbow':
            setState(() => _shotKind = _ShotKind.rainbow);
            _playSfx('rainbow');
            _toast('Rainbow bubble loaded! It matches any flavour.');
          case 'bomb':
            setState(() => _shotKind = _ShotKind.bomb);
            _playSfx('rainbow');
            _toast('Bomb bubble loaded! Shoot to blast a cluster.');
          case 'time':
            setState(() {
              _secondsLeft += 30;
              _totalSeconds += 30;
            });
            _playSfx('hint');
            _toast('+30 seconds!');
        }
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun.');
      },
    );
  }

  void _secondChance() {
    if (_adBusy || _secondChanceUsed) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        final board = _board!;
        final cleared = clearBottomRows(board, 3);
        setState(() {
          _adBusy = false;
          _secondChanceUsed = true;
          _ended = false;
          _won = false;
          _secondsLeft = max(_secondsLeft, 0) + 30;
          _totalSeconds += 30;
          _shotsSinceDescend = 0;
          _poppedTotal += cleared;
          _current = nextFlavour(board, _rng);
          _next = nextFlavour(board, _rng);
        });
        _playSfx('levelup');
        Backend.instance.log('second_chance', {'level': _level});
        _toast('Second chance! Bottom rows cleared, +30s.');
        if (_poppedTotal >= board.spec.targetPops ||
            board.bubbleCount == 0) {
          _win();
        }
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun.');
      },
    );
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_cream, _blush, Color(0xFFFFC7D6)],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _BackdropPainter())),
              Column(
                children: [
                  Expanded(child: _buildScreen()),
                  const BannerAdBox(),
                ],
              ),
              if (_adBusy) _adOverlay(),
              if (_ended && _screen == _Screen.playing) _endOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScreen() {
    return switch (_screen) {
      _Screen.splash => _splash(),
      _Screen.home => _home(),
      _Screen.howTo => _howTo(),
      _Screen.moreGames => _moreGames(),
      _Screen.playing => _playing(),
    };
  }

  Widget _logo({double width = 230}) {
    return Image.asset('assets/logo.png',
        width: width, height: width, fit: BoxFit.contain);
  }

  Widget _splash() {
    return GestureDetector(
      onTap: () => setState(() => _screen = _Screen.home),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: _logo(width: 250),
            ),
            const SizedBox(height: 8),
            const Text('BUBBLE BAKERY',
                style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                    color: _choco)),
            const Text('Aim • Pop • Yum!',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _pink)),
            const SizedBox(height: 26),
            const SizedBox(
              width: 120,
              child: LinearProgressIndicator(
                  color: _pink, backgroundColor: Colors.white54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.85),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.5), width: 1.5),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                fontWeight: FontWeight.w800, color: _choco)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, List<Color> colors,
      VoidCallback onTap,
      {String? sub}) {
    return GestureDetector(
      onTap: () {
        _playSfx('click');
        onTap();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.45),
                blurRadius: 14,
                offset: const Offset(0, 6))
          ],
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.28),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white70, width: 1.5),
            ),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        fontStyle: FontStyle.italic,
                        color: Colors.white)),
                if (sub != null)
                  Text(sub,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.white, size: 30),
        ]),
      ),
    );
  }

  Widget _toggle(String label, IconData icon, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.white54,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
                color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? icon : Icons.volume_off,
              size: 20, color: on ? _pink : Colors.grey),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: on ? _choco : Colors.grey)),
        ]),
      ),
    );
  }

  Widget _home() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _pill(Icons.emoji_events, 'Best: $_bestScore', _gold),
              _pill(Icons.monetization_on, '$_coins', _gold),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, child) => Transform.scale(
                scale: 1 + _pulseAnim.value * 0.025, child: child),
            child: _logo(width: 190),
          ),
          const Text('BUBBLE BAKERY',
              style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                  color: _choco)),
          const Text('AIM  •  POP  •  YUM!',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                  color: _pink)),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.9),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 10,
                    offset: Offset(0, 4))
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: _selectedLevel > 1
                      ? () => setState(() => _selectedLevel--)
                      : null,
                  icon: const Icon(Icons.remove_circle, color: _pink),
                ),
                Column(children: [
                  Text('Level $_selectedLevel',
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: _choco)),
                  Text(
                      'Pop ${levelSpec(_selectedLevel).targetPops} bubbles',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: _pink)),
                ]),
                IconButton(
                  onPressed: () => setState(() => _selectedLevel++),
                  icon: const Icon(Icons.add_circle, color: _mint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _bigButton('PLAY', Icons.play_arrow,
              const [Color(0xFFFF8FB1), _pink],
              () => _startLevel(_selectedLevel),
              sub: 'Level $_selectedLevel — drag, aim, pop!'),
          const SizedBox(height: 12),
          _bigButton('More Games', Icons.sports_esports,
              const [Color(0xFF5CC8FF), Color(0xFF2E7DE0)],
              () => setState(() => _screen = _Screen.moreGames),
              sub: 'Amader baki game gulo dekhen'),
          const SizedBox(height: 12),
          _bigButton('How to Play', Icons.help_outline,
              const [Color(0xFF57E6C0), Color(0xFF12B981)],
              () => setState(() => _screen = _Screen.howTo)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _toggle('Music', Icons.music_note, _musicOn, _toggleMusic),
              const SizedBox(width: 12),
              _toggle('Sound', Icons.volume_up, _soundOn, _toggleSound),
            ],
          ),
        ],
      ),
    );
  }

  Widget _howTo() {
    const rows = [
      (Icons.touch_app, 'Drag to aim, release to shoot. The dotted line shows the path — bubbles bounce off the walls!'),
      (Icons.bubble_chart, 'Match 3 or more same-flavour bubbles to pop them. Floating bubbles drop for double points.'),
      (Icons.trending_down, 'Miss too many shots and a new row sinks down. Do not let bubbles cross the red counter line!'),
      (Icons.timer, 'Pop the target number of bubbles before time runs out. Quick pops build your COMBO multiplier.'),
      (Icons.card_giftcard, 'Aim Guide, Rainbow, Bomb and +30s power-ups unlock with a rewarded test ad.'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: _choco),
            ),
            const Text('How to Play',
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: _choco)),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              children: [
                for (final (icon, text) in rows)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.92),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(children: [
                      CircleAvatar(
                          backgroundColor: _blush,
                          child: Icon(icon, color: _pink)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(text,
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: _choco))),
                    ]),
                  ),
              ],
            ),
          ),
          _bigButton('PLAY', Icons.play_arrow,
              const [Color(0xFFFF8FB1), _pink],
              () => _startLevel(_selectedLevel)),
        ],
      ),
    );
  }

  Widget _moreGames() {
    return FutureBuilder<List<MoreGame>>(
      future: MoreGamesService.instance.refresh(),
      builder: (context, snapshot) {
        final games = snapshot.data ?? kMoreGames;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            children: [
              Row(children: [
                IconButton(
                  onPressed: () => setState(() => _screen = _Screen.home),
                  icon: const Icon(Icons.arrow_back, color: _choco),
                ),
                const Text('More Games',
                    style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: _choco)),
                const Spacer(),
                _pill(Icons.sports_esports, '${games.length} games', _pink),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: games.length,
                  itemBuilder: (_, i) => _gameBox(games[i]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _gameBox(MoreGame game) {
    return GestureDetector(
      onTap: () async {
        _playSfx('click');
        Backend.instance.log('more_games_click', {'game': game.name});
        final uri = Uri.parse(game.storeUrl);
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {
          _toast('Play Store khola jayni.');
        }
      },
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: game.colors),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                      color: game.colors.last.withOpacity(0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 5))
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 6,
                    left: 10,
                    right: 10,
                    child: Container(
                      height: 22,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Center(
                    child: Icon(moreGameSymbol(game),
                        size: 46, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(game.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: _choco)),
        ],
      ),
    );
  }

  Widget _playing() {
    final board = _board!;
    final spec = board.spec;
    final progress =
        (_poppedTotal / spec.targetPops).clamp(0.0, 1.0).toDouble();
    final timeFrac =
        (_secondsLeft / _totalSeconds).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  _timer?.cancel();
                  _flight?.cancel();
                  setState(() {
                    _screen = _Screen.home;
                    _ended = false;
                    _projectile = null;
                  });
                },
                icon: const Icon(Icons.home, color: _choco),
              ),
              _pill(Icons.star, '$_score', _gold),
              const Spacer(),
              _pill(Icons.flag, 'Level $_level', _pink),
              const Spacer(),
              _pill(Icons.timer,
                  '${_secondsLeft ~/ 60}:${(_secondsLeft % 60).toString().padLeft(2, '0')}',
                  _secondsLeft <= 10 ? Colors.red : _mint),
            ],
          ),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 12,
                  color: _pink,
                  backgroundColor: Colors.white70,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('$_poppedTotal/${spec.targetPops} popped',
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: _choco)),
            if (_combo > 1) ...[
              const SizedBox(width: 8),
              _pill(Icons.local_fire_department, 'COMBO x$_combo', _gold),
            ],
          ]),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: timeFrac,
              minHeight: 6,
              color: _secondsLeft <= 10 ? Colors.red : _mint,
              backgroundColor: Colors.white54,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(child: _boardArea()),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _powerButton(Icons.alt_route, 'Aim Guide', 'guide',
                  active: _aimGuide),
              _powerButton(Icons.palette, 'Rainbow', 'rainbow',
                  active: _shotKind == _ShotKind.rainbow),
              _powerButton(Icons.flash_on, 'Bomb', 'bomb',
                  active: _shotKind == _ShotKind.bomb),
              _powerButton(Icons.timer_outlined, '+30s', 'time'),
            ],
          ),
          const Text('Power-ups: rewarded TEST ad',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _choco)),
        ],
      ),
    );
  }

  Widget _powerButton(IconData icon, String label, String kind,
      {bool active = false}) {
    return GestureDetector(
      onTap: () => _powerUp(kind),
      child: Container(
        width: 76,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: active
                  ? const [Color(0xFFFFD76B), _gold]
                  : const [Colors.white, Color(0xFFFFEAF1)]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: active ? Colors.white : _blush, width: 2),
          boxShadow: const [
            BoxShadow(
                color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
          ],
        ),
        child: Column(children: [
          Icon(icon, color: _pink, size: 24),
          Text(label,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _choco)),
          const Text('▶ AD',
              style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  color: _mint)),
        ]),
      ),
    );
  }

  Widget _boardArea() {
    final board = _board!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final boardW = board.cols + 0.5;
        final boardH = board.spec.maxRows * 0.87 + 2.0;
        final unit = min(constraints.maxWidth / boardW,
            constraints.maxHeight / boardH);
        final w = boardW * unit;
        final h = boardH * unit;
        return Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => _updateAim(d.localPosition, unit),
            onPanUpdate: (d) => _updateAim(d.localPosition, unit),
            onPanEnd: (_) {
              if (_aiming) _shoot();
            },
            onTapDown: (d) => _updateAim(d.localPosition, unit),
            child: SizedBox(
              width: w,
              height: h,
              child: AnimatedBuilder(
                animation: Listenable.merge([_boardAnim, _popAnim]),
                builder: (_, __) => CustomPaint(
                  size: Size(w, h),
                  painter: _BoardPainter(
                    board: board,
                    unit: unit,
                    entrance: _boardAnim.value,
                    popping: _popping,
                    popT: _popAnim.value,
                    projectile: _projectile,
                    projectileFlavour: _current,
                    shotKind: _shotKind,
                    nextFlavour: _next,
                    shooter: _shooterPos,
                    aimAngle: _aimAngle,
                    aiming: _aiming,
                    aimGuide: _aimGuide,
                    popups: _popups,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _updateAim(Offset local, double unit) {
    if (_ended || _adBusy || _resolving || _projectile != null) return;
    final shooter = _shooterPos;
    final dx = local.dx / unit - shooter.dx;
    final dy = shooter.dy - local.dy / unit;
    if (dy < 0.4) return; // must aim upward
    setState(() {
      _aimAngle = atan2(dx, dy).clamp(-1.25, 1.25).toDouble();
      _aiming = true;
    });
  }

  Widget _adOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black54,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 14),
              Text('Test ad load hocche...',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _endOverlay() {
    final stars = !_won
        ? 0
        : (_secondsLeft > _totalSeconds * 0.4
            ? 3
            : (_secondsLeft > _totalSeconds * 0.15 ? 2 : 1));
    return Positioned.fill(
      child: Container(
        color: Colors.black45,
        child: Stack(
          children: [
            if (_won)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _confettiAnim,
                  builder: (_, __) => CustomPaint(
                      painter: _ConfettiPainter(_confettiAnim.value)),
                ),
              ),
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Colors.white, Color(0xFFFFEAF1)]),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(
                        color: Colors.black26,
                        blurRadius: 24,
                        offset: Offset(0, 10))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_won ? Icons.emoji_events : Icons.heart_broken,
                        size: 58, color: _won ? _gold : _pink),
                    const SizedBox(height: 6),
                    Text(_won ? 'Level $_level Complete!' : 'Oh no!',
                        style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            color: _choco)),
                    if (_won)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Icon(Icons.star,
                                size: 38,
                                color: i < stars ? _gold : Colors.grey[300]),
                        ],
                      )
                    else
                      Text(_loseReason,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, color: _choco)),
                    const SizedBox(height: 10),
                    Text('Score: $_score   •   Popped: $_poppedTotal',
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: _choco)),
                    Text('Best: $_bestScore   •   Coins: $_coins',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: _pink)),
                    const SizedBox(height: 18),
                    if (_won)
                      _bigButton('NEXT LEVEL', Icons.skip_next,
                          const [Color(0xFFFF8FB1), _pink], _nextLevel)
                    else if (!_secondChanceUsed) ...[
                      _bigButton('Second Chance ▶ AD', Icons.favorite,
                          const [Color(0xFF57E6C0), Color(0xFF12B981)],
                          _secondChance,
                          sub: 'Clear bottom rows + 30s'),
                      const SizedBox(height: 10),
                      _bigButton('Try Again', Icons.replay,
                          const [Color(0xFFFF8FB1), _pink],
                          () => _startLevel(_level)),
                    ] else
                      _bigButton('Try Again', Icons.replay,
                          const [Color(0xFFFF8FB1), _pink],
                          () => _startLevel(_level)),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _ended = false;
                            _screen = _Screen.home;
                          }),
                          icon: const Icon(Icons.home, color: _choco),
                          label: const Text('Home',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _choco)),
                        ),
                        if (_won)
                          TextButton.icon(
                            onPressed: () => _startLevel(_level),
                            icon: const Icon(Icons.replay, color: _choco),
                            label: const Text('Replay',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: _choco)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- painters ----------------

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    for (var i = 0; i < 26; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 8 + rng.nextDouble() * 26;
      final paint = Paint()
        ..color = Colors.white.withOpacity(0.16)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), r, paint);
      canvas.drawCircle(Offset(x - r * 0.35, y - r * 0.35), r * 0.28,
          Paint()..color = Colors.white.withOpacity(0.35));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

void _drawBubble(Canvas canvas, Offset centre, double radius, int flavour,
    {double scale = 1, bool rainbow = false, bool bomb = false}) {
  final r = radius * scale;
  if (r <= 0) return;
  final base = bomb
      ? const Color(0xFF3A2A33)
      : (rainbow ? const Color(0xFFFFFFFF) : _flavours[flavour]);
  // Shadow
  canvas.drawCircle(centre + Offset(0, r * 0.14), r,
      Paint()..color = Colors.black.withOpacity(0.16));
  // Body with radial gloss
  final rect = Rect.fromCircle(center: centre, radius: r);
  final body = Paint()
    ..shader = RadialGradient(
      center: const Alignment(-0.35, -0.4),
      radius: 1.1,
      colors: [
        Color.lerp(base, Colors.white, 0.55)!,
        base,
        Color.lerp(base, Colors.black, 0.22)!,
      ],
      stops: const [0, 0.55, 1],
    ).createShader(rect);
  canvas.drawCircle(centre, r, body);
  if (rainbow) {
    for (var i = 0; i < _flavours.length; i++) {
      canvas.drawArc(
          rect.deflate(r * 0.18),
          i * pi / 3,
          pi / 3,
          false,
          Paint()
            ..color = _flavours[i]
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.3);
    }
  }
  // Frosting swirl ring + flavour glyph
  canvas.drawCircle(
      centre,
      r * 0.62,
      Paint()
        ..color = Colors.white.withOpacity(0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.16);
  final glyph = bomb
      ? Icons.flash_on
      : (rainbow ? Icons.palette : _flavourIcons[flavour]);
  final tp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(glyph.codePoint),
      style: TextStyle(
        fontSize: r * 0.95,
        fontFamily: glyph.fontFamily,
        package: glyph.fontPackage,
        color: Colors.white.withOpacity(0.95),
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
  // Gloss highlight
  canvas.drawOval(
      Rect.fromCenter(
          center: centre + Offset(-r * 0.38, -r * 0.45),
          width: r * 0.55,
          height: r * 0.32),
      Paint()..color = Colors.white.withOpacity(0.75));
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({
    required this.board,
    required this.unit,
    required this.entrance,
    required this.popping,
    required this.popT,
    required this.projectile,
    required this.projectileFlavour,
    required this.shotKind,
    required this.nextFlavour,
    required this.shooter,
    required this.aimAngle,
    required this.aiming,
    required this.aimGuide,
    required this.popups,
  });
  final BakeryBoard board;
  final double unit;
  final double entrance;
  final Set<(int, int)> popping;
  final double popT;
  final Offset? projectile;
  final int projectileFlavour;
  final _ShotKind shotKind;
  final int nextFlavour;
  final Offset shooter;
  final double aimAngle;
  final bool aiming;
  final bool aimGuide;
  final List<({int id, String text, double x, double y})> popups;

  Offset _px(double x, double y) => Offset(x * unit, y * unit);

  @override
  void paint(Canvas canvas, Size size) {
    // Shelf frame
    final frame = RRect.fromRectAndRadius(
        Offset.zero & size, const Radius.circular(22));
    canvas.drawRRect(
        frame, Paint()..color = Colors.white.withOpacity(0.45));
    canvas.drawRRect(
        frame,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
    // Danger line
    final dangerY = (board.spec.maxRows - 1) * 0.87 * unit;
    final dash = Paint()
      ..color = Colors.red.withOpacity(0.65)
      ..strokeWidth = 2.5;
    for (var x = 8.0; x < size.width - 8; x += 18) {
      canvas.drawLine(
          Offset(x, dangerY), Offset(min(x + 10, size.width - 8), dangerY),
          dash);
    }
    // Bubbles (staggered entrance by row)
    for (var r = 0; r < board.rows; r++) {
      final rowT = ((entrance * 1.6) - r * 0.06).clamp(0.0, 1.0);
      for (var c = 0; c < board.cols; c++) {
        final flavour = board.grid[r][c];
        if (flavour < 0) continue;
        final (cx, cy) = cellCentre(r, c);
        var scale = Curves.easeOutBack.transform(rowT.toDouble());
        if (popping.contains((r, c))) {
          scale *= 1 + popT * 0.7;
          if (popT > 0.55) scale *= (1 - (popT - 0.55) / 0.45);
        }
        _drawBubble(canvas, _px(cx, cy), unit * 0.48, flavour,
            scale: scale);
        if (popping.contains((r, c))) {
          // Sparkle burst
          final spark = Paint()
            ..color = _gold.withOpacity(1 - popT)
            ..strokeWidth = 2.5;
          for (var i = 0; i < 6; i++) {
            final a = i * pi / 3 + popT;
            final from = _px(cx, cy) +
                Offset(cos(a), sin(a)) * unit * (0.3 + popT * 0.35);
            final to = _px(cx, cy) +
                Offset(cos(a), sin(a)) * unit * (0.45 + popT * 0.45);
            canvas.drawLine(from, to, spark);
          }
        }
      }
    }
    // Aim guide (dotted, with wall bounce when Aim Guide is on)
    if (aiming && projectile == null) {
      _drawAim(canvas);
    }
    // Shooter base (cupcake stand)
    final sp = _px(shooter.dx, shooter.dy);
    canvas.drawOval(
        Rect.fromCenter(
            center: sp + Offset(0, unit * 0.55),
            width: unit * 1.7,
            height: unit * 0.5),
        Paint()..color = _choco.withOpacity(0.85));
    canvas.drawOval(
        Rect.fromCenter(
            center: sp + Offset(0, unit * 0.48),
            width: unit * 1.45,
            height: unit * 0.38),
        Paint()..color = _gold);
    // Cannon barrel toward aim
    final dir = Offset(sin(aimAngle), -cos(aimAngle));
    canvas.drawLine(
        sp,
        sp + dir * unit * 0.85,
        Paint()
          ..color = _choco
          ..strokeWidth = unit * 0.3
          ..strokeCap = StrokeCap.round);
    // Loaded bubble + next bubble
    if (projectile == null) {
      _drawBubble(canvas, sp, unit * 0.48, projectileFlavour,
          rainbow: shotKind == _ShotKind.rainbow,
          bomb: shotKind == _ShotKind.bomb);
    }
    final nextPos = _px(shooter.dx + 1.7, shooter.dy + 0.25);
    _drawBubble(canvas, nextPos, unit * 0.34, nextFlavour);
    final tp = TextPainter(
      text: const TextSpan(
          text: 'NEXT',
          style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w900,
              color: _choco)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, nextPos + Offset(-tp.width / 2, unit * 0.42));
    // Projectile
    if (projectile != null) {
      _drawBubble(canvas, _px(projectile!.dx, projectile!.dy),
          unit * 0.48, projectileFlavour,
          rainbow: shotKind == _ShotKind.rainbow,
          bomb: shotKind == _ShotKind.bomb);
    }
    // Score popups
    for (final p in popups) {
      final tp2 = TextPainter(
        text: TextSpan(
            text: p.text,
            style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: _choco,
                shadows: [Shadow(color: Colors.white, blurRadius: 6)])),
        textDirection: TextDirection.ltr,
      )..layout();
      tp2.paint(canvas, _px(p.x, p.y) - Offset(tp2.width / 2, 30));
    }
  }

  void _drawAim(Canvas canvas) {
    var pos = shooter;
    var dir = Offset(sin(aimAngle), -cos(aimAngle));
    final maxX = board.cols + 0.5 - 0.5;
    final totalSteps = aimGuide ? 90 : 26;
    final paint = Paint()..color = _pink.withOpacity(0.85);
    for (var i = 0; i < totalSteps; i++) {
      pos = pos + dir * 0.22;
      if (pos.dx < 0.5) {
        pos = Offset(1.0 - pos.dx, pos.dy);
        dir = Offset(-dir.dx, dir.dy);
      } else if (pos.dx > maxX) {
        pos = Offset(2 * maxX - pos.dx, pos.dy);
        dir = Offset(-dir.dx, dir.dy);
      }
      if (pos.dy < 0.5) break;
      if (i % 2 == 0) {
        canvas.drawCircle(_px(pos.dx, pos.dy), aimGuide ? 4.5 : 4, paint);
      }
      if (aimGuide && projectileHits(board, pos.dx, pos.dy)) {
        canvas.drawCircle(
            _px(pos.dx, pos.dy),
            unit * 0.48,
            Paint()
              ..color = _pink.withOpacity(0.35)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3);
        break;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => true;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(42);
    const colors = [_pink, _mint, _gold, Color(0xFF4A8DFF), Color(0xFF9B6BFF)];
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.5 + rng.nextDouble() * 0.8;
      final y = ((rng.nextDouble() + t * speed) % 1.1) * size.height;
      final paint = Paint()
        ..color = colors[i % colors.length]
            .withOpacity((1 - t * 0.6).clamp(0.0, 1.0));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rng.nextDouble() * pi + t * 6);
      canvas.drawRect(const Rect.fromLTWH(-5, -3, 10, 6), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}
