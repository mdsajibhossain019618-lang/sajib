// Crystal Cave Match — premium amethyst/sapphire/ice match-3.
// Splash -> Home -> How to Play -> Game -> Win/Lose, level select,
// More Games (50 logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Hammer / Rainbow / Shuffle /
// +5 Moves), fixed banner, interstitial every 10 levels, separate
// Music/Sound toggles, background-e gele music+sfx+timer pause,
// resume shudhu toggle on thakle. App-er vitore dashboard nai.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'crystal.dart';
import 'more_games.dart';
import 'push.dart';

/// Crystal flavours: name + gradient colours, index = gem colour.
const _crystals = <(String, Color, Color, Color)>[
  ('Amethyst', Color(0xFFD8B4FE), Color(0xFF9B5CFF), Color(0xFF5B21B6)),
  ('Sapphire', Color(0xFF93C5FD), Color(0xFF2E7CF6), Color(0xFF1E3A8A)),
  ('Ice', Color(0xFFCFFAFE), Color(0xFF54E0FF), Color(0xFF0E7490)),
  ('Emerald', Color(0xFFA7F3D0), Color(0xFF2EE6A8), Color(0xFF047857)),
  ('Ruby', Color(0xFFFECDD3), Color(0xFFFF4D6D), Color(0xFF9F1239)),
  ('Topaz', Color(0xFFFDE68A), Color(0xFFFFB703), Color(0xFFB45309)),
  ('Rose', Color(0xFFFBCFE8), Color(0xFFFF8FC2), Color(0xFFBE185D)),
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
      await music.setVolume(0.42);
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

  /// Foreground-e fire ele shudhu toggle on thaklei music resume.
  Future<void> resume() async {
    if (musicOn && _started) {
      try {
        await music.play();
      } catch (_) {}
    }
  }
}

enum _Screen { splash, home, howTo, game, win, lose, moreGames }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _audio = _Audio();
  final _rng = Random();
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _level = 1;
  int _unlocked = 1;
  int _coins = 0;
  int _best = 0;

  Grid? _grid;
  LevelSpec _spec = specForLevel(1);
  int _moves = 0;
  int _score = 0;
  int _combo = 0;
  int _seconds = 0;
  int _totalSeconds = 1;
  Pos? _selected;
  final Set<int> _clearing = {}; // gem ids mid clear-animation
  final Set<Pos> _hinted = {};
  List<Pos> _burstCells = [];
  Pos? _shakePos;
  bool _busy = false; // swap/cascade animation running
  bool _paused = false;
  bool _adBusy = false;
  bool _hammerArmed = false;
  bool _secondChanceUsed = false;
  String _loseReason = '';
  int _entranceKey = 0;
  String _floatText = '';
  int _floatSeq = 0;
  Timer? _timer;
  Timer? _idleTimer;
  List<MoreGame> _moreGames = kMoreGames;

  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 600));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    MoreGamesService.instance.refresh().then((g) {
      if (mounted) setState(() => _moreGames = g);
    });
    PushService.instance.foregroundMessage.addListener(_onPush);
    Future.delayed(const Duration(milliseconds: 2300), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
        _audio.startMusic();
      }
    });
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    if (msg == null || !mounted) return;
    _toast(pushToastText(
        title: msg.notification?.title,
        body: msg.notification?.body,
        data: msg.data));
  }

  Future<void> _loadPrefs() async {
    _prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _unlocked = _prefs!.getInt('unlocked') ?? 1;
      _level = _unlocked;
      _coins = _prefs!.getInt('coins') ?? 0;
      _best = _prefs!.getInt('best') ?? 0;
      _audio.musicOn = _prefs!.getBool('music') ?? true;
      _audio.soundOn = _prefs!.getBool('sound') ?? true;
    });
    _audio.play('splash');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      // Background-e gele music + sfx bondho, game timer-o pause.
      _audio.pauseAll();
      if (_screen == _Screen.game && !_adBusy) {
        setState(() => _paused = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      _audio.resume(); // shudhu Music toggle on thakle
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _idleTimer?.cancel();
    _pulse.dispose();
    _burst.dispose();
    super.dispose();
  }

  void _save() {
    _prefs?.setInt('unlocked', _unlocked);
    _prefs?.setInt('coins', _coins);
    _prefs?.setInt('best', _best);
    _prefs?.setBool('music', _audio.musicOn);
    _prefs?.setBool('sound', _audio.soundOn);
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    _spec = specForLevel(level);
    setState(() {
      _level = level;
      _grid = generateBoard(_spec.colors, _rng);
      _moves = _spec.moves;
      _seconds = _spec.seconds;
      _totalSeconds = _spec.seconds;
      _score = 0;
      _combo = 0;
      _selected = null;
      _clearing.clear();
      _hinted.clear();
      _burstCells = [];
      _busy = false;
      _paused = false;
      _hammerArmed = false;
      _secondChanceUsed = false;
      _floatText = '';
      _entranceKey++;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
    _resetIdleHint();
    _audio.startMusic();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) {
        return;
      }
      setState(() => _seconds = max(0, _seconds - 1));
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0 && !_busy) _lose('Time sesh!');
    });
  }

  void _resetIdleHint() {
    _idleTimer?.cancel();
    _hinted.clear();
    _idleTimer = Timer(const Duration(seconds: 9), () {
      if (!mounted || _screen != _Screen.game || _busy || _paused) return;
      final move = _grid == null ? null : findPossibleMove(_grid!);
      if (move != null) {
        setState(() => _hinted.addAll([move.$1, move.$2]));
      }
    });
  }

  bool get _inputLocked => _busy || _paused || _adBusy || _grid == null;

  void _tapCell(Pos pos) {
    if (_inputLocked) return;
    _resetIdleHint();
    if (_hammerArmed) {
      setState(() => _hammerArmed = false);
      _audio.play('hammer');
      Backend.instance.log('powerup', {'kind': 'hammer', 'level': _level});
      _runCascades(seed: {pos});
      return;
    }
    final sel = _selected;
    if (sel == null) {
      _audio.play('click');
      setState(() => _selected = pos);
      return;
    }
    if (sel == pos) {
      setState(() => _selected = null);
      return;
    }
    if ((sel.$1 - pos.$1).abs() + (sel.$2 - pos.$2).abs() == 1) {
      _trySwap(sel, pos);
    } else {
      _audio.play('click');
      setState(() => _selected = pos);
    }
  }

  void _swipeCell(Pos pos, Offset velocity) {
    if (_inputLocked || _hammerArmed) return;
    if (velocity.distance < 140) return;
    final Pos target;
    if (velocity.dx.abs() > velocity.dy.abs()) {
      target = (pos.$1, pos.$2 + (velocity.dx > 0 ? 1 : -1));
    } else {
      target = (pos.$1 + (velocity.dy > 0 ? 1 : -1), pos.$2);
    }
    if (target.$1 < 0 ||
        target.$1 >= kRows ||
        target.$2 < 0 ||
        target.$2 >= kCols) {
      return;
    }
    _resetIdleHint();
    _trySwap(pos, target);
  }

  Future<void> _trySwap(Pos a, Pos b) async {
    if (_inputLocked) return;
    final grid = _grid!;
    final gemA = grid[a.$1][a.$2]!;
    final gemB = grid[b.$1][b.$2]!;
    setState(() {
      _busy = true;
      _selected = null;
      _hinted.clear();
    });
    _audio.play('swap');
    swapCells(grid, a, b);
    setState(() {});
    await Future.delayed(const Duration(milliseconds: 230));
    if (!mounted) return;

    if (gemA.isRainbow || gemB.isRainbow) {
      // Rainbow bomb: clears every gem of the swapped colour
      // (rainbow + rainbow = whole board).
      setState(() => _moves--);
      final rainbowPos = gemA.isRainbow ? b : a;
      final other = gemA.isRainbow ? gemB : gemA;
      _audio.play('rainbow');
      await _runCascades(seed: rainbowClears(grid, rainbowPos, other.color));
      return;
    }

    final groups = findMatches(grid);
    if (groups.isEmpty) {
      // Invalid swap: gems slide back, NO move lost.
      _audio.play('wrong');
      swapCells(grid, a, b);
      setState(() => _shakePos = b);
      await Future.delayed(const Duration(milliseconds: 260));
      if (!mounted) return;
      setState(() {
        _shakePos = null;
        _busy = false;
      });
      _resetIdleHint();
      return;
    }
    setState(() => _moves--);
    await _runCascades(groups: groups, swapped: [a, b]);
  }

  /// Clear -> score (after the clear animation) -> gravity/refill ->
  /// repeat while cascades keep matching. [seed] is a direct clear
  /// set (hammer / rainbow); [groups] a match resolution.
  Future<void> _runCascades({
    Set<Pos>? seed,
    List<MatchGroup> groups = const [],
    List<Pos> swapped = const [],
  }) async {
    final grid = _grid!;
    setState(() => _busy = true);
    var cascade = 1;
    var first = true;
    while (mounted && ((first && seed != null) || groups.isNotEmpty)) {
      final births = <Pos, Special>{};
      Set<Pos> clear;
      if (first && seed != null) {
        clear = expandClears(grid, seed);
      } else {
        for (final g in groups) {
          final birth = specialBirthCell(g, swapped);
          if (birth != null) births[birth] = specialForGroup(g);
        }
        clear = {for (final g in groups) ...g.cells}..removeAll(births.keys);
        clear = expandClears(grid, clear)..removeAll(births.keys);
      }
      final clearedCount = clear.length;
      setState(() {
        _combo = cascade;
        _clearing
          ..clear()
          ..addAll([
            for (final p in clear)
              if (grid[p.$1][p.$2] != null) grid[p.$1][p.$2]!.id
          ]);
        _burstCells = clear.toList();
      });
      _burst.forward(from: 0);
      if (!(first && seed != null)) {
        _audio.play(births.values.contains(Special.rainbow)
            ? 'rainbow'
            : clearedCount > 6
                ? 'blast'
                : cascade > 1
                    ? 'cascade'
                    : 'pop');
      }
      // Clear animation first; score lands only after it.
      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      births.forEach((pos, special) {
        final gem = grid[pos.$1][pos.$2];
        if (gem == null) return;
        gem.special = special;
        if (special == Special.rainbow) gem.color = kRainbow;
      });
      for (final p in clear) {
        grid[p.$1][p.$2] = null;
      }
      final gained = cascadeScore(clearedCount, cascade, groups);
      setState(() {
        _score += gained;
        _floatText = cascade > 1 ? '+$gained  COMBO x$cascade' : '+$gained';
        _floatSeq++;
        _clearing.clear();
      });
      applyGravity(grid, _spec.colors, _rng);
      setState(() {});
      await Future.delayed(const Duration(milliseconds: 330));
      if (!mounted) return;
      first = false;
      swapped = const [];
      groups = findMatches(grid);
      cascade++;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _burstCells = [];
    });
    _afterResolve();
  }

  void _afterResolve() {
    if (_score >= _spec.target) {
      _win();
      return;
    }
    if (_moves <= 0) {
      _lose('Move sesh!');
      return;
    }
    if (_seconds <= 0) {
      _lose('Time sesh!');
      return;
    }
    if (!hasPossibleMove(_grid!)) {
      // Dead board: auto-reshuffle, player never stuck.
      _audio.play('shuffle');
      _toast('Ar move nai — crystal reshuffle hocche!');
      setState(() => reshuffle(_grid!, _spec.colors, _rng));
    }
    _resetIdleHint();
  }

  void _win() {
    _timer?.cancel();
    _idleTimer?.cancel();
    _audio.play('win');
    final reward = 50 + _moves * 5 + _seconds;
    setState(() {
      _coins += reward;
      _best = max(_best, _score);
      _unlocked = max(_unlocked, _level + 1);
      _screen = _Screen.win;
    });
    _save();
    Backend.instance.log('game_end', {
      'level': _level,
      'score': _score,
      'result': 'win',
      'coins': _coins,
    });
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Crystal Cave Match'});
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    _idleTimer?.cancel();
    _audio.play('lose');
    setState(() {
      _best = max(_best, _score);
      _loseReason = why;
      _screen = _Screen.lose;
    });
    _save();
    Backend.instance.log('game_end', {
      'level': _level,
      'score': _score,
      'result': 'lose',
      'reason': why,
    });
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Crystal Cave Match'});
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

  void _rewarded(void Function() apply) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        apply();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun');
      },
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
      duration: const Duration(seconds: 2),
    ));
  }

  // ---------- shared premium chrome ----------

  Widget _bg(Widget child) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0B0524),
            Color(0xFF241047),
            Color(0xFF3B1470),
            Color(0xFF123B6E),
          ],
          stops: [0, 0.4, 0.75, 1],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _CavePainter(_pulse))),
        child,
      ]),
    );
  }

  Widget _pill(IconData icon, String text, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.38),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: color ?? const Color(0xFF7DF9FF)),
        const SizedBox(width: 5),
        Text(text,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14)),
      ]),
    );
  }

  Widget _bigButton(
      String label, IconData icon, List<Color> colors, VoidCallback onTap,
      {String? sub}) {
    return GestureDetector(
      onTap: () {
        _audio.play('click');
        onTap();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.4),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.55),
                blurRadius: 16,
                offset: const Offset(0, 6)),
          ],
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.25),
              border: Border.all(color: Colors.white.withOpacity(0.6)),
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic)),
              if (sub != null)
                Text(sub,
                    style: TextStyle(
                        color: Colors.white.withOpacity(0.9),
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
            ]),
          ),
          const Icon(Icons.chevron_right, color: Colors.white, size: 28),
        ]),
      ),
    );
  }

  Widget _toggle(String label, IconData icon, bool on, VoidCallback tap) {
    return GestureDetector(
      onTap: tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(on ? 0.95 : 0.45),
          borderRadius: BorderRadius.circular(99),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 8,
                offset: const Offset(0, 3)),
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              size: 19, color: on ? const Color(0xFF5B21B6) : Colors.black54),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: on ? const Color(0xFF241047) : Colors.black54)),
          const SizedBox(width: 6),
          Icon(on ? Icons.check_circle : Icons.cancel,
              size: 16, color: on ? const Color(0xFF1E9E6A) : Colors.black45),
        ]),
      ),
    );
  }

  Widget _togglesRow() {
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      _toggle('Music', Icons.music_note, _audio.musicOn, () {
        setState(() => _audio.musicOn = !_audio.musicOn);
        _save();
        if (_audio.musicOn) {
          _audio.startMusic();
        } else {
          _audio.music.pause();
        }
      }),
      const SizedBox(width: 12),
      _toggle('Sound', Icons.volume_up, _audio.soundOn, () {
        setState(() => _audio.soundOn = !_audio.soundOn);
        _save();
        if (_audio.soundOn) _audio.play('click');
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_screen) {
      _Screen.splash => _splash(),
      _Screen.home => _home(),
      _Screen.howTo => _howToScreen(),
      _Screen.game => _game(),
      _Screen.win => _end(true),
      _Screen.lose => _end(false),
      _Screen.moreGames => _moreGamesScreen(),
    };
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(child: _bg(SafeArea(child: body))),
        if (_adBusy)
          Container(
            color: Colors.black.withOpacity(0.55),
            child: const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: Color(0xFFC084FC)),
                SizedBox(height: 14),
                Text('Test ad load hocche...',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
      // Fixed reserved banner space: never blocks board taps.
      bottomNavigationBar: const BannerAdBox(),
    );
  }

  Widget _logo(double size, double radius) {
    return ScaleTransition(
      scale: Tween(begin: 0.96, end: 1.04)
          .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFF9B5CFF).withOpacity(0.65),
                blurRadius: 38,
                spreadRadius: 3),
            BoxShadow(
                color: const Color(0xFF54E0FF).withOpacity(0.35),
                blurRadius: 60,
                spreadRadius: 8),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image.asset('assets/logo.png', width: size, height: size),
        ),
      ),
    );
  }

  Widget _splash() {
    return GestureDetector(
      onTap: () {
        setState(() => _screen = _Screen.home);
        _audio.startMusic();
      },
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _logo(190, 36),
          const SizedBox(height: 22),
          const Text('CRYSTAL CAVE',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  shadows: [Shadow(color: Colors.black45, blurRadius: 10)])),
          const Text('MATCH',
              style: TextStyle(
                  color: Color(0xFFC084FC),
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 10,
                  shadows: [Shadow(color: Colors.black45, blurRadius: 10)])),
          const SizedBox(height: 8),
          const Text('MATCH • BLAST • SHINE',
              style: TextStyle(
                  color: Color(0xFF7DF9FF),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3)),
        ]),
      ),
    );
  }

  Widget _home() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill(Icons.emoji_events, 'Best: $_best',
              color: const Color(0xFFFFD166)),
          _pill(Icons.monetization_on, '$_coins',
              color: const Color(0xFFFFD166)),
        ]),
        const SizedBox(height: 10),
        _logo(132, 30),
        const SizedBox(height: 10),
        const Text('CRYSTAL CAVE MATCH',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white,
                fontSize: 29,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                shadows: [Shadow(color: Colors.black45, blurRadius: 8)])),
        const Text('MATCH • BLAST • SHINE',
            style: TextStyle(
                color: Color(0xFF7DF9FF),
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
                fontSize: 12)),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.94),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 5)),
            ],
          ),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                    colors: [Color(0xFFC084FC), Color(0xFF5B21B6)]),
              ),
              child: const Icon(Icons.diamond, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  'Level $_level  •  target ${specForLevel(_level).target} score, '
                  '${specForLevel(_level).moves} move',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF241047),
                      fontSize: 15)),
            ),
            GestureDetector(
              onTap: _levelSelect,
              child: const Icon(Icons.grid_view, color: Color(0xFF5B21B6)),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        _bigButton(
            'PLAY',
            Icons.play_arrow,
            const [Color(0xFFC084FC), Color(0xFF7C3AED)],
            () => _startLevel(_level),
            sub: 'Level $_level theke shuru korun'),
        const SizedBox(height: 11),
        _bigButton('More Games', Icons.sports_esports,
            const [Color(0xFF38BDF8), Color(0xFF1D4ED8)], () {
          setState(() => _screen = _Screen.moreGames);
          MoreGamesService.instance.refresh().then((g) {
            if (mounted) setState(() => _moreGames = g);
          });
        }, sub: 'Amader baki game gulo dekhen'),
        const SizedBox(height: 11),
        _bigButton(
            'How to Play',
            Icons.help_outline,
            const [Color(0xFF2DD4BF), Color(0xFF0E7490)],
            () => setState(() => _screen = _Screen.howTo)),
        const SizedBox(height: 18),
        _togglesRow(),
      ]),
    );
  }

  Widget _howToScreen() {
    Widget rule(IconData icon, String title, String body) {
      return Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.94),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 10,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                  colors: [Color(0xFFC084FC), Color(0xFF5B21B6)]),
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Color(0xFF241047))),
              const SizedBox(height: 3),
              Text(body,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: Color(0xFF4C1D95))),
            ]),
          ),
        ]),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
      child: Column(children: [
        Row(children: [
          IconButton(
            onPressed: () => setState(() => _screen = _Screen.home),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
          const Text('How to Play',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.35),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _crystals.length; i++)
                Column(children: [
                  SizedBox(
                    width: 38,
                    height: 38,
                    child: CustomPaint(painter: _GemPainter(Gem(-i - 1, i))),
                  ),
                  const SizedBox(height: 3),
                  Text(_crystals[i].$1,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800)),
                ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        rule(
            Icons.swap_horiz,
            'Swap korun',
            'Pasher crystal-er sathe tap-tap ba swipe kore swap korun. '
                '3 ba tar beshi same crystal millei blast hobe. Bhul swap '
                'fire ashe — move nosto hoy na.'),
        rule(
            Icons.bolt,
            'Match-4 = Line Blast',
            '4 ta milale line crystal toiri hoy — match hole puro row '
                'ba column blast kore dey.'),
        rule(
            Icons.auto_awesome,
            'Match-5 = Rainbow Bomb',
            '5 ta milale rainbow bomb! Jekono crystal-er sathe swap '
                'korlei oi rong-er sob crystal blast.'),
        rule(
            Icons.local_fire_department,
            'Cascade Combo',
            'Crystal pore abar mille combo bare — score x2, x3 kore '
                'gun hoy. Target score move ar time sesh howar age tulun.'),
        rule(
            Icons.card_giftcard,
            'Power-up (Test Ad)',
            'Hammer, Rainbow, Shuffle ar +5 Moves — test ad dekhe '
                'power-up nin. Move na thakle board nijei reshuffle hoy.'),
        const SizedBox(height: 4),
        _bigButton(
            'PLAY',
            Icons.play_arrow,
            const [Color(0xFFC084FC), Color(0xFF7C3AED)],
            () => _startLevel(_level),
            sub: 'Level $_level theke shuru korun'),
      ]),
    );
  }

  void _levelSelect() {
    final count = max(30, _unlocked + 5);
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Level beche nin',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8),
              itemCount: count,
              itemBuilder: (_, i) {
                final lv = i + 1;
                final open = lv <= _unlocked;
                return GestureDetector(
                  onTap: open
                      ? () {
                          Navigator.pop(context);
                          _startLevel(lv);
                        }
                      : null,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: open
                              ? const [Color(0xFFC084FC), Color(0xFF7C3AED)]
                              : const [Color(0xFFB8B2C4), Color(0xFF8E87A3)]),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: open
                          ? Text('$lv',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900))
                          : const Icon(Icons.lock,
                              color: Colors.white, size: 17),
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

  // ---------- game screen ----------

  Widget _game() {
    final progress = (_score / _spec.target).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(children: [
        Row(children: [
          IconButton(
            onPressed: () => setState(() {
              _timer?.cancel();
              _idleTimer?.cancel();
              _screen = _Screen.home;
            }),
            icon: const Icon(Icons.home, color: Colors.white, size: 27),
          ),
          Text('LEVEL $_level',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1)),
          const Spacer(),
          _pill(Icons.swap_horiz, '$_moves',
              color: _moves <= 5
                  ? const Color(0xFFFF8A8A)
                  : const Color(0xFF7DF9FF)),
          const SizedBox(width: 7),
          _pill(Icons.timer, '${_seconds}s',
              color: _seconds <= 10
                  ? const Color(0xFFFF8A8A)
                  : const Color(0xFF7DF9FF)),
          IconButton(
            onPressed: () => setState(() => _paused = !_paused),
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                color: Colors.white),
          ),
        ]),
        Row(children: [
          const Icon(Icons.star, size: 19, color: Color(0xFFFFD166)),
          const SizedBox(width: 5),
          Text('$_score / ${_spec.target}',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 11,
                backgroundColor: Colors.black.withOpacity(0.4),
                valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD166)),
              ),
            ),
          ),
          if (_combo > 1) ...[
            const SizedBox(width: 8),
            _pill(Icons.local_fire_department, 'x$_combo',
                color: const Color(0xFFFF9E4D)),
          ],
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: (_seconds / _totalSeconds).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: Colors.black.withOpacity(0.35),
            valueColor: AlwaysStoppedAnimation(_seconds <= 10
                ? const Color(0xFFFF5D5D)
                : const Color(0xFF54E0FF)),
          ),
        ),
        if (_hammerArmed)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: _pill(
                Icons.construction, 'Hammer ready — crystal tap korun!',
                color: const Color(0xFFFFD166)),
          ),
        const SizedBox(height: 8),
        Expanded(child: _boardWidget()),
        const SizedBox(height: 10),
        Row(children: [
          _power(Icons.construction, 'Hammer', () {
            if (_inputLocked) return;
            _rewarded(() {
              _audio.play('golden');
              setState(() => _hammerArmed = true);
              _toast('Hammer ready — jekono crystal tap korun');
            });
          }),
          _power(Icons.auto_awesome, 'Rainbow', () {
            if (_inputLocked) return;
            _rewarded(() {
              _audio.play('rainbow');
              Backend.instance
                  .log('powerup', {'kind': 'rainbow', 'level': _level});
              setState(() {
                final r = _rng.nextInt(kRows), c = _rng.nextInt(kCols);
                final gem = _grid![r][c]!;
                gem.color = kRainbow;
                gem.special = Special.rainbow;
              });
              _toast('Rainbow bomb board-e elo!');
            });
          }),
          _power(Icons.shuffle, 'Shuffle', () {
            if (_inputLocked) return;
            _rewarded(() {
              _audio.play('shuffle');
              Backend.instance
                  .log('powerup', {'kind': 'shuffle', 'level': _level});
              setState(() {
                reshuffle(_grid!, _spec.colors, _rng);
                _selected = null;
                _hinted.clear();
              });
            });
          }),
          _power(Icons.more_time, '+5 Moves', () {
            if (_inputLocked) return;
            _rewarded(() {
              _audio.play('golden');
              Backend.instance
                  .log('powerup', {'kind': 'moves', 'level': _level});
              setState(() => _moves += 5);
              _toast('+5 move jog holo!');
            });
          }),
        ]),
      ]),
    );
  }

  Widget _power(IconData icon, String label, VoidCallback tap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.42),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: const Color(0xFFC084FC).withOpacity(0.8)),
            ),
            child: Column(children: [
              Icon(icon, color: const Color(0xFFC084FC), size: 22),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5)),
              const Text('TEST AD',
                  style: TextStyle(
                      color: Color(0xFF7DF9FF),
                      fontWeight: FontWeight.w900,
                      fontSize: 9.5)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _boardWidget() {
    final grid = _grid!;
    return LayoutBuilder(builder: (context, box) {
      final size = min(box.maxWidth, box.maxHeight);
      final cell = size / kCols;
      return Center(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2A1656), Color(0xFF170B38)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
                color: const Color(0xFF9B5CFF).withOpacity(0.75), width: 2),
            boxShadow: [
              BoxShadow(
                  color: const Color(0xFF9B5CFF).withOpacity(0.45),
                  blurRadius: 26,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(children: [
              for (var r = 0; r < kRows; r++)
                for (var c = 0; c < kCols; c++)
                  Positioned(
                    left: c * cell + 1.5,
                    top: r * cell + 1.5,
                    width: cell - 3,
                    height: cell - 3,
                    child: Container(
                      decoration: BoxDecoration(
                        color: (r + c).isEven
                            ? Colors.white.withOpacity(0.07)
                            : Colors.white.withOpacity(0.13),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
              for (var r = 0; r < kRows; r++)
                for (var c = 0; c < kCols; c++)
                  if (grid[r][c] != null) _gemWidget(grid[r][c]!, (r, c), cell),
              if (_burstCells.isNotEmpty)
                AnimatedBuilder(
                  animation: _burst,
                  builder: (_, __) {
                    final v = _burst.value;
                    if (v == 0 || v == 1) return const SizedBox.shrink();
                    return Stack(children: [
                      for (final pos in _burstCells)
                        for (var i = 0; i < 8; i++)
                          Positioned(
                            left: (pos.$2 + 0.5) * cell +
                                cos(i * 0.785) * cell * 0.55 * v -
                                3.5,
                            top: (pos.$1 + 0.5) * cell +
                                sin(i * 0.785) * cell * 0.55 * v -
                                3.5,
                            child: Opacity(
                              opacity: 1 - v,
                              child: Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFFD8B4FE),
                                ),
                              ),
                            ),
                          ),
                    ]);
                  },
                ),
              if (_floatText.isNotEmpty)
                Positioned(
                  top: size * 0.42,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_floatSeq),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 900),
                      builder: (_, v, child) => Opacity(
                        opacity: v < 0.7 ? 1 : 1 - (v - 0.7) / 0.3,
                        child: Transform.translate(
                            offset: Offset(0, -34 * v), child: child),
                      ),
                      child: Text(_floatText,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFFFD166),
                            fontSize: 27,
                            fontWeight: FontWeight.w900,
                            shadows: [
                              Shadow(color: Colors.black87, blurRadius: 8)
                            ],
                          )),
                    ),
                  ),
                ),
              if (_paused)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withOpacity(0.55),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          const Text('PAUSED',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 3)),
                          const SizedBox(height: 16),
                          _bigButton(
                              'Resume',
                              Icons.play_arrow,
                              const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)],
                              () => setState(() => _paused = false)),
                          const SizedBox(height: 14),
                          _togglesRow(),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
    });
  }

  Widget _gemWidget(Gem gem, Pos pos, double cell) {
    final selected = _selected == pos;
    final hinted = _hinted.contains(pos);
    final clearing = _clearing.contains(gem.id);
    return AnimatedPositioned(
      key: ValueKey(gem.id),
      duration: const Duration(milliseconds: 270),
      curve: Curves.easeOut,
      left: pos.$2 * cell + 2,
      top: pos.$1 * cell + 2,
      width: cell - 4,
      height: cell - 4,
      child: GestureDetector(
        onTap: () => _tapCell(pos),
        onPanEnd: (d) => _swipeCell(pos, d.velocity.pixelsPerSecond),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('in-$_entranceKey-${gem.id}'),
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 340 + (pos.$1 + pos.$2) * 42),
          curve: Curves.easeOutBack,
          builder: (_, v, child) =>
              Transform.scale(scale: v.clamp(0.0, 1.15), child: child),
          child: AnimatedScale(
            scale: clearing ? 1.35 : (selected ? 1.13 : (hinted ? 1.09 : 1)),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: AnimatedOpacity(
              opacity: clearing ? 0 : 1,
              duration: const Duration(milliseconds: 320),
              child: Transform.translate(
                offset: Offset(_shakePos == pos ? 4 : 0, 0),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(cell * 0.26),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFF2EE6A8)
                          : hinted
                              ? const Color(0xFFFFD166)
                              : Colors.transparent,
                      width: 3,
                    ),
                    boxShadow: selected || hinted
                        ? [
                            BoxShadow(
                                color: (selected
                                        ? const Color(0xFF2EE6A8)
                                        : const Color(0xFFFFD166))
                                    .withOpacity(0.75),
                                blurRadius: 14)
                          ]
                        : null,
                  ),
                  child: CustomPaint(painter: _GemPainter(gem)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------- end + more games ----------

  Widget _end(bool won) {
    final stars = !won
        ? 0
        : _moves >= 8
            ? 3
            : _moves >= 3
                ? 2
                : 1;
    return Stack(children: [
      if (won)
        Positioned.fill(child: CustomPaint(painter: _ConfettiPainter(_pulse))),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        child: Column(children: [
          const Spacer(),
          ScaleTransition(
            scale: Tween(begin: 0.94, end: 1.06).animate(
                CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
            child: Icon(won ? Icons.emoji_events : Icons.heart_broken,
                size: 96,
                color: won ? const Color(0xFFFFD166) : const Color(0xFFFF8A8A)),
          ),
          const SizedBox(height: 10),
          Text(won ? 'CRYSTALS SHINE!' : _loseReason.toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900)),
          if (!won)
            Text('Score $_score / target ${_spec.target}',
                style: const TextStyle(
                    color: Colors.white70, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              TweenAnimationBuilder<double>(
                key: ValueKey('star-$won-$i-$_level-$_score'),
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 500 + i * 260),
                curve: Curves.easeOutBack,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Icon(Icons.star,
                    size: 46,
                    color: i < stars
                        ? const Color(0xFFFFD166)
                        : Colors.white.withOpacity(0.3)),
              ),
          ]),
          const SizedBox(height: 14),
          _pill(Icons.star, 'Score: $_score', color: const Color(0xFFFFD166)),
          const SizedBox(height: 8),
          _pill(Icons.monetization_on, 'Coins: $_coins',
              color: const Color(0xFFFFD166)),
          const Spacer(),
          if (won)
            _bigButton('Next Level', Icons.arrow_forward,
                const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)], _nextLevel,
                sub: 'Level ${_level + 1}'),
          if (!won && !_secondChanceUsed) ...[
            _bigButton('Second Chance', Icons.favorite,
                const [Color(0xFFFF5D8F), Color(0xFFC9184A)], () {
              _rewarded(() {
                Backend.instance.log('second_chance', {'level': _level});
                setState(() {
                  _secondChanceUsed = true;
                  _moves += 5;
                  _seconds = max(_seconds, 45);
                  _totalSeconds = max(_totalSeconds, _seconds);
                  _paused = false;
                  _screen = _Screen.game;
                });
                _startTimer();
                _resetIdleHint();
              });
            }, sub: 'Test ad dekhe +5 move, +45s (ekbar-i)'),
            const SizedBox(height: 11),
          ],
          const SizedBox(height: 11),
          _bigButton(
              'Replay',
              Icons.replay,
              const [Color(0xFFC084FC), Color(0xFF7C3AED)],
              () => _startLevel(_level)),
          const SizedBox(height: 11),
          _bigButton(
              'Home',
              Icons.home,
              const [Color(0xFF38BDF8), Color(0xFF1D4ED8)],
              () => setState(() => _screen = _Screen.home)),
        ]),
      ),
    ]);
  }

  Widget _moreGamesScreen() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(children: [
        Row(children: [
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
          _pill(Icons.sports_esports, '${_moreGames.length}'),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.82),
            itemCount: _moreGames.length,
            itemBuilder: (_, i) {
              final g = _moreGames[i];
              return GestureDetector(
                onTap: () async {
                  _audio.play('click');
                  final uri = Uri.parse(g.storeUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.94),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.25),
                          blurRadius: 10,
                          offset: const Offset(0, 4)),
                    ],
                  ),
                  padding: const EdgeInsets.all(9),
                  child: Column(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.asset(
                          g.logoAsset,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            decoration: BoxDecoration(
                                gradient: LinearGradient(colors: g.colors)),
                            child: Center(
                                child: Icon(moreGameSymbol(g),
                                    color: Colors.white, size: 40)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(g.name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12.5,
                            color: Color(0xFF241047))),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Glossy faceted crystal per colour (distinct shape each), line
/// stripe for line-blast gems, swirling orb for the rainbow bomb.
class _GemPainter extends CustomPainter {
  _GemPainter(this.gem);
  final Gem gem;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (gem.isRainbow) {
      final center = rect.center;
      final radius = size.shortestSide * 0.44;
      canvas.drawCircle(
          center,
          radius + 3,
          Paint()
            ..color = Colors.white.withOpacity(0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = const SweepGradient(colors: [
            Color(0xFFFF4D6D),
            Color(0xFFFFB703),
            Color(0xFF2EE6A8),
            Color(0xFF54E0FF),
            Color(0xFF9B5CFF),
            Color(0xFFFF8FC2),
            Color(0xFFFF4D6D),
          ]).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
      final star = Path();
      for (var i = 0; i < 8; i++) {
        final ang = i * pi / 4;
        final rad = i.isEven ? radius * 0.55 : radius * 0.2;
        final p = center + Offset(cos(ang) * rad, sin(ang) * rad);
        if (i == 0) {
          star.moveTo(p.dx, p.dy);
        } else {
          star.lineTo(p.dx, p.dy);
        }
      }
      star.close();
      canvas.drawPath(star, Paint()..color = Colors.white);
      return;
    }

    final (_, light, base, dark) = _crystals[gem.color % _crystals.length];
    final path = _shapePath(gem.color, size);
    canvas.drawPath(
      path.shift(const Offset(0, 2.5)),
      Paint()
        ..color = dark.withOpacity(0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, base, dark],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
    final center = rect.center;
    final facet = Paint()
      ..color = Colors.white.withOpacity(0.4)
      ..strokeWidth = 1.1;
    for (final p in _shapePoints(gem.color, size)) {
      canvas.drawLine(center, p, facet);
    }
    final inner = _shapePath(gem.color, size * 0.52)
        .shift(Offset(size.width * 0.24, size.height * 0.2));
    canvas.drawPath(inner, Paint()..color = Colors.white.withOpacity(0.28));
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withOpacity(0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawOval(
      Rect.fromLTWH(size.width * 0.2, size.height * 0.1, size.width * 0.34,
          size.height * 0.18),
      Paint()..color = Colors.white.withOpacity(0.75),
    );
    if (gem.special == Special.lineH || gem.special == Special.lineV) {
      final horizontal = gem.special == Special.lineH;
      final band = horizontal
          ? Rect.fromLTWH(
              2, size.height * 0.42, size.width - 4, size.height * 0.16)
          : Rect.fromLTWH(
              size.width * 0.42, 2, size.width * 0.16, size.height - 4);
      canvas.drawRRect(RRect.fromRectAndRadius(band, const Radius.circular(4)),
          Paint()..color = Colors.white.withOpacity(0.92));
      final chev = Paint()
        ..color = dark
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      if (horizontal) {
        canvas.drawLine(Offset(size.width * 0.12, center.dy - 4),
            Offset(size.width * 0.05, center.dy), chev);
        canvas.drawLine(Offset(size.width * 0.12, center.dy + 4),
            Offset(size.width * 0.05, center.dy), chev);
        canvas.drawLine(Offset(size.width * 0.88, center.dy - 4),
            Offset(size.width * 0.95, center.dy), chev);
        canvas.drawLine(Offset(size.width * 0.88, center.dy + 4),
            Offset(size.width * 0.95, center.dy), chev);
      } else {
        canvas.drawLine(Offset(center.dx - 4, size.height * 0.12),
            Offset(center.dx, size.height * 0.05), chev);
        canvas.drawLine(Offset(center.dx + 4, size.height * 0.12),
            Offset(center.dx, size.height * 0.05), chev);
        canvas.drawLine(Offset(center.dx - 4, size.height * 0.88),
            Offset(center.dx, size.height * 0.95), chev);
        canvas.drawLine(Offset(center.dx + 4, size.height * 0.88),
            Offset(center.dx, size.height * 0.95), chev);
      }
    }
  }

  List<Offset> _shapePoints(int color, Size size) {
    final w = size.width, h = size.height;
    Offset p(double x, double y) => Offset(x * w, y * h);
    return switch (color % 7) {
      0 => [
          p(.5, .04),
          p(.9, .27),
          p(.9, .73),
          p(.5, .96),
          p(.1, .73),
          p(.1, .27)
        ],
      1 => [p(.5, .03), p(.92, .38), p(.5, .97), p(.08, .38)],
      2 => [p(.5, .02), p(.78, .3), p(.68, .98), p(.32, .98), p(.22, .3)],
      3 => [
          p(.24, .08),
          p(.76, .08),
          p(.94, .3),
          p(.94, .7),
          p(.76, .92),
          p(.24, .92),
          p(.06, .7),
          p(.06, .3)
        ],
      4 => [
          p(.5, .05),
          p(.82, .18),
          p(.95, .5),
          p(.82, .82),
          p(.5, .95),
          p(.18, .82),
          p(.05, .5),
          p(.18, .18)
        ],
      5 => [p(.5, .06), p(.94, .86), p(.06, .86)],
      _ => [p(.5, .04), p(.94, .38), p(.76, .94), p(.24, .94), p(.06, .38)],
    };
  }

  Path _shapePath(int color, Size size) {
    final pts = _shapePoints(color, size);
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      path.lineTo(pt.dx, pt.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant _GemPainter old) =>
      old.gem.color != gem.color || old.gem.special != gem.special;
}

/// Cave backdrop: stalactites, glowing crystal clusters, sparkles.
class _CavePainter extends CustomPainter {
  _CavePainter(this.pulse) : super(repaint: pulse);
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(18);
    final shaft = Path()
      ..moveTo(size.width * 0.38, 0)
      ..lineTo(size.width * 0.62, 0)
      ..lineTo(size.width * 0.85, size.height * 0.8)
      ..lineTo(size.width * 0.15, size.height * 0.8)
      ..close();
    canvas.drawPath(
        shaft, Paint()..color = const Color(0xFF7DF9FF).withOpacity(0.05));
    final rock = Paint()..color = const Color(0xFF150830).withOpacity(0.9);
    for (var i = 0; i < 9; i++) {
      final x = size.width * (i / 8) + (rng.nextDouble() - 0.5) * 24;
      final len = size.height * (0.05 + rng.nextDouble() * 0.09);
      final w = 16 + rng.nextDouble() * 30;
      final p = Path()
        ..moveTo(x - w, 0)
        ..lineTo(x + w, 0)
        ..lineTo(x, len)
        ..close();
      canvas.drawPath(p, rock);
    }
    void cluster(double cx, Color color, double scale) {
      for (final (dx, hgt, tilt) in [
        (-26.0, 54.0, -0.35),
        (0.0, 84.0, 0.0),
        (26.0, 62.0, 0.35),
        (12.0, 40.0, 0.18),
      ]) {
        final base = Offset(cx + dx * scale, size.height);
        final tip = base + Offset(sin(tilt) * hgt * scale, -hgt * scale);
        final half = 11 * scale;
        final p = Path()
          ..moveTo(base.dx - half, base.dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(base.dx + half, base.dy)
          ..close();
        canvas.drawPath(
            p,
            Paint()
              ..color = color.withOpacity(0.5)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawPath(p, Paint()..color = color.withOpacity(0.8));
        canvas.drawLine(
            tip,
            base,
            Paint()
              ..color = Colors.white.withOpacity(0.5)
              ..strokeWidth = 1.4);
      }
    }

    final glow = 0.75 + pulse.value * 0.25;
    cluster(size.width * 0.08, const Color(0xFF9B5CFF), glow);
    cluster(size.width * 0.93, const Color(0xFF54E0FF), glow);
    cluster(size.width * 0.3, const Color(0xFF2E7CF6), 0.55 * glow);
    cluster(size.width * 0.72, const Color(0xFFC084FC), 0.5 * glow);
    for (var i = 0; i < 42; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final tw = 0.25 + 0.75 * (0.5 + 0.5 * sin(pulse.value * 6.28 + i * 1.7));
      canvas.drawCircle(Offset(x, y), 1 + rng.nextDouble() * 2.2,
          Paint()..color = Colors.white.withOpacity(0.55 * tw));
    }
  }

  @override
  bool shouldRepaint(covariant _CavePainter old) => false;
}

/// Win confetti: falling crystal-coloured pieces.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.pulse) : super(repaint: pulse);
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [
      Color(0xFF9B5CFF),
      Color(0xFF54E0FF),
      Color(0xFFFFD166),
      Color(0xFFFF8FC2),
      Color(0xFF2EE6A8),
    ];
    final rng = Random(7);
    for (var i = 0; i < 70; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.12 + rng.nextDouble() * 0.25;
      final y = size.height * ((rng.nextDouble() + pulse.value * speed) % 1.0);
      final w = 5 + rng.nextDouble() * 6;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rng.nextDouble() * 3 + pulse.value * 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(-w / 2, -w / 4, w, w / 2), const Radius.circular(2)),
        Paint()..color = colors[i % colors.length].withOpacity(0.9),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => false;
}
