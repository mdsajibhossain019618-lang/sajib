// Honeycomb Harvest UI: splash, home, level select, how-to-play,
// more-games, 7x8 hex harvest board, pause, win/lose end screens.
// Premium amber / cream / green bee-meadow theme, glossy hex combs,
// pop + shake + confetti animations. No dashboard in app.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'honeycomb.dart';
import 'more_games.dart';
import 'push.dart';

const _cream = Color(0xFFFFF6E0);
const _honey = Color(0xFFF59A00);
const _amber = Color(0xFFFFB300);
const _deep = Color(0xFF4A2E0B);
const _meadow = Color(0xFF3E9B4F);
const _leaf = Color(0xFF7BC950);

/// Glossy comb colours (honeycomb.dart kColourNames order) + a
/// distinct symbol per colour so chains read without colour alone.
const _cellColors = <List<Color>>[
  [Color(0xFFFFD54F), Color(0xFFF59A00)], // Amber Honey
  [Color(0xFFFF8FC2), Color(0xFFE7549B)], // Berry Jam
  [Color(0xFF7BE0A3), Color(0xFF2FBF71)], // Mint Nectar
  [Color(0xFF7FC4FF), Color(0xFF3E8BFF)], // Bluebell Dew
  [Color(0xFFC4A6FF), Color(0xFF8A4FFF)], // Plum Syrup
  [Color(0xFFFF9A8A), Color(0xFFFF5C5C)], // Poppy Red
];
const _cellIcons = <IconData>[
  Icons.water_drop,
  Icons.favorite,
  Icons.eco,
  Icons.star,
  Icons.diamond,
  Icons.local_florist,
];

enum _Screen { splash, home, howTo, levels, moreGames, playing }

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
  HoneyBoard? _board;
  final Random _rng = Random();
  int _level = 1;
  int _score = 0;
  int _combo = 0;
  DateTime? _lastHarvestAt;
  int _movesLeft = 0;
  int _secondsLeft = 0;
  int _jar = 0;
  int _jarTarget = 1;
  int _coinGain = 0;
  bool _bombMode = false;
  bool _rainbowMode = false;
  Set<Cell> _popping = {};
  Set<Cell> _shakeCells = {};
  Set<Cell> _hintCells = {};
  DateTime _lastTapAt = DateTime.now();
  bool _resolving = false;
  bool _paused = false;
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  Timer? _timer;
  final List<({int id, String text, int row, int col})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _popAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 400));
  late final AnimationController _shakeAnim = AnimationController(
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
    // Background/inactive: music AND sfx stop, game timer pauses
    // (the tick checks _inForeground). Resume music if toggle is on.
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
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _boardAnim.dispose();
    _pulseAnim.dispose();
    _confettiAnim.dispose();
    _popAnim.dispose();
    _shakeAnim.dispose();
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
      duration: const Duration(milliseconds: 2000),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 64),
    ));
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    final spec = levelSpec(level);
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _board = buildBoard(level, _rng);
      _score = 0;
      _combo = 0;
      _lastHarvestAt = null;
      _movesLeft = spec.moves;
      _secondsLeft = spec.seconds;
      _jar = 0;
      _jarTarget = spec.jarTarget;
      _coinGain = 0;
      _bombMode = false;
      _rainbowMode = false;
      _popping = {};
      _shakeCells = {};
      _hintCells = {};
      _lastTapAt = DateTime.now();
      _resolving = false;
      _paused = false;
      _ended = false;
      _won = false;
      _loseReason = '';
      _secondChanceUsed = false;
      _popups.clear();
    });
    _boardAnim.forward(from: 0);
    _playSfx('levelup');
    _startTimer();
    Backend.instance.log('game_start', {'level': level});
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          _screen != _Screen.playing ||
          _ended ||
          _paused ||
          _adBusy ||
          !_inForeground) {
        return;
      }
      // Idle hint: after 6s without a tap, glow the biggest chain.
      if (_hintCells.isEmpty &&
          DateTime.now().difference(_lastTapAt).inSeconds >= 6 &&
          _board != null &&
          !_resolving) {
        setState(() => _hintCells = largestChain(_board!));
      }
      setState(() => _secondsLeft = max(0, _secondsLeft - 1));
      if (_secondsLeft <= 5 && _secondsLeft > 0) _playSfx('select');
      if (_secondsLeft <= 0 && !_resolving) {
        _lose('Time shesh! Jar ekhono full hoyni.');
      }
    });
  }

  void _lose(String reason) {
    if (_ended) return;
    setState(() {
      _ended = true;
      _won = false;
      _loseReason = reason;
      _bombMode = false;
      _rainbowMode = false;
    });
    _playSfx('lose');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _bestLevel});
  }

  void _win() {
    final bonus = _movesLeft * 25 + _secondsLeft * 2;
    _coinGain = 20 + _level * 2;
    setState(() {
      _score += bonus;
      _coins += _coinGain;
      _ended = true;
      _won = true;
      _bombMode = false;
      _rainbowMode = false;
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

  void _addPopup(String text, Cell cell) {
    final id = _popupSeq++;
    setState(
        () => _popups.add((id: id, text: text, row: cell.$1, col: cell.$2)));
    Future.delayed(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _popups.removeWhere((p) => p.id == id));
    });
  }

  void _tapCell(Cell cell) {
    final board = _board;
    if (board == null || _ended || _paused || _adBusy || _resolving) return;
    _lastTapAt = DateTime.now();
    if (_hintCells.isNotEmpty) setState(() => _hintCells = {});
    if (_bombMode) {
      setState(() => _bombMode = false);
      _doHarvest(bombCells(board, cell), consumeMove: false, isBomb: true);
      return;
    }
    if (_rainbowMode) {
      setState(() {
        board.set(cell, kRainbow);
        _rainbowMode = false;
      });
      _playSfx('rainbow');
      _toast('Rainbow Comb bosheche! Eta jekono colour er chain e jog hobe.');
      return;
    }
    final chain = chainAt(board, cell);
    if (chain.length < kMinChain) {
      // Short chain: shake + toast, NO move lost.
      setState(() => _shakeCells = chain);
      _shakeAnim.forward(from: 0);
      _playSfx('wrong');
      _toast(
          'Chain chhoto! Kom pokkhe 3 ta same colour lagbe — move noshto hoyni.');
      return;
    }
    _playSfx('select');
    _doHarvest(chain, consumeMove: true, isBomb: false);
  }

  void _doHarvest(Set<Cell> cells,
      {required bool consumeMove, required bool isBomb}) {
    final board = _board!;
    setState(() {
      _resolving = true;
      _popping = cells;
      _hintCells = {};
    });
    _playSfx(isBomb ? 'bomb' : 'pop');
    _popAnim.forward(from: 0);
    // Score, jar and gravity land AFTER the pop animation.
    Future.delayed(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      final now = DateTime.now();
      final quick = _lastHarvestAt != null &&
          now.difference(_lastHarvestAt!).inSeconds < 6;
      _combo = quick ? min(5, _combo + 1) : 1;
      _lastHarvestAt = now;
      final gained = harvestScore(cells.length, _combo);
      final centre = cells.elementAt(cells.length ~/ 2);
      setState(() {
        _score += gained;
        _jar += cells.length;
        if (consumeMove) _movesLeft = max(0, _movesLeft - 1);
        harvestAndRefill(board, cells, _rng);
        _popping = {};
        _resolving = false;
        _lastTapAt = DateTime.now();
      });
      _addPopup(_combo > 1 ? '+$gained  COMBO x$_combo' : '+$gained', centre);
      Backend.instance.log('harvest', {
        'level': _level,
        'cells': cells.length,
        'combo': _combo,
        'bomb': isBomb,
      });
      if (_jar >= _jarTarget) {
        _win();
        return;
      }
      if (_movesLeft <= 0) {
        _lose('Move shesh! Jar ekhono full hoyni.');
        return;
      }
      if (_secondsLeft <= 0) {
        _lose('Time shesh! Jar ekhono full hoyni.');
        return;
      }
      // Dead board? Bees reshuffle for free, player never stuck.
      if (ensurePlayable(board, _rng)) {
        setState(() {});
        _playSfx('shuffle');
        _toast('Dead board! Bee ra reshuffle koreche — notun chain ready.');
      }
    });
  }

  // ---------------- power-ups (rewarded TEST ads) ----------------

  void _powerUp(String kind) {
    final board = _board;
    if (board == null || _ended || _paused || _adBusy || _resolving) return;
    _playSfx('click');
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('powerup', {'kind': kind, 'level': _level});
        switch (kind) {
          case 'bomb':
            setState(() {
              _bombMode = true;
              _rainbowMode = false;
            });
            _playSfx('hint');
            _toast(
                'Bee Bomb ready! Je cell e tap korben, ashepashe blast hobe.');
          case 'rainbow':
            setState(() {
              _rainbowMode = true;
              _bombMode = false;
            });
            _playSfx('rainbow');
            _toast('Rainbow Comb ready! Ekta cell e tap kore boshan.');
          case 'shuffle':
            shuffleBoard(board, _rng);
            setState(() {});
            _boardAnim.forward(from: 0);
            _playSfx('shuffle');
            _toast('Board shuffle hoyeche — boro chain khujun!');
          case 'moves':
            setState(() => _movesLeft += 5);
            _playSfx('hint');
            _toast('+5 Moves!');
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
        setState(() {
          _adBusy = false;
          _secondChanceUsed = true;
          _ended = false;
          _won = false;
          _movesLeft += 5;
          _secondsLeft += 30;
          _lastTapAt = DateTime.now();
        });
        _playSfx('levelup');
        Backend.instance.log('second_chance', {'level': _level});
        _toast('Second chance! +5 moves, +30 second.');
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_screen == _Screen.playing && !_ended) {
          setState(() => _paused = true);
        } else if (_screen != _Screen.home && _screen != _Screen.splash) {
          setState(() {
            _screen = _Screen.home;
            _ended = false;
            _paused = false;
          });
        }
      },
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_cream, Color(0xFFFFE9B8), Color(0xFFDFF3C8)],
            ),
          ),
          child: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                    child: CustomPaint(painter: _BackdropPainter())),
                Column(
                  children: [
                    Expanded(child: _buildScreen()),
                    const BannerAdBox(), // fixed reserved banner space
                  ],
                ),
                if (_paused && _screen == _Screen.playing) _pauseOverlay(),
                if (_adBusy) _adOverlay(),
                if (_ended && _screen == _Screen.playing) _endOverlay(),
              ],
            ),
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
      _Screen.levels => _levels(),
      _Screen.moreGames => _moreGames(),
      _Screen.playing => _playing(),
    };
  }

  Widget _logo(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
              color: _honey.withOpacity(0.45),
              blurRadius: 22,
              offset: const Offset(0, 10))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Image.asset('assets/logo.png', fit: BoxFit.cover),
      ),
    );
  }

  Widget _splash() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, child) => Transform.scale(
                scale: 1 + _pulseAnim.value * 0.05, child: child),
            child: _logo(168),
          ),
          const SizedBox(height: 22),
          const Text('Honeycomb Harvest',
              style: TextStyle(
                  fontSize: 34, fontWeight: FontWeight.w900, color: _deep)),
          const SizedBox(height: 6),
          const Text('Tap • Chain • Harvest Honey!',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w700, color: _meadow)),
          const SizedBox(height: 28),
          SizedBox(
            width: 180,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: const LinearProgressIndicator(
                minHeight: 10,
                color: _honey,
                backgroundColor: Colors.white70,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 6,
              offset: const Offset(0, 3))
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w900, color: _deep)),
      ]),
    );
  }

  Widget _bigButton(
      String label, IconData icon, List<Color> colors, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.45),
                blurRadius: 16,
                offset: const Offset(0, 7))
          ],
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: Colors.white, size: 30),
          const SizedBox(width: 10),
          Text(label,
              style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 1.2)),
        ]),
      ),
    );
  }

  Widget _menuButton(
      String label, IconData icon, Color color, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 76,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.94),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: color.withOpacity(0.45), width: 2),
            boxShadow: [
              BoxShadow(
                  color: color.withOpacity(0.22),
                  blurRadius: 10,
                  offset: const Offset(0, 5))
            ],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 4),
            Text(label,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w900, color: _deep)),
          ]),
        ),
      ),
    );
  }

  Widget _toggleChip(
      String label, bool on, IconData onIcon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: on ? _meadow : Colors.white.withOpacity(0.9),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? onIcon : Icons.volume_off,
              size: 18, color: on ? Colors.white : _deep),
          const SizedBox(width: 6),
          Text('$label ${on ? 'ON' : 'OFF'}',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: on ? Colors.white : _deep)),
        ]),
      ),
    );
  }

  Widget _home() {
    final spec = levelSpec(_selectedLevel);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _pill(Icons.monetization_on, '$_coins', _honey),
              _pill(Icons.emoji_events, 'Best $_bestScore', _meadow),
            ],
          ),
          const SizedBox(height: 16),
          _logo(150),
          const SizedBox(height: 14),
          const Text('Honeycomb Harvest',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 32, fontWeight: FontWeight.w900, color: _deep)),
          const Text('Bee meadow te honey chain harvest korun!',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: _meadow)),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.92),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _amber.withOpacity(0.6), width: 2),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: _selectedLevel > 1
                      ? () {
                          _playSfx('click');
                          setState(() => _selectedLevel--);
                        }
                      : null,
                  icon:
                      const Icon(Icons.remove_circle, color: _honey, size: 30),
                ),
                Column(children: [
                  Text('Level $_selectedLevel',
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: _deep)),
                  Text(
                      '${spec.colours} colours • ${spec.moves} moves • jar ${spec.jarTarget}',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _meadow)),
                ]),
                IconButton(
                  onPressed: _selectedLevel < _bestLevel
                      ? () {
                          _playSfx('click');
                          setState(() => _selectedLevel++);
                        }
                      : null,
                  icon: const Icon(Icons.add_circle, color: _honey, size: 30),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _bigButton(
              'PLAY',
              Icons.play_arrow,
              const [Color(0xFFFFC93C), _honey],
              () => _startLevel(_selectedLevel)),
          const SizedBox(height: 14),
          Row(children: [
            _menuButton('Levels', Icons.grid_view, _meadow, () {
              _playSfx('click');
              setState(() => _screen = _Screen.levels);
            }),
            const SizedBox(width: 12),
            _menuButton('How to Play', Icons.help_outline, _honey, () {
              _playSfx('click');
              setState(() => _screen = _Screen.howTo);
            }),
            const SizedBox(width: 12),
            _menuButton(
                'More Games', Icons.sports_esports, const Color(0xFF8A4FFF),
                () {
              _playSfx('click');
              setState(() => _screen = _Screen.moreGames);
            }),
          ]),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _toggleChip('Music', _musicOn, Icons.music_note, _toggleMusic),
            const SizedBox(width: 12),
            _toggleChip('Sound', _soundOn, Icons.volume_up, _toggleSound),
          ]),
        ],
      ),
    );
  }

  Widget _levels() {
    final count = max(30, _bestLevel + 9);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: _deep),
            ),
            const Text('Select Level',
                style: TextStyle(
                    fontSize: 26, fontWeight: FontWeight.w900, color: _deep)),
            const Spacer(),
            _pill(Icons.flag, 'Unlocked $_bestLevel', _meadow),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: count,
              itemBuilder: (_, i) {
                final level = i + 1;
                final locked = level > _bestLevel;
                final spec = levelSpec(level);
                return GestureDetector(
                  onTap: locked
                      ? () {
                          _playSfx('wrong');
                          _toast('Age Level ${level - 1} complete korun!');
                        }
                      : () => _startLevel(level),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: locked
                            ? const [Color(0xFFE8DCC2), Color(0xFFCBB98F)]
                            : const [Color(0xFFFFD54F), _honey],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                            color: _honey.withOpacity(locked ? 0.15 : 0.4),
                            blurRadius: 8,
                            offset: const Offset(0, 4))
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(locked ? Icons.lock : Icons.hexagon,
                            color: Colors.white, size: 22),
                        Text('$level',
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: Colors.white)),
                        if (!locked)
                          Text('${spec.colours} colours',
                              style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _howTo() {
    Widget card(IconData icon, Color color, String title, String body) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.95),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: color.withOpacity(0.4), width: 2),
        ),
        child: Row(children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
                color: color.withOpacity(0.16),
                borderRadius: BorderRadius.circular(18)),
            child: Icon(icon, color: color, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w900, color: _deep)),
              const SizedBox(height: 3),
              Text(body,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B4A1F))),
            ]),
          ),
        ]),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      child: Column(
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: _deep),
            ),
            const Text('How to Play',
                style: TextStyle(
                    fontSize: 26, fontWeight: FontWeight.w900, color: _deep)),
          ]),
          const SizedBox(height: 10),
          card(Icons.hexagon, _honey, 'Chain tap korun',
              'Pasapashi thaka same colour er 3 ba tar beshi comb e tap korlei honey harvest hobe. Boro chain = beshi score!'),
          card(Icons.science, _meadow, 'Jar full korun',
              'Move ar time shesh howar age honey jar target porjonto full korun. Chhoto chain e tap korle move noshto hobe na.'),
          card(Icons.local_fire_department, const Color(0xFFFF5C5C), 'Combo x5',
              'Taratarai porpor harvest korle combo barbe — score x5 porjonto multiply hobe!'),
          card(Icons.card_giftcard, const Color(0xFF8A4FFF), 'Power-ups',
              'Rewarded ad dekhe Bee Bomb, Rainbow Comb, Shuffle ar +5 Moves paben. Dead board hole bee ra nijei reshuffle kore dey.'),
          const SizedBox(height: 4),
          _bigButton(
              'PLAY',
              Icons.play_arrow,
              const [Color(0xFFFFC93C), _honey],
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
                  icon: const Icon(Icons.arrow_back, color: _deep),
                ),
                const Text('More Games',
                    style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: _deep)),
                const Spacer(),
                _pill(Icons.sports_esports, '${games.length} games', _meadow),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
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
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Image.asset(
                  game.logoAsset,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Center(
                    child: Icon(moreGameSymbol(game),
                        size: 46, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(game.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w800, color: _deep)),
        ],
      ),
    );
  }

  String get _timeText {
    final m = _secondsLeft ~/ 60;
    final s = (_secondsLeft % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _playing() {
    final board = _board!;
    final jarFrac = (_jar / _jarTarget).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  _playSfx('click');
                  setState(() => _paused = true);
                },
                icon: const Icon(Icons.pause_circle_filled,
                    color: _deep, size: 30),
              ),
              _pill(Icons.star, '$_score', _honey),
              const Spacer(),
              _pill(Icons.flag, 'Level $_level', _meadow),
              const Spacer(),
              _pill(Icons.touch_app, '$_movesLeft',
                  _movesLeft <= 3 ? Colors.red : _honey),
              const SizedBox(width: 6),
              _pill(Icons.timer, _timeText,
                  _secondsLeft <= 15 ? Colors.red : _meadow),
            ],
          ),
          const SizedBox(height: 6),
          Row(children: [
            const Icon(Icons.science, color: _honey, size: 26),
            const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: jarFrac,
                  minHeight: 14,
                  color: _amber,
                  backgroundColor: Colors.white70,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('Jar $_jar/$_jarTarget',
                style:
                    const TextStyle(fontWeight: FontWeight.w900, color: _deep)),
            if (_combo > 1) ...[
              const SizedBox(width: 8),
              _pill(Icons.local_fire_department, 'x$_combo',
                  const Color(0xFFFF5C5C)),
            ],
          ]),
          if (_bombMode || _rainbowMode) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: _bombMode
                    ? const Color(0xFFFF5C5C)
                    : const Color(0xFF8A4FFF),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _bombMode
                    ? '🐝 Bee Bomb: ekta cell e tap korun!'
                    : '🌈 Rainbow Comb: ekta cell e tap korun!',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Expanded(child: _boardArea(board)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _powerButton(Icons.bolt, 'Bee Bomb', 'bomb', active: _bombMode),
              _powerButton(Icons.auto_awesome, 'Rainbow', 'rainbow',
                  active: _rainbowMode),
              _powerButton(Icons.shuffle, 'Shuffle', 'shuffle'),
              _powerButton(Icons.add_circle, '+5 Moves', 'moves'),
            ],
          ),
          const Text('Power-ups: rewarded TEST ad',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF8A6D3B))),
        ],
      ),
    );
  }

  Widget _powerButton(IconData icon, String label, String kind,
      {bool active = false}) {
    return GestureDetector(
      onTap: () => _powerUp(kind),
      child: Container(
        width: 78,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: active
                ? const [Color(0xFFFF8A65), Color(0xFFFF5C5C)]
                : const [Colors.white, Color(0xFFFFF0CC)],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: active ? Colors.white : _amber.withOpacity(0.7), width: 2),
          boxShadow: [
            BoxShadow(
                color: _honey.withOpacity(0.25),
                blurRadius: 8,
                offset: const Offset(0, 4))
          ],
        ),
        child: Column(children: [
          Icon(icon, color: active ? Colors.white : _honey, size: 26),
          const SizedBox(height: 3),
          Text(label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: active ? Colors.white : _deep)),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.play_circle_fill,
                size: 11, color: active ? Colors.white : _meadow),
            Text(' AD',
                style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    color: active ? Colors.white : _meadow)),
          ]),
        ]),
      ),
    );
  }

  Widget _boardArea(HoneyBoard board) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Pointy-top hexes: width w, height h = 2w/√3, row step 0.75h,
        // odd rows shifted w/2. Board = 7.5w wide, 6.25h tall.
        final wByWidth = (constraints.maxWidth - 8) / 7.5;
        final wByHeight = constraints.maxHeight / 6.25 * (sqrt(3) / 2);
        final w = min(wByWidth, wByHeight);
        final h = 2 * w / sqrt(3);
        final boardW = 7.5 * w;
        final boardH = 6.25 * h;
        return Center(
          child: Container(
            width: boardW + 16,
            height: boardH + 16,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFFBEB), Color(0xFFFFEFC4)],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                    color: _honey.withOpacity(0.3),
                    blurRadius: 18,
                    offset: const Offset(0, 8))
              ],
            ),
            child: AnimatedBuilder(
              animation: Listenable.merge(
                  [_boardAnim, _popAnim, _shakeAnim, _pulseAnim]),
              builder: (_, __) {
                return Stack(
                  children: [
                    for (var r = 0; r < kRows; r++)
                      for (var c = 0; c < kCols; c++) _cell(board, r, c, w, h),
                    for (final p in _popups)
                      Positioned(
                        left: p.col * w + (p.row.isOdd ? w / 2 : 0) - 30,
                        top: p.row * 0.75 * h - 6,
                        width: w + 60,
                        child: IgnorePointer(
                          child: Text(p.text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: _deep,
                                  shadows: [
                                    Shadow(color: Colors.white, blurRadius: 6)
                                  ])),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _cell(HoneyBoard board, int r, int c, double w, double h) {
    final cell = (r, c);
    final value = board.at(cell);
    final entrance =
        ((_boardAnim.value * 1.6) - (r + c) * 0.045).clamp(0.0, 1.0);
    var scale = Curves.easeOutBack.transform(entrance.toDouble());
    if (_popping.contains(cell)) {
      scale *= 1.25 - _popAnim.value * 1.25; // swell then pop away
    }
    var dx = 0.0;
    if (_shakeCells.contains(cell)) {
      dx = sin(_shakeAnim.value * pi * 6) * 5 * (1 - _shakeAnim.value);
    }
    final hinted = _hintCells.contains(cell);
    if (hinted) scale *= 1 + _pulseAnim.value * 0.08;
    return Positioned(
      left: c * w + (r.isOdd ? w / 2 : 0) + dx,
      top: r * 0.75 * h,
      width: w,
      height: h,
      child: GestureDetector(
        onTap: () => _tapCell(cell),
        child: Transform.scale(
          scale: max(0.0, scale),
          child: CustomPaint(
            painter: _HexPainter(
              value: value,
              hinted: hinted,
              bombMode: _bombMode,
            ),
            child: Center(
              child: Icon(
                value == kRainbow
                    ? Icons.auto_awesome
                    : _cellIcons[value.clamp(0, 5)],
                size: w * 0.42,
                color: Colors.white.withOpacity(0.92),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlayCard(List<Widget> children) {
    return Positioned.fill(
      child: Container(
        color: _deep.withOpacity(0.45),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 28),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Color(0xFFFFF3D6)],
              ),
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: _amber, width: 3),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.25),
                    blurRadius: 24,
                    offset: const Offset(0, 12))
              ],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }

  Widget _pauseOverlay() {
    return _overlayCard([
      const Text('⏸ Paused',
          style: TextStyle(
              fontSize: 28, fontWeight: FontWeight.w900, color: _deep)),
      const SizedBox(height: 6),
      const Text('Timer bondho ache. Bee ra wait korche!',
          style: TextStyle(fontWeight: FontWeight.w700, color: _meadow)),
      const SizedBox(height: 18),
      _bigButton('RESUME', Icons.play_arrow, const [Color(0xFF7BC950), _meadow],
          () {
        _playSfx('click');
        setState(() {
          _paused = false;
          _lastTapAt = DateTime.now();
        });
      }),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _toggleChip('Music', _musicOn, Icons.music_note, _toggleMusic),
        const SizedBox(width: 12),
        _toggleChip('Sound', _soundOn, Icons.volume_up, _toggleSound),
      ]),
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        TextButton.icon(
          onPressed: () {
            setState(() => _paused = false);
            _startLevel(_level);
          },
          icon: const Icon(Icons.refresh, color: _honey),
          label: const Text('Restart',
              style: TextStyle(fontWeight: FontWeight.w900, color: _deep)),
        ),
        TextButton.icon(
          onPressed: () => setState(() {
            _paused = false;
            _ended = false;
            _screen = _Screen.home;
          }),
          icon: const Icon(Icons.home, color: _meadow),
          label: const Text('Home',
              style: TextStyle(fontWeight: FontWeight.w900, color: _deep)),
        ),
      ]),
    ]);
  }

  Widget _adOverlay() {
    return Positioned.fill(
      child: Container(
        color: _deep.withOpacity(0.45),
        child: const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: _amber),
            SizedBox(height: 14),
            Text('Ad load hocche...',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }

  Widget _endOverlay() {
    final stars = !_won
        ? 0
        : _movesLeft >= 6
            ? 3
            : _movesLeft >= 3
                ? 2
                : 1;
    return Stack(children: [
      if (_won)
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _confettiAnim,
              builder: (_, __) =>
                  CustomPaint(painter: _ConfettiPainter(_confettiAnim.value)),
            ),
          ),
        ),
      _overlayCard([
        Text(_won ? '🍯 Jar Full!' : '🐝 Level Failed',
            style: const TextStyle(
                fontSize: 30, fontWeight: FontWeight.w900, color: _deep)),
        const SizedBox(height: 8),
        if (_won)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 3; i++)
                Icon(Icons.star,
                    size: 44,
                    color: i < stars ? _amber : const Color(0xFFE8DCC2)),
            ],
          )
        else
          Text(_loseReason,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: _meadow)),
        const SizedBox(height: 12),
        _pill(Icons.star, 'Score $_score', _honey),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _pill(Icons.science, 'Jar $_jar/$_jarTarget', _meadow),
          if (_won) ...[
            const SizedBox(width: 8),
            _pill(Icons.monetization_on, '+$_coinGain coins', _honey),
          ],
        ]),
        const SizedBox(height: 18),
        if (_won)
          _bigButton('NEXT LEVEL', Icons.arrow_forward,
              const [Color(0xFFFFC93C), _honey], _nextLevel)
        else if (!_secondChanceUsed) ...[
          _bigButton('SECOND CHANCE', Icons.favorite,
              const [Color(0xFFFF8FC2), Color(0xFFE7549B)], _secondChance),
          const SizedBox(height: 6),
          const Text('Rewarded TEST ad • +5 moves, +30 second • ekbar matro',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF8A6D3B))),
        ],
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          TextButton.icon(
            onPressed: () => _startLevel(_level),
            icon: const Icon(Icons.refresh, color: _honey),
            label: const Text('Retry',
                style: TextStyle(fontWeight: FontWeight.w900, color: _deep)),
          ),
          TextButton.icon(
            onPressed: () => setState(() {
              _ended = false;
              _screen = _Screen.home;
            }),
            icon: const Icon(Icons.home, color: _meadow),
            label: const Text('Home',
                style: TextStyle(fontWeight: FontWeight.w900, color: _deep)),
          ),
        ]),
      ]),
    ]);
  }
}

/// Glossy pointy-top hex comb with top highlight and soft shadow.
class _HexPainter extends CustomPainter {
  _HexPainter(
      {required this.value, required this.hinted, required this.bombMode});
  final int value;
  final bool hinted;
  final bool bombMode;

  Path _hexPath(Size size, double inset) {
    final w = size.width - inset * 2;
    final h = size.height - inset * 2;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final pts = <Offset>[
      for (var i = 0; i < 6; i++)
        Offset(
          cx + (w / 2) * cos(pi / 180 * (60 * i - 90)),
          cy + (h / 2) * sin(pi / 180 * (60 * i - 90)),
        ),
    ];
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 1; i < 6; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _hexPath(size, 2.5);
    canvas.drawShadow(path, Colors.black.withOpacity(0.35), 4, false);
    final colors = value == kRainbow
        ? const [
            Color(0xFFFF5C5C),
            Color(0xFFFFC93C),
            Color(0xFF2FBF71),
            Color(0xFF3E8BFF),
            Color(0xFF8A4FFF),
          ]
        : _cellColors[value.clamp(0, 5)];
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, fill);
    canvas.save();
    canvas.clipPath(path);
    final gloss = Paint()..color = Colors.white.withOpacity(0.35);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(size.width * 0.5, size.height * 0.22),
            width: size.width * 0.72,
            height: size.height * 0.34),
        gloss);
    canvas.restore();
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = hinted ? 4 : 2
      ..color = hinted
          ? Colors.white
          : bombMode
              ? const Color(0xFFFF5C5C).withOpacity(0.7)
              : Colors.white.withOpacity(0.85);
    canvas.drawPath(path, border);
  }

  @override
  bool shouldRepaint(covariant _HexPainter old) =>
      old.value != value || old.hinted != hinted || old.bombMode != bombMode;
}

/// Bee-meadow backdrop: sun, rolling green hills, flowers, faint
/// honeycomb pattern and drifting pollen dots.
class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sun = Paint()..color = const Color(0xFFFFD54F).withOpacity(0.55);
    canvas.drawCircle(Offset(size.width * 0.86, size.height * 0.09), 46, sun);
    final sunCore = Paint()..color = const Color(0xFFFFC93C).withOpacity(0.8);
    canvas.drawCircle(
        Offset(size.width * 0.86, size.height * 0.09), 30, sunCore);
    final hexPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = _honey.withOpacity(0.14);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        final cx = 26.0 + col * 44 + (row.isOdd ? 22 : 0);
        final cy = 30.0 + row * 38;
        final path = Path();
        for (var i = 0; i < 6; i++) {
          final x = cx + 24 * cos(pi / 180 * (60 * i - 90));
          final y = cy + 24 * sin(pi / 180 * (60 * i - 90));
          i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
        }
        canvas.drawPath(path..close(), hexPaint);
      }
    }
    final hill1 = Paint()..color = _leaf.withOpacity(0.35);
    final p1 = Path()
      ..moveTo(0, size.height * 0.92)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.8,
          size.width * 0.62, size.height * 0.92)
      ..quadraticBezierTo(
          size.width * 0.85, size.height, size.width, size.height * 0.94)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(p1, hill1);
    final hill2 = Paint()..color = _meadow.withOpacity(0.28);
    final p2 = Path()
      ..moveTo(0, size.height * 0.97)
      ..quadraticBezierTo(
          size.width * 0.45, size.height * 0.87, size.width, size.height * 0.98)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(p2, hill2);
    final rng = Random(29);
    const flowerColors = [
      Color(0xFFFF8FC2),
      Color(0xFFFFC93C),
      Color(0xFFFFFFFF),
      Color(0xFFC4A6FF),
    ];
    for (var i = 0; i < 42; i++) {
      final x = rng.nextDouble() * size.width;
      final y = size.height * (0.86 + rng.nextDouble() * 0.13);
      final paint = Paint()
        ..color = flowerColors[i % flowerColors.length].withOpacity(0.85);
      canvas.drawCircle(Offset(x, y), 3.2, paint);
      canvas.drawCircle(
          Offset(x, y), 1.4, Paint()..color = const Color(0xFFF59A00));
    }
    final pollen = Paint()..color = _amber.withOpacity(0.35);
    for (var i = 0; i < 26; i++) {
      canvas.drawCircle(
          Offset(rng.nextDouble() * size.width,
              rng.nextDouble() * size.height * 0.7),
          2.2,
          pollen);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    const colors = [
      Color(0xFFFFC93C),
      Color(0xFFE7549B),
      Color(0xFF2FBF71),
      Color(0xFF3E8BFF),
      Color(0xFF8A4FFF),
      Color(0xFFFF5C5C),
    ];
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.5 + rng.nextDouble() * 0.7;
      final y = ((rng.nextDouble() + t * speed) % 1.15) * size.height;
      final paint = Paint()..color = colors[i % colors.length];
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 6 + i);
      canvas.drawRect(const Rect.fromLTWH(-4, -2.5, 8, 5), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}
