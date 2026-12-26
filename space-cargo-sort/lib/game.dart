// Space Cargo Sort UI: splash, home, how-to, level select,
// more-games, cargo-bay board, win/lose/pause popups.
// Deep-space dock theme: midnight navy, cyan hologlow, orange trim,
// metal cargo bays and glossy crates (each colour also has its own
// symbol, so colour-blind players can sort by icon).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'bricks.dart';
import 'more_games.dart';
import 'push.dart';

const _ink = Color(0xFF050B1E);
const _royal = Color(0xFF0E7C86);
const _gold = Color(0xFFFF8A3D);
const _goldLight = Color(0xFF7DF0FF);
const _cream = Color(0xFFEAF6FF);
const _stone = Color(0xFF7E93B8);
const _stoneDark = Color(0xFF24304F);

const _brickColors = <Color>[
  Color(0xFFFF5252), // Mars
  Color(0xFF40C4FF), // Neptune
  Color(0xFF69F0AE), // Aurora
  Color(0xFFFFC400), // Solar
  Color(0xFFB388FF), // Nebula
  Color(0xFF18FFFF), // Comet
  Color(0xFFFF80AB), // Venus
];
const _brickIcons = <IconData>[
  Icons.rocket_launch,
  Icons.public,
  Icons.satellite_alt,
  Icons.wb_sunny,
  Icons.auto_awesome,
  Icons.nightlight_round,
  Icons.favorite,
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
  bool _musicReady = false;
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  int _selectedLevel = 1;
  int _unlockedLevel = 1;
  int _bestScore = 0;
  int _coins = 0;
  Map<int, int> _stars = {};

  int _level = 1;
  List<List<int>> _towers = [];
  int _moveLimit = 0;
  int _movesUsed = 0;
  int _score = 0;
  int? _selected;
  int? _hintFrom;
  int? _hintTo;
  int? _idleFrom;
  int? _wrongTower;
  int? _placedTower;
  int? _sealedTower;
  final List<List<List<int>>> _undoStack = [];
  bool _extraTowerUsed = false;
  bool _secondChanceUsed = false;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _adBusy = false;
  String _loseReason = '';
  int _earnedStars = 0;
  int _earnedCoins = 0;
  Timer? _idleTimer;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _popAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));

  int get _movesLeft => max(0, _moveLimit - _movesUsed);
  int get _doneCount => _towers.where(isTowerDone).length;
  int get _colourTotal => _towers.expand((t) => t).toSet().length;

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
    if (state == AppLifecycleState.resumed) {
      _inForeground = true;
      if (_musicOn && _musicReady) {
        _music.play().catchError((_) {});
      }
    } else {
      _inForeground = false;
      _music.pause().catchError((_) {});
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
      }
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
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
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      if (!mounted) return;
      final rawStars = prefs.getString('stars');
      final stars = <int, int>{};
      if (rawStars != null) {
        try {
          (jsonDecode(rawStars) as Map<String, dynamic>).forEach((k, v) {
            stars[int.parse(k)] = (v as num).toInt();
          });
        } catch (_) {}
      }
      setState(() {
        _musicOn = prefs.getBool('music') ?? true;
        _soundOn = prefs.getBool('sound') ?? true;
        _bestScore = prefs.getInt('best_score') ?? 0;
        _unlockedLevel = prefs.getInt('unlocked_level') ?? 1;
        _coins = prefs.getInt('coins') ?? 0;
        _stars = stars;
        _selectedLevel = _unlockedLevel;
      });
      PushService.instance.updateProfile(
          {'bestScore': _bestScore, 'bestLevel': _unlockedLevel});
    } catch (_) {
      // Prefs failure must never block the game.
    }
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.30);
      _musicReady = true;
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setBool('music', _musicOn);
      await prefs.setBool('sound', _soundOn);
      await prefs.setInt('best_score', _bestScore);
      await prefs.setInt('unlocked_level', _unlockedLevel);
      await prefs.setInt('coins', _coins);
      await prefs.setString('stars',
          jsonEncode({for (final e in _stars.entries) '${e.key}': e.value}));
    } catch (_) {}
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
    if (_musicOn && _inForeground && _musicReady) {
      _music.play().catchError((_) {});
    } else {
      _music.pause().catchError((_) {});
    }
    _savePrefs();
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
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
      duration: const Duration(milliseconds: 1900),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 64),
    ));
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    if (level % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _beginLevel(level);
      });
    } else {
      _beginLevel(level);
    }
  }

  void _beginLevel(int level) {
    final spec = specForLevel(level);
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _towers = generateLevel(level);
      _moveLimit = spec.moveLimit;
      _movesUsed = 0;
      _score = 0;
      _selected = null;
      _hintFrom = null;
      _hintTo = null;
      _idleFrom = null;
      _wrongTower = null;
      _placedTower = null;
      _sealedTower = null;
      _undoStack.clear();
      _extraTowerUsed = false;
      _secondChanceUsed = false;
      _ended = false;
      _won = false;
      _paused = false;
      _loseReason = '';
      _earnedStars = 0;
      _earnedCoins = 0;
    });
    _boardAnim.forward(from: 0);
    _armIdleHint();
    Backend.instance.log('game_start', {'level': level});
  }

  void _armIdleHint() {
    _idleTimer?.cancel();
    if (mounted && _idleFrom != null) setState(() => _idleFrom = null);
    _idleTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted || _screen != _Screen.playing || _ended || _paused) return;
      final hint = findHint(_towers);
      if (hint != null) setState(() => _idleFrom = hint.$1);
    });
  }

  void _tapTower(int index) {
    if (_ended || _paused || _adBusy) return;
    _armIdleHint();
    final selected = _selected;
    if (selected == null) {
      if (_towers[index].isEmpty) return;
      if (isTowerDone(_towers[index])) {
        _toast('This cargo bay is loaded!');
        _playSfx('seal');
        return;
      }
      setState(() {
        _selected = index;
        _hintFrom = null;
        _hintTo = null;
      });
      _playSfx('select');
      return;
    }
    if (selected == index) {
      setState(() => _selected = null);
      _playSfx('click');
      return;
    }
    final moved = movableCount(_towers, selected, index);
    if (moved == 0) {
      // Tapping another brick tower switches the selection instead of
      // punishing the player, unless that tower is complete/full.
      if (_towers[index].isNotEmpty &&
          !isTowerDone(_towers[index]) &&
          _towers[index].length < kCapacity) {
        setState(() => _selected = index);
        _playSfx('select');
        return;
      }
      setState(() => _wrongTower = index);
      _playSfx('wrong');
      _toast(_towers[index].length >= kCapacity
          ? 'That bay is full!'
          : 'Only the same cargo can stack on top!');
      Future.delayed(const Duration(milliseconds: 420), () {
        if (mounted) setState(() => _wrongTower = null);
      });
      return;
    }
    _undoStack.add(copyTowers(_towers));
    final doneBefore = _doneCount;
    applyMove(_towers, selected, index);
    final sealedNow = isTowerDone(_towers[index]);
    setState(() {
      _movesUsed++;
      _score += moved * 10;
      _selected = null;
      _hintFrom = null;
      _hintTo = null;
      _placedTower = index;
      _sealedTower = sealedNow ? index : null;
      if (sealedNow && _doneCount > doneBefore) _score += 150;
    });
    _popAnim.forward(from: 0);
    _playSfx(sealedNow ? 'seal' : 'place');
    if (sealedNow) {
      _toast('${kBrickNames[_towers[index].first]} bay loaded!');
    }
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) {
        setState(() {
          _placedTower = null;
          _sealedTower = null;
        });
      }
    });
    _checkEnd();
  }

  void _checkEnd() {
    if (isWon(_towers)) {
      _finish(won: true);
    } else if (_movesLeft <= 0) {
      _finish(won: false, reason: 'Out of moves!');
    } else if (!hasAnyMove(_towers)) {
      _finish(won: false, reason: 'No moves left — the cargo is stuck!');
    }
  }

  void _finish({required bool won, String reason = ''}) {
    _idleTimer?.cancel();
    var stars = 0;
    var coins = 0;
    if (won) {
      _score += _movesLeft * 20 + _level * 5;
      final spec = specForLevel(_level);
      stars = _movesUsed <= spec.scrambleMoves + 6
          ? 3
          : _movesUsed <= spec.scrambleMoves * 2
              ? 2
              : 1;
      coins = 20 + stars * 10;
      _coins += coins;
      if ((_stars[_level] ?? 0) < stars) _stars[_level] = stars;
      if (_unlockedLevel < _level + 1) _unlockedLevel = _level + 1;
      if (_score > _bestScore) _bestScore = _score;
    }
    setState(() {
      _ended = true;
      _won = won;
      _loseReason = reason;
      _earnedStars = stars;
      _earnedCoins = coins;
      _selected = null;
    });
    _playSfx(won ? 'win' : 'lose');
    if (won) {
      _confettiAnim.forward(from: 0);
      Backend.instance.log('level_up', {'level': _level, 'score': _score});
    }
    Backend.instance.log(
        'game_end', {'level': _level, 'score': _score, 'won': won ? 1 : 0});
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _unlockedLevel});
    _savePrefs();
  }

  void _undo() {
    if (_undoStack.isEmpty || _adBusy) return;
    setState(() {
      _towers = _undoStack.removeLast();
      if (_movesUsed > 0) _movesUsed--;
      _score = max(0, _score - 5);
      _selected = null;
      _hintFrom = null;
      _hintTo = null;
      _ended = false;
      _won = false;
    });
    _playSfx('undo');
    _armIdleHint();
  }

  Future<void> _rewarded(VoidCallback onReward) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        onReward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad is not ready yet — check internet and try again.');
      },
    );
  }

  void _hint() {
    _rewarded(() {
      final hint = findHint(_towers);
      if (hint == null) {
        _toast('No helpful move found — try Undo or +Bay.');
        return;
      }
      setState(() {
        _hintFrom = hint.$1;
        _hintTo = hint.$2;
        _selected = hint.$1;
      });
      _playSfx('hint');
      _toast(
          'Move the ${kBrickNames[_towers[hint.$1].last]} crates to the glowing bay!');
    });
  }

  void _extraTower() {
    if (_extraTowerUsed) {
      _toast('Extra bay already used this level.');
      return;
    }
    _rewarded(() {
      setState(() {
        _towers = [..._towers, <int>[]];
        _extraTowerUsed = true;
        _moveLimit += 10;
        _ended = false;
        _won = false;
      });
      _playSfx('levelup');
      _toast('Extra empty bay + 10 moves!');
    });
  }

  void _secondChance() {
    if (_secondChanceUsed) return;
    _rewarded(() {
      setState(() {
        if (!_extraTowerUsed) {
          _towers = [..._towers, <int>[]];
          _extraTowerUsed = true;
        }
        _moveLimit += 15;
        _secondChanceUsed = true;
        _ended = false;
        _won = false;
      });
      _playSfx('levelup');
      _toast('Second chance: +15 moves! Keep loading!');
      _armIdleHint();
    });
  }

  Future<void> _openMoreGames() async {
    setState(() {
      _screen = _Screen.moreGames;
      _moreGamesLoading = true;
    });
    _playSfx('click');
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

  Future<void> _openStore(MoreGame game) async {
    _playSfx('click');
    Backend.instance.log('more_games_tap', {'game': game.name});
    final uri = Uri.parse(game.storeUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) _toast('Could not open Play Store.');
    } catch (_) {
      if (mounted) _toast('Could not open Play Store.');
    }
  }

  void _goHome() {
    _idleTimer?.cancel();
    setState(() {
      _screen = _Screen.home;
      _paused = false;
      _ended = false;
    });
    _playSfx('click');
  }

  void _onBack() {
    if (_paused) {
      setState(() => _paused = false);
    } else if (_screen == _Screen.playing && !_ended) {
      setState(() => _paused = true);
    } else if (_screen != _Screen.home && _screen != _Screen.splash) {
      setState(() => _screen = _Screen.home);
    }
  }

  // ---------------- shared widgets ----------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _screen == _Screen.home || _screen == _Screen.splash,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: _SpaceBackground()),
            SafeArea(
              child: switch (_screen) {
                _Screen.splash => _splashScreen(),
                _Screen.home => _homeScreen(),
                _Screen.howTo => _howToScreen(),
                _Screen.levels => _levelsScreen(),
                _Screen.moreGames => _moreGamesScreen(),
                _Screen.playing => _playingScreen(),
              },
            ),
            if (_paused) _pausePopup(),
            if (_ended) _endPopup(),
            if (_adBusy) _adOverlay(),
            if (_confettiAnim.isAnimating || _confettiAnim.value > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _confettiAnim,
                    builder: (_, __) => CustomPaint(
                        painter: _ConfettiPainter(_confettiAnim.value)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _logo(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: _gold, width: 3),
        boxShadow: [
          BoxShadow(
              color: _gold.withOpacity(0.45), blurRadius: 24, spreadRadius: 2),
          const BoxShadow(
              color: Colors.black54, blurRadius: 16, offset: Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset('assets/logo.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
                  color: _royal,
                  child: Icon(Icons.rocket_launch, size: size * 0.55, color: _cream),
                )),
      ),
    );
  }

  Widget _title(double size) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [_goldLight, _gold, Color(0xFFFF8A3D)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(r),
      child: Text(
        'SPACE\nCARGO SORT',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: size,
          height: 1.05,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
          color: Colors.white,
          shadows: const [
            Shadow(color: Colors.black87, blurRadius: 6, offset: Offset(0, 3))
          ],
        ),
      ),
    );
  }

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {List<Color> colors = const [Color(0xFFFFC94D), Color(0xFFF07D1A)],
      double fontSize = 22}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: colors,
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter),
            borderRadius: BorderRadius.circular(20),
            border:
                Border.all(color: Colors.white.withOpacity(0.55), width: 1.5),
            boxShadow: const [
              BoxShadow(
                  color: Colors.black54, blurRadius: 10, offset: Offset(0, 5))
            ],
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: Colors.white, size: fontSize + 4),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: fontSize,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                            shadows: const [
                              Shadow(
                                  color: Colors.black45, offset: Offset(0, 2))
                            ])),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.38),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.8)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: _cream, fontWeight: FontWeight.w800, fontSize: 15)),
      ]),
    );
  }

  Widget _roundToggle(
      IconData on, IconData off, bool value, VoidCallback tap, String label) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: tap,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                  colors: value
                      ? const [Color(0xFF0EA5E9), _royal]
                      : const [Color(0xFF555B7A), Color(0xFF343856)]),
              border: Border.all(color: _gold, width: 2),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black54, blurRadius: 8, offset: Offset(0, 4))
              ],
            ),
            child: Icon(value ? on : off, color: Colors.white, size: 26),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(label,
          style: const TextStyle(
              color: _cream, fontSize: 12, fontWeight: FontWeight.w700)),
    ]);
  }

  Widget _topBar(String title, {VoidCallback? onBack}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(children: [
        _iconBtn(Icons.arrow_back_rounded, onBack ?? _goHome),
        const SizedBox(width: 12),
        Expanded(
          child: Text(title,
              style: const TextStyle(
                  color: _cream,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 4)])),
        ),
        _chip(Icons.monetization_on, '$_coins', _gold),
      ]),
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.38),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _gold.withOpacity(0.8)),
          ),
          child: Icon(icon, color: _cream, size: 26),
        ),
      ),
    );
  }

  // ---------------- screens ----------------

  Widget _splashScreen() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        AnimatedBuilder(
          animation: _pulseAnim,
          builder: (_, child) => Transform.scale(
              scale: 1 + _pulseAnim.value * 0.045, child: child),
          child: _logo(168),
        ),
        const SizedBox(height: 22),
        _title(40),
        const SizedBox(height: 14),
        const Text('Sort the space cargo, bay by bay!',
            style: TextStyle(
                color: _cream, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 30),
        SizedBox(
          width: 180,
          child: LinearProgressIndicator(
            minHeight: 8,
            borderRadius: BorderRadius.circular(99),
            backgroundColor: Colors.white24,
            valueColor: const AlwaysStoppedAnimation(_gold),
          ),
        ),
      ]),
    );
  }

  Widget _homeScreen() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Row(children: [
          _chip(Icons.monetization_on, '$_coins', _gold),
          const SizedBox(width: 8),
          _chip(Icons.emoji_events, 'Best $_bestScore', _goldLight),
          const Spacer(),
          _chip(Icons.rocket_launch, 'Lv $_unlockedLevel', const Color(0xFF7DF0FF)),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            const SizedBox(height: 18),
            AnimatedBuilder(
              animation: _pulseAnim,
              builder: (_, child) => Transform.translate(
                  offset: Offset(0, -6 * _pulseAnim.value), child: child),
              child: _logo(150),
            ),
            const SizedBox(height: 16),
            _title(38),
            const SizedBox(height: 10),
            const Text(
                'Tap a bay, stack matching crates,\nload every cargo bay for launch!',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: _cream,
                    fontSize: 16,
                    height: 1.35,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 24),
            SizedBox(
              width: 280,
              child: _bigButton(
                  'PLAY  •  LEVEL $_selectedLevel', Icons.play_arrow_rounded,
                  () {
                _playSfx('click');
                _startLevel(_selectedLevel);
              }, fontSize: 21),
            ),
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Expanded(
                child: _bigButton('Levels', Icons.map_rounded, () {
                  _playSfx('click');
                  setState(() => _screen = _Screen.levels);
                },
                    colors: const [Color(0xFF0EA5E9), Color(0xFF5B2EE5)],
                    fontSize: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bigButton('How to Play', Icons.school_rounded, () {
                  _playSfx('click');
                  setState(() => _screen = _Screen.howTo);
                },
                    colors: const [Color(0xFF2FBF71), Color(0xFF0E8C5F)],
                    fontSize: 18),
              ),
            ]),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: _bigButton(
                  'More Games', Icons.sports_esports_rounded, _openMoreGames,
                  colors: const [Color(0xFF3E7BFA), Color(0xFF1D4ED8)],
                  fontSize: 18),
            ),
            const SizedBox(height: 22),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _roundToggle(Icons.music_note_rounded, Icons.music_off_rounded,
                  _musicOn, _toggleMusic, 'Music'),
              const SizedBox(width: 34),
              _roundToggle(Icons.volume_up_rounded, Icons.volume_off_rounded,
                  _soundOn, _toggleSound, 'Sound'),
            ]),
            const SizedBox(height: 16),
          ]),
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _howToScreen() {
    Widget step(int n, String title, String body, Widget visual) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.10),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _gold.withOpacity(0.55)),
        ),
        child: Row(children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: _gold,
            child: Text('$n',
                style: const TextStyle(
                    color: _ink, fontWeight: FontWeight.w900, fontSize: 19)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      color: _cream,
                      fontSize: 19,
                      fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(body,
                  style: const TextStyle(
                      color: Color(0xFFE6E0FF), fontSize: 15, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 10),
          visual,
        ]),
      );
    }

    Widget miniTower(List<int> bricks) => SizedBox(
        width: 54,
        child: _TowerView(
            bricks: bricks,
            selected: false,
            hinted: false,
            wrong: false,
            placed: false,
            sealed: false,
            idle: false,
            brickH: 15));

    return Column(children: [
      _topBar('How to Play'),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(children: [
            step(
                1,
                'Tap a cargo bay',
                'The top crates of one colour lift up together.',
                miniTower([1, 0, 0])),
            step(
                2,
                'Stack the same colour',
                'Tap another bay to place them on matching crates — or into an empty bay.',
                miniTower([0, 0])),
            step(
                3,
                'Load every bay',
                'Fill a bay with 4 crates of one colour to seal it for launch. Load all bays before your moves run out!',
                miniTower([2, 2, 2, 2])),
            const SizedBox(height: 6),
            const Text(
                'Stuck? Use Undo for free, or watch a rewarded ad for a Hint, an extra bay, or a second chance.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Color(0xFFE6E0FF), fontSize: 15, height: 1.4)),
            const SizedBox(height: 20),
            SizedBox(
              width: 260,
              child: _bigButton('PLAY LEVEL $_selectedLevel',
                  Icons.play_arrow_rounded, () => _startLevel(_selectedLevel),
                  fontSize: 19),
            ),
          ]),
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _levelsScreen() {
    final count = max(60, _unlockedLevel + 12);
    return Column(children: [
      _topBar('Level Map'),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Text('New cargo keeps arriving — levels never end!',
            style: TextStyle(color: Color(0xFFE6E0FF), fontSize: 15)),
      ),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.92),
          itemCount: count,
          itemBuilder: (_, i) {
            final level = i + 1;
            final locked = level > _unlockedLevel;
            final stars = _stars[level] ?? 0;
            final isCurrent = level == _unlockedLevel;
            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: locked
                    ? () => _toast('Finish level ${level - 1} to unlock!')
                    : () {
                        _playSfx('click');
                        _startLevel(level);
                      },
                child: Ink(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: locked
                            ? const [Color(0xFF3A3E5E), Color(0xFF262A45)]
                            : isCurrent
                                ? const [Color(0xFFFFC94D), Color(0xFFF07D1A)]
                                : const [Color(0xFF0EA5E9), Color(0xFF5B2EE5)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color:
                            isCurrent ? Colors.white : _gold.withOpacity(0.6),
                        width: isCurrent ? 2.5 : 1.2),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black45,
                          blurRadius: 6,
                          offset: Offset(0, 3))
                    ],
                  ),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (locked)
                          const Icon(Icons.lock_rounded,
                              color: Colors.white54, size: 26)
                        else
                          Text('$level',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  shadows: [
                                    Shadow(
                                        color: Colors.black45,
                                        offset: Offset(0, 2))
                                  ])),
                        const SizedBox(height: 3),
                        Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var s = 0; s < 3; s++)
                                Icon(Icons.star_rounded,
                                    size: 15,
                                    color: s < stars
                                        ? _goldLight
                                        : Colors.white30),
                            ]),
                      ]),
                ),
              ),
            );
          },
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _moreGamesScreen() {
    return Column(children: [
      _topBar('More Games'),
      if (_moreGamesLoading)
        const Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: SizedBox(
              width: 120,
              child: LinearProgressIndicator(
                  minHeight: 5,
                  backgroundColor: Colors.white24,
                  valueColor: AlwaysStoppedAnimation(_gold))),
        ),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 12,
              childAspectRatio: 0.78),
          itemCount: _moreGames.length,
          itemBuilder: (_, i) {
            final game = _moreGames[i];
            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _openStore(game),
                child: Column(children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: _gold.withOpacity(0.65), width: 1.4),
                        boxShadow: const [
                          BoxShadow(
                              color: Colors.black54,
                              blurRadius: 8,
                              offset: Offset(0, 4))
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Image.asset(game.logoAsset,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            errorBuilder: (_, __, ___) => Container(
                                  decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                          colors: game.colors,
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter)),
                                  child: Icon(moreGameSymbol(game),
                                      color: Colors.white, size: 44),
                                )),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(game.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: _cream,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          height: 1.15)),
                ]),
              ),
            );
          },
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _playingScreen() {
    final cols = _towers.length <= 6 ? 3 : (_towers.length <= 8 ? 4 : 3);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
        child: Row(children: [
          _iconBtn(Icons.pause_rounded, () {
            _playSfx('click');
            setState(() => _paused = true);
          }),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Level $_level',
                  style: const TextStyle(
                      color: _cream,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 4)])),
              Text('Bays loaded: $_doneCount / $_colourTotal',
                  style: const TextStyle(
                      color: Color(0xFFE6E0FF),
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ]),
          ),
          _chip(Icons.swap_horiz_rounded, '$_movesLeft moves',
              _movesLeft <= 5 ? const Color(0xFFFF7A7A) : _gold),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          _chip(Icons.star_rounded, 'Score $_score', _goldLight),
          const Spacer(),
          _chip(Icons.monetization_on, '$_coins', _gold),
        ]),
      ),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final rows = (_towers.length / cols).ceil();
          final cellW = (box.maxWidth - 28 - (cols - 1) * 10) / cols;
          final cellH = (box.maxHeight - 16 - (rows - 1) * 10) / rows;
          final brickH = min(44.0, max(24.0, (cellH - 46) / kCapacity));
          return AnimatedBuilder(
            animation: _boardAnim,
            builder: (_, child) => Opacity(
              opacity: Curves.easeOut.transform(_boardAnim.value),
              child: Transform.translate(
                  offset: Offset(0, 26 * (1 - _boardAnim.value)), child: child),
            ),
            child: Center(
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  for (var i = 0; i < _towers.length; i++)
                    SizedBox(
                      width: cellW,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _tapTower(i),
                        child: AnimatedBuilder(
                          animation: _pulseAnim,
                          builder: (_, __) => _TowerView(
                            bricks: _towers[i],
                            selected: _selected == i,
                            hinted: _hintFrom == i || _hintTo == i,
                            wrong: _wrongTower == i,
                            placed: _placedTower == i,
                            sealed: _sealedTower == i,
                            idle: _idleFrom == i,
                            pulse: _pulseAnim.value,
                            brickH: brickH,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
        child: Row(children: [
          Expanded(
              child: _powerBtn(Icons.undo_rounded, 'Undo', _undo,
                  enabled: _undoStack.isNotEmpty)),
          const SizedBox(width: 10),
          Expanded(
              child:
                  _powerBtn(Icons.lightbulb_rounded, 'Hint', _hint, ad: true)),
          const SizedBox(width: 10),
          Expanded(
              child: _powerBtn(Icons.add_box_rounded, '+Bay', _extraTower,
                  ad: true, enabled: !_extraTowerUsed)),
          const SizedBox(width: 10),
          Expanded(
              child: _powerBtn(
                  Icons.refresh_rounded, 'Restart', () => _beginLevel(_level))),
        ]),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _powerBtn(IconData icon, String label, VoidCallback onTap,
      {bool ad = false, bool enabled = true}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: enabled
                    ? const [Color(0xFF0EA5E9), Color(0xFF5B2EE5)]
                    : const [Color(0xFF4A4E73), Color(0xFF343856)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _gold.withOpacity(0.7)),
            boxShadow: const [
              BoxShadow(
                  color: Colors.black45, blurRadius: 6, offset: Offset(0, 3))
            ],
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon,
                    color: enabled ? Colors.white : Colors.white38, size: 22),
                if (ad)
                  const Padding(
                    padding: EdgeInsets.only(left: 3),
                    child: Icon(Icons.play_circle_fill_rounded,
                        color: _goldLight, size: 14),
                  ),
              ]),
              const SizedBox(height: 2),
              Text(label,
                  style: TextStyle(
                      color: enabled ? _cream : Colors.white38,
                      fontSize: 13,
                      fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _popupShell({required Widget child}) {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.62),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.82, end: 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.elasticOut,
          builder: (_, scale, c) => Transform.scale(scale: scale, child: c),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 380),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [Color(0xFF3B2A72), Color(0xFF241A4D)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: _gold, width: 2.5),
              boxShadow: [
                BoxShadow(
                    color: _gold.withOpacity(0.35),
                    blurRadius: 28,
                    spreadRadius: 2),
                const BoxShadow(color: Colors.black87, blurRadius: 20),
              ],
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _pausePopup() {
    return _popupShell(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.rocket_launch, color: _goldLight, size: 46),
        const SizedBox(height: 8),
        const Text('Paused',
            style: TextStyle(
                color: _cream, fontSize: 30, fontWeight: FontWeight.w900)),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _roundToggle(Icons.music_note_rounded, Icons.music_off_rounded,
              _musicOn, _toggleMusic, 'Music'),
          const SizedBox(width: 36),
          _roundToggle(Icons.volume_up_rounded, Icons.volume_off_rounded,
              _soundOn, _toggleSound, 'Sound'),
        ]),
        const SizedBox(height: 20),
        SizedBox(
            width: double.infinity,
            child: _bigButton('Resume', Icons.play_arrow_rounded, () {
              _playSfx('click');
              setState(() => _paused = false);
              _armIdleHint();
            }, fontSize: 19)),
        const SizedBox(height: 10),
        SizedBox(
            width: double.infinity,
            child: _bigButton('Restart Level', Icons.refresh_rounded, () {
              _playSfx('click');
              _beginLevel(_level);
            },
                colors: const [Color(0xFF0EA5E9), Color(0xFF5B2EE5)],
                fontSize: 17)),
        const SizedBox(height: 10),
        SizedBox(
            width: double.infinity,
            child: _bigButton('Home', Icons.home_rounded, _goHome,
                colors: const [Color(0xFF3E7BFA), Color(0xFF1D4ED8)],
                fontSize: 17)),
      ]),
    );
  }

  Widget _endPopup() {
    if (_won) {
      return _popupShell(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🚀', style: TextStyle(fontSize: 44)),
          const SizedBox(height: 4),
          const Text('Cargo Loaded!',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: _cream, fontSize: 29, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var s = 0; s < 3; s++)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 420 + s * 260),
                curve: Curves.elasticOut,
                builder: (_, v, __) => Transform.scale(
                  scale: v,
                  child: Icon(Icons.star_rounded,
                      size: s == 1 ? 58 : 46,
                      color: s < _earnedStars ? _gold : Colors.white24),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _chip(Icons.star_rounded, 'Score $_score', _goldLight),
                _chip(Icons.monetization_on, '+$_earnedCoins coins', _gold),
                _chip(Icons.swap_horiz_rounded, '$_movesUsed moves',
                    const Color(0xFF7DF0FF)),
              ]),
          const SizedBox(height: 20),
          SizedBox(
              width: double.infinity,
              child: _bigButton(
                  'NEXT LEVEL ${_level + 1}', Icons.arrow_forward_rounded, () {
                _playSfx('click');
                _startLevel(_level + 1);
              }, fontSize: 19)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: _bigButton('Replay', Icons.refresh_rounded, () {
              _playSfx('click');
              _beginLevel(_level);
            },
                    colors: const [Color(0xFF0EA5E9), Color(0xFF5B2EE5)],
                    fontSize: 16)),
            const SizedBox(width: 10),
            Expanded(
                child: _bigButton('Home', Icons.home_rounded, _goHome,
                    colors: const [Color(0xFF3E7BFA), Color(0xFF1D4ED8)],
                    fontSize: 16)),
          ]),
        ]),
      );
    }
    return _popupShell(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('📦', style: TextStyle(fontSize: 44)),
        const SizedBox(height: 4),
        const Text('The station needs you!',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: _cream, fontSize: 27, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(_loseReason,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFE6E0FF), fontSize: 16)),
        const SizedBox(height: 12),
        _chip(Icons.rocket_launch, 'Bays loaded: $_doneCount / $_colourTotal',
            _goldLight),
        const SizedBox(height: 20),
        if (!_secondChanceUsed) ...[
          SizedBox(
              width: double.infinity,
              child: _bigButton('Second Chance  +15 Moves',
                  Icons.play_circle_fill_rounded, _secondChance,
                  fontSize: 17)),
          const SizedBox(height: 10),
        ],
        Row(children: [
          Expanded(
              child: _bigButton('Retry', Icons.refresh_rounded, () {
            _playSfx('click');
            _beginLevel(_level);
          },
                  colors: const [Color(0xFF0EA5E9), Color(0xFF5B2EE5)],
                  fontSize: 16)),
          const SizedBox(width: 10),
          Expanded(
              child: _bigButton('Home', Icons.home_rounded, _goHome,
                  colors: const [Color(0xFF3E7BFA), Color(0xFF1D4ED8)],
                  fontSize: 16)),
        ]),
      ]),
    );
  }

  Widget _adOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.55),
        alignment: Alignment.center,
        child: const Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: _gold),
          SizedBox(height: 14),
          Text('Loading ad…',
              style: TextStyle(
                  color: _cream, fontSize: 17, fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }
}

// ---------------- tower ----------------

class _TowerView extends StatelessWidget {
  const _TowerView({
    required this.bricks,
    required this.selected,
    required this.hinted,
    required this.wrong,
    required this.placed,
    required this.sealed,
    required this.idle,
    required this.brickH,
    this.pulse = 0,
  });
  final List<int> bricks;
  final bool selected;
  final bool hinted;
  final bool wrong;
  final bool placed;
  final bool sealed;
  final bool idle;
  final double brickH;
  final double pulse;

  @override
  Widget build(BuildContext context) {
    final done = isTowerDone(bricks);
    final group = topGroupSize(bricks);
    final glow = hinted || idle || selected;
    final shake = wrong ? sin(pulse * pi * 6) * 5 : 0.0;
    return Transform.translate(
      offset: Offset(shake, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // Launch light / dock lights
        SizedBox(
          height: 24,
          child: done
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(width: 3, height: 22, color: _goldLight),
                  Transform.translate(
                    offset: const Offset(0, -7),
                    child: Icon(Icons.rocket_launch,
                        color: _brickColors[bricks.first], size: 22),
                  ),
                ])
              : Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Container(
                        width: 14,
                        height: 13,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                              colors: [_stone, _stoneDark],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter),
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3)),
                          border:
                              Border.all(color: Colors.black.withOpacity(0.35)),
                        ),
                      ),
                  ],
                ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.fromLTRB(5, 5, 5, 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
              const Color(0xFF334155).withOpacity(0.92),
              const Color(0xFF111C33).withOpacity(0.95),
            ], begin: Alignment.topCenter, end: Alignment.bottomCenter),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: done
                  ? _gold
                  : glow
                      ? Color.lerp(_gold, Colors.white, pulse * 0.6)!
                      : Colors.white.withOpacity(0.28),
              width: glow || done ? 2.6 : 1.2,
            ),
            boxShadow: [
              if (glow || sealed)
                BoxShadow(
                    color: _gold.withOpacity(0.35 + pulse * 0.35),
                    blurRadius: 16 + pulse * 10,
                    spreadRadius: 1),
              const BoxShadow(
                  color: Colors.black54, blurRadius: 8, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var slot = kCapacity - 1; slot >= 0; slot--)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.6),
                  child: slot < bricks.length
                      ? _brick(bricks[slot],
                          lifted: selected && slot >= bricks.length - group,
                          fresh: placed && slot >= bricks.length - group)
                      : Container(
                          height: brickH,
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.22),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                                color: Colors.white.withOpacity(0.14)),
                          ),
                        ),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _brick(int colour, {required bool lifted, required bool fresh}) {
    final base = _brickColors[colour];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutBack,
      transform: Matrix4.translationValues(0, lifted ? -7 : 0, 0),
      height: brickH,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          Color.lerp(base, Colors.white, 0.45)!,
          base,
          Color.lerp(base, Colors.black, 0.28)!,
        ], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
            color: lifted ? Colors.white : Colors.black.withOpacity(0.35),
            width: lifted ? 2 : 1),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(lifted ? 0.55 : 0.35),
              blurRadius: lifted ? 8 : 3,
              offset: Offset(0, lifted ? 5 : 2)),
          if (fresh) BoxShadow(color: base.withOpacity(0.7), blurRadius: 12),
        ],
      ),
      child: Stack(children: [
        // Gloss shine
        Positioned(
          left: 5,
          right: 5,
          top: 3,
          height: brickH * 0.32,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.35),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        // Crate straps
        Positioned.fill(
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (var i = 0; i < 2; i++)
              Container(width: 2, color: Colors.black.withOpacity(0.16)),
          ]),
        ),
        Center(
          child: Icon(_brickIcons[colour],
              color: Colors.white.withOpacity(0.92),
              size: brickH * 0.58,
              shadows: const [
                Shadow(
                    color: Colors.black54, blurRadius: 3, offset: Offset(0, 1))
              ]),
        ),
      ]),
    );
  }
}

// ---------------- background & confetti ----------------

class _SpaceBackground extends StatelessWidget {
  const _SpaceBackground();
  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _SpacePainter(), size: Size.infinite);
  }
}

class _SpacePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF020617), Color(0xFF071A33), Color(0xFF0B2A4A)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    // Stars (deterministic)
    final rng = Random(37);
    final starPaint = Paint()..color = Colors.white;
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.55;
      starPaint.color = Colors.white.withOpacity(0.35 + rng.nextDouble() * 0.6);
      canvas.drawCircle(Offset(x, y), rng.nextDouble() * 1.7 + 0.5, starPaint);
    }

    // Ringed planet with glow
    final planetC = Offset(size.width * 0.84, size.height * 0.10);
    canvas.drawCircle(
        planetC,
        44,
        Paint()
          ..color = _goldLight.withOpacity(0.20)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26));
    canvas.drawCircle(planetC, 27, Paint()..color = const Color(0xFF7DD3FC));
    canvas.drawCircle(Offset(planetC.dx - 9, planetC.dy - 6), 5,
        Paint()..color = const Color(0xFF38BDF8));
    canvas.drawCircle(Offset(planetC.dx + 8, planetC.dy + 10), 4,
        Paint()..color = const Color(0xFF38BDF8));

    canvas.drawOval(
        Rect.fromCenter(center: planetC, width: 92, height: 26),
        Paint()
          ..color = _gold.withOpacity(0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);

    // Distant space-station silhouette
    final sil = Paint()..color = const Color(0xFF0A1830);
    final baseY = size.height * 0.90;
    void tower(double x, double w, double h) {
      canvas.drawRect(Rect.fromLTWH(x, baseY - h, w, h), sil);
      for (var i = 0; i < 3; i++) {
        canvas.drawRect(
            Rect.fromLTWH(x + i * w / 3, baseY - h - 12, w / 3 - 4, 12), sil);
      }
      // Lit windows
      final win = Paint()..color = _gold.withOpacity(0.85);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x + w / 2 - 4, baseY - h + 22, 8, 13),
              const Radius.circular(4)),
          win);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x + w / 2 - 4, baseY - h + 52, 8, 13),
              const Radius.circular(4)),
          win);
    }

    tower(size.width * 0.02, 56, 170);
    tower(size.width * 0.16, 44, 120);
    tower(size.width * 0.80, 60, 190);
    tower(size.width * 0.68, 42, 115);
    canvas.drawRect(Rect.fromLTWH(0, baseY - 58, size.width, 58), sil);

    // Hills / ground
    final hill = Paint()..color = const Color(0xFF061224);
    final path = Path()
      ..moveTo(0, size.height * 0.94)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.885,
          size.width * 0.55, size.height * 0.94)
      ..quadraticBezierTo(
          size.width * 0.8, size.height * 0.99, size.width, size.height * 0.94)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, hill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rng = Random(7);
    for (var i = 0; i < 110; i++) {
      final x0 = rng.nextDouble() * size.width;
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final y = -30 + (size.height + 60) * (t * speed);
      final sway = sin((t * 6 + i) * 2.2) * 16;
      final color = _brickColors[i % _brickColors.length]
          .withOpacity((1 - t).clamp(0.0, 1.0));
      final paint = Paint()..color = color;
      canvas.save();
      canvas.translate(x0 + sway, y);
      canvas.rotate(t * 9 + i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTWH(-5, -3, 10, 6), const Radius.circular(2)),
          paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}
