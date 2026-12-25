// Lantern River UI: splash, premium home, how-to, more-games,
// night-river lantern board, win/lose end screens. Indigo /
// orange / teal theme, glowing lanterns, staggered
// entrance, confetti. No dashboard anywhere in the app.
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
import 'lantern.dart';

const _midnight = Color(0xFF0D1233);
const _violet = Color(0xFF232A6B);
const _cyan = Color(0xFF2DE1C2);
const _amber = Color(0xFFFF8A3D);
const _ink = Color(0xFFFFF6E8);

/// Lantern glow per colour index (lantern.dart kColorNames order).
const _lanternColors = <Color>[
  Color(0xFFFF8A3D), // Orange
  Color(0xFF2DE1C2), // Teal
  Color(0xFFFF5E8A), // Rose
  Color(0xFFFFC93D), // Gold
  Color(0xFF9B6BFF), // Violet
  Color(0xFFFF6B57), // Coral
];

enum _Screen { splash, home, howTo, moreGames, playing }

class _FloatingLantern {
  _FloatingLantern(this.id, this.color, this.from);
  final int id;
  final int color;
  final Offset from;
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
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  int _selectedLevel = 1;
  int _bestScore = 0;
  int _bestLevel = 1;
  int _coins = 0;
  List<MoreGame> _moreGames = kMoreGames;

  LanternGame? _game;
  final Random _rng = Random();
  int _level = 1;
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _adBusy = false;
  Timer? _timer;
  int? _hintLane;
  Timer? _hintTimer;
  int? _shakeLane;
  final List<_FloatingLantern> _flying = [];
  int _flySeq = 0;
  final List<({int id, String text, Offset at})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _shakeAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));
  late final AnimationController _driftAnim = AnimationController(
      vsync: this, duration: const Duration(seconds: 9))
    ..repeat();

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
    // Background/inactive: music AND sfx stop, timer pauses (the
    // tick checks _inForeground). Resume music only if toggle on.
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
    _hintTimer?.cancel();
    _boardAnim.dispose();
    _pulseAnim.dispose();
    _confettiAnim.dispose();
    _shakeAnim.dispose();
    _driftAnim.dispose();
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
      await _music.setVolume(0.3);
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

  void _armTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final game = _game;
      if (!mounted ||
          game == null ||
          _ended ||
          _adBusy ||
          !_inForeground ||
          _screen != _Screen.playing) {
        return;
      }
      setState(() => game.tick());
      if (game.secondsLeft <= 5 && game.secondsLeft > 0) _playSfx('tick');
      if (game.secondsLeft <= 0 && game.inFlight == 0 && !game.isWon) {
        _lose('Time up! Lanterns still drift on the river.');
      }
    });
  }

  void _startLevel(int level) {
    _hintTimer?.cancel();
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _game = buildLevel(level, rng: _rng);
      _ended = false;
      _won = false;
      _loseReason = '';
      _hintLane = null;
      _shakeLane = null;
      _flying.clear();
      _popups.clear();
    });
    _boardAnim.forward(from: 0);
    Backend.instance.log('game_start', {'level': level});
    _armTimer();
  }

  void _tapLantern(int lane, int index, Offset globalPos) {
    final game = _game;
    if (game == null || _ended || _adBusy) return;
    final color = (lane < game.lanes.length && index < game.lanes[lane].length)
        ? game.lanes[lane][index]
        : -1;
    final outcome = game.tap(lane, index);
    switch (outcome) {
      case TapOutcome.correct:
        _playSfx('float');
        setState(() {
          _hintLane = null;
          _flying.add(_FloatingLantern(_flySeq++, color, globalPos));
        });
      case TapOutcome.wrongColor:
        _playSfx('splash');
        setState(() => _shakeLane = lane);
        _shakeAnim.forward(from: 0);
        _toast('Wrong colour! NEXT is ${kColorNames[game.nextColor]}.');
        if (game.hearts <= 0 && game.inFlight == 0) _lose('No hearts left!');
      case TapOutcome.blocked:
        _playSfx('splash');
        setState(() => _shakeLane = lane);
        _shakeAnim.forward(from: 0);
        _toast('Blocked! Only the front lantern can float.');
        if (game.hearts <= 0 && game.inFlight == 0) _lose('No hearts left!');
      case TapOutcome.ignored:
        break;
    }
  }

  void _lanternArrived(_FloatingLantern item) {
    final game = _game;
    if (!mounted || game == null) return;
    final points = game.arrive();
    _playSfx('dock');
    setState(() {
      _flying.remove(item);
      if (points > 0) {
        final size = MediaQuery.of(context).size;
        _popups.add((
          id: _popupSeq++,
          text: '+$points${game.combo > 1 ? '  x${game.combo}' : ''}',
          at: Offset(size.width / 2, 170),
        ));
      }
    });
    if (game.isWon) {
      _win();
    } else if (game.hearts <= 0) {
      _lose('No hearts left!');
    } else if (game.secondsLeft <= 0) {
      _lose('Time up! Lanterns still drift on the river.');
    }
  }

  void _win() {
    final game = _game!;
    _timer?.cancel();
    _playSfx('win');
    _confettiAnim.forward(from: 0);
    setState(() {
      _ended = true;
      _won = true;
      _coins += game.coinsEarned;
      if (game.score > _bestScore) _bestScore = game.score;
      if (_level + 1 > _bestLevel) _bestLevel = _level + 1;
      _selectedLevel = _level + 1;
    });
    _savePrefs();
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _bestLevel});
    Backend.instance.log('game_end', {
      'level': _level,
      'won': true,
      'score': game.score,
      'stars': game.stars
    });
    Backend.instance.log('level_up', {'level': _level + 1});
  }

  void _lose(String reason) {
    if (_ended) return;
    final game = _game!;
    _timer?.cancel();
    _playSfx('lose');
    setState(() {
      _ended = true;
      _won = false;
      _loseReason = reason;
      if (game.score > _bestScore) _bestScore = game.score;
    });
    _savePrefs();
    Backend.instance.log('game_end',
        {'level': _level, 'won': false, 'score': game.score, 'reason': reason});
  }

  void _nextLevel() {
    final next = _level + 1;
    // Interstitial every 10 levels, at the natural break between
    // levels (finishing level 10, 20, 30...).
    if (_level % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  void _rewarded(String powerup, VoidCallback apply) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('powerup', {'kind': powerup, 'level': _level});
        apply();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Test ad not ready — check internet and try again.');
      },
    );
  }

  void _powerExtraDock() {
    final game = _game;
    if (game == null || _ended) return;
    _rewarded('extra_dock', () {
      setState(() => game.extraDock());
      _playSfx('channel');
      _toast('Extra dock opened!');
    });
  }

  void _powerHint() {
    final game = _game;
    if (game == null || _ended) return;
    _rewarded('hint', () {
      final lane = game.hintLane();
      setState(() => _hintLane = lane < 0 ? null : lane);
      _playSfx('hint');
      _hintTimer?.cancel();
      _hintTimer = Timer(const Duration(milliseconds: 2600), () {
        if (mounted) setState(() => _hintLane = null);
      });
    });
  }

  void _powerShuffle() {
    final game = _game;
    if (game == null || _ended) return;
    _rewarded('shuffle', () {
      setState(() {
        game.shuffle(_rng);
        _hintLane = null;
      });
      _playSfx('shuffle');
      _toast('Lanterns shuffled!');
    });
  }

  void _powerTime() {
    final game = _game;
    if (game == null || _ended) return;
    _rewarded('extra_time', () {
      setState(() => game.addTime(20));
      _playSfx('levelup');
      _toast('+20 seconds!');
    });
  }

  void _secondChance() {
    final game = _game;
    if (game == null || game.secondChanceUsed) return;
    _rewarded('second_chance', () {
      if (!game.secondChance()) return;
      Backend.instance.log('second_chance', {'level': _level});
      setState(() {
        _ended = false;
        _won = false;
      });
      _playSfx('levelup');
      _toast('Second chance! 2 hearts + 30s.');
      _armTimer();
    });
  }

  Future<void> _openMoreGames() async {
    _playSfx('click');
    setState(() => _screen = _Screen.moreGames);
    final cached = await MoreGamesService.instance.cached();
    if (mounted) setState(() => _moreGames = cached);
    final fresh = await MoreGamesService.instance.refresh();
    if (mounted && _screen == _Screen.moreGames) {
      setState(() => _moreGames = fresh);
    }
  }

  Future<void> _openStore(MoreGame game) async {
    _playSfx('click');
    Backend.instance.log(
        'more_games_click', {'game': game.name, 'package': game.packageId});
    try {
      await launchUrl(Uri.parse(game.storeUrl),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      _toast('Could not open Play Store.');
    }
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _NightRiver()),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _driftAnim,
                builder: (_, __) =>
                    CustomPaint(painter: _GlowDriftPainter(_driftAnim.value)),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Expanded(child: _screenBody()),
                // Banner fixed at the bottom in reserved space: it
                // never overlaps or blocks taps on the game.
                const BannerAdBox(),
              ],
            ),
          ),
          if (_adBusy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: _cyan),
                      const SizedBox(height: 14),
                      Text('Loading test ad…',
                          style: TextStyle(
                              color: _ink.withOpacity(.9),
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _screenBody() {
    switch (_screen) {
      case _Screen.splash:
        return _splash();
      case _Screen.home:
        return _home();
      case _Screen.howTo:
        return _howTo();
      case _Screen.moreGames:
        return _moreGamesPage();
      case _Screen.playing:
        return _playing();
    }
  }

  Widget _logo(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .22),
        boxShadow: [
          BoxShadow(
              color: _cyan.withOpacity(.45),
              blurRadius: 34,
              spreadRadius: 2),
          BoxShadow(
              color: const Color(0xFFFF8A3D).withOpacity(.35),
              blurRadius: 44,
              offset: const Offset(0, 10)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .22),
        child: Image.asset('assets/logo.png', fit: BoxFit.cover),
      ),
    );
  }

  Widget _title(double fontSize) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [_amber, Color(0xFFFFC93D), Color(0xFFFF5E8A), _cyan],
      ).createShader(r),
      child: Text(
        'LANTERN\nRIVER',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: fontSize,
          height: 1.02,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
          color: Colors.white,
          shadows: const [Shadow(color: Colors.black45, blurRadius: 8)],
        ),
      ),
    );
  }

  Widget _splash() {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: .7, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.elasticOut,
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _logo(190),
            const SizedBox(height: 26),
            _title(38),
            const SizedBox(height: 26),
            const SizedBox(
              width: 150,
              child: LinearProgressIndicator(
                color: _cyan,
                backgroundColor: Colors.white24,
                minHeight: 5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(.55)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: _ink, fontWeight: FontWeight.w800, fontSize: 14)),
      ]),
    );
  }

  Widget _toggleRow(String label, IconData icon, bool on, VoidCallback tap) {
    return InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.09),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: on ? _cyan : Colors.white38, size: 20),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          Container(
            width: 42,
            height: 24,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: on ? _cyan : Colors.white24,
            ),
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            padding: const EdgeInsets.all(3),
            child: const CircleAvatar(radius: 9, backgroundColor: Colors.white),
          ),
        ]),
      ),
    );
  }

  Widget _home() {
    final spec = levelSpec(_selectedLevel);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _chip(Icons.monetization_on, '$_coins', _amber),
              _chip(Icons.emoji_events, 'Best $_bestScore', _cyan),
            ],
          ),
          const SizedBox(height: 16),
          _logo(158),
          const SizedBox(height: 14),
          _title(34),
          const SizedBox(height: 8),
          Text('Float every lantern to its dock before time runs out!',
              style: TextStyle(
                  color: _ink.withOpacity(.8),
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, __) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 5; i++)
                  Transform.translate(
                    offset: Offset(
                        0, sin((_pulseAnim.value + i * .22) * pi) * -7),
                    child: _LanternView(
                        color: _lanternColors[i], height: 44, front: true),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Level / progress
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.09),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _cyan.withOpacity(.4)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: _selectedLevel > 1
                      ? () => setState(() => _selectedLevel--)
                      : null,
                  icon: const Icon(Icons.remove_circle, color: _cyan),
                ),
                Column(children: [
                  Text('LEVEL $_selectedLevel',
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2)),
                  Text(
                      '${spec.lanterns} lanterns • ${spec.colors} docks • ${spec.seconds}s',
                      style: TextStyle(
                          color: _ink.withOpacity(.7), fontSize: 12.5)),
                  Text('Reached level $_bestLevel',
                      style: const TextStyle(
                          color: _amber,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700)),
                ]),
                IconButton(
                  onPressed: _selectedLevel < _bestLevel
                      ? () => setState(() => _selectedLevel++)
                      : null,
                  icon: const Icon(Icons.add_circle, color: _cyan),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, child) => Transform.scale(
                scale: 1 + _pulseAnim.value * .035, child: child),
            child: SizedBox(
              width: double.infinity,
              height: 68,
              child: ElevatedButton(
                onPressed: () {
                  _playSfx('click');
                  _startLevel(_selectedLevel);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _cyan,
                  foregroundColor: _midnight,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                  elevation: 10,
                  shadowColor: _cyan.withOpacity(.7),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.play_arrow_rounded, size: 36),
                    SizedBox(width: 8),
                    Text('PLAY',
                        style: TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 3)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    _playSfx('click');
                    setState(() => _screen = _Screen.howTo);
                  },
                  icon: const Icon(Icons.help_outline, color: _amber),
                  label: const Text('How to Play',
                      style:
                          TextStyle(color: _ink, fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(color: _amber.withOpacity(.6)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openMoreGames,
                  icon: const Icon(Icons.grid_view_rounded,
                      color: Color(0xFFFF5E8A)),
                  label: const Text('More Games',
                      style:
                          TextStyle(color: _ink, fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(
                        color: const Color(0xFFFF5E8A).withOpacity(.6)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _toggleRow('Music', Icons.music_note, _musicOn, _toggleMusic),
              const SizedBox(width: 12),
              _toggleRow('Sound', Icons.volume_up, _soundOn, _toggleSound),
            ],
          ),
          const SizedBox(height: 12),
          Text('Ads shown are Google TEST ads',
              style: TextStyle(
                  color: _ink.withOpacity(.45), fontSize: 11.5)),
        ],
      ),
    );
  }

  Widget _backBar(String title, VoidCallback back) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
      child: Row(children: [
        IconButton(
            onPressed: back,
            icon: const Icon(Icons.arrow_back_rounded, color: _ink)),
        Text(title,
            style: const TextStyle(
                color: _ink,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 1)),
      ]),
    );
  }

  Widget _howTo() {
    const rows = <(IconData, String)>[
      (
        Icons.lightbulb_circle,
        'Lanterns queue in river channels. The big NEXT banner shows which dock colour is open.'
      ),
      (
        Icons.touch_app,
        'Tap a FRONT lantern of the NEXT colour to float it to its dock. Score lands when it arrives.'
      ),
      (
        Icons.favorite,
        'Tapping a blocked lantern (behind another) or a wrong colour costs 1 heart. You have 3 hearts.'
      ),
      (
        Icons.bolt,
        'Dock lanterns quickly in a row to build your COMBO multiplier, up to x5.'
      ),
      (
        Icons.timer,
        'Dock every lantern before the timer ends. Levels never end: more lanterns, more docks, deeper queues, tighter time.'
      ),
      (
        Icons.ondemand_video,
        'Stuck? Extra Dock, Hint, Shuffle and +20s each cost one rewarded TEST ad. Lose a level and you get one second chance.'
      ),
    ];
    return Column(
      children: [
        _backBar('HOW TO PLAY', () => setState(() => _screen = _Screen.home)),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            children: [
              Center(child: _logo(110)),
              const SizedBox(height: 18),
              for (final (icon, text) in rows)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.09),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(children: [
                    CircleAvatar(
                      backgroundColor: _cyan.withOpacity(.2),
                      child: Icon(icon, color: _cyan),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                        child: Text(text,
                            style: const TextStyle(
                                color: _ink, height: 1.35, fontSize: 14.5))),
                  ]),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _moreGamesPage() {
    return Column(
      children: [
        _backBar('MORE GAMES', () => setState(() => _screen = _Screen.home)),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: .82,
            ),
            itemCount: _moreGames.length,
            itemBuilder: (_, i) {
              final game = _moreGames[i];
              return InkWell(
                onTap: () => _openStore(game),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.09),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.asset(
                            game.logoAsset,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            errorBuilder: (_, __, ___) => Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                    colors: game.colors,
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight),
                              ),
                              child: Icon(moreGameSymbol(game),
                                  color: Colors.white, size: 40),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(game.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: _ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              height: 1.1)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _playing() {
    final game = _game;
    if (game == null) return const SizedBox.shrink();
    final next = game.nextColor;
    return Stack(
      children: [
        Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 12, 2),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      _timer?.cancel();
                      _playSfx('click');
                      setState(() => _screen = _Screen.home);
                    },
                    icon: const Icon(Icons.home_rounded, color: _ink),
                  ),
                  Text('LEVEL $_level',
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1)),
                  const Spacer(),
                  _chip(Icons.star_rounded, '${game.score}', _amber),
                  const SizedBox(width: 8),
                  Row(children: [
                    for (var h = 0; h < 3; h++)
                      Icon(Icons.favorite,
                          size: 20,
                          color: h < game.hearts
                              ? const Color(0xFFFF3EA5)
                              : Colors.white24),
                  ]),
                ],
              ),
            ),
            // Timer + sorted progress
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
              child: Row(children: [
                Icon(Icons.timer,
                    size: 18,
                    color: game.secondsLeft <= 10
                        ? const Color(0xFFFF6B57)
                        : _cyan),
                const SizedBox(width: 6),
                Text('${game.secondsLeft}s',
                    style: TextStyle(
                        color: game.secondsLeft <= 10
                            ? const Color(0xFFFF6B57)
                            : _ink,
                        fontWeight: FontWeight.w900)),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: game.progress,
                      minHeight: 9,
                      color: _amber,
                      backgroundColor: Colors.white.withOpacity(.14),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text('${game.sorted}/${game.totalLanterns}',
                    style: const TextStyle(
                        color: _ink, fontWeight: FontWeight.w800)),
              ]),
            ),
            // Docks
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var g = 0; g < game.nextOrder.length; g++)
                    _dock(game, g),
                ],
              ),
            ),
            // NEXT banner
            if (next >= 0)
              AnimatedBuilder(
                animation: _pulseAnim,
                builder: (_, child) => Transform.scale(
                    scale: 1 + _pulseAnim.value * .03, child: child),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  decoration: BoxDecoration(
                    color: _lanternColors[next].withOpacity(.18),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _lanternColors[next], width: 2),
                    boxShadow: [
                      BoxShadow(
                          color: _lanternColors[next].withOpacity(.5),
                          blurRadius: 18),
                    ],
                  ),
                  child: Text(
                    'NEXT: ${kColorNames[next].toUpperCase()}  ×${game.nextRemaining}'
                    '${game.combo > 1 ? '   COMBO x${game.combo}' : ''}',
                    style: TextStyle(
                        color: _lanternColors[next],
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            // Channels
            Expanded(child: _board(game)),
            // Power-ups (rewarded TEST ads)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Row(
                children: [
                  _powerButton(Icons.add_circle, 'Extra Dock', _powerExtraDock),
                  _powerButton(Icons.lightbulb, 'Hint', _powerHint),
                  _powerButton(Icons.shuffle, 'Shuffle', _powerShuffle),
                  _powerButton(Icons.more_time, '+20s', _powerTime),
                ],
              ),
            ),
          ],
        ),
        // Floating lanterns to the dock
        for (final item in _flying) _floatingLantern(item),
        // Score popups
        for (final popup in _popups)
          Positioned(
            left: popup.at.dx - 60,
            top: popup.at.dy,
            width: 120,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(popup.id),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              onEnd: () {
                if (mounted) setState(() => _popups.remove(popup));
              },
              builder: (_, t, child) => Opacity(
                opacity: 1 - t,
                child: Transform.translate(
                    offset: Offset(0, -44 * t), child: child),
              ),
              child: Text(popup.text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: _amber,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
            ),
          ),
        if (_ended) _endOverlay(game),
        if (_won && _ended)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confettiAnim,
                builder: (_, __) =>
                    CustomPaint(painter: _ConfettiPainter(_confettiAnim.value)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _dock(LanternGame game, int g) {
    final color = _lanternColors[game.nextOrder[g]];
    final done = g < game.dockIndex;
    final active = g == game.dockIndex;
    final left = done ? 0 : game.counts[g] - (active ? game.sortedAtDock : 0);
    return AnimatedBuilder(
      animation: _pulseAnim,
      builder: (_, child) => Transform.scale(
          scale: active ? 1 + _pulseAnim.value * .07 : 1, child: child),
      child: Container(
      width: 52,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(active ? .3 : .12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: active ? color : color.withOpacity(.45),
            width: active ? 2.4 : 1.2),
        boxShadow: active
            ? [BoxShadow(color: color.withOpacity(.55), blurRadius: 14)]
            : null,
      ),
      child: Column(children: [
        Icon(done ? Icons.check_circle : Icons.anchor,
            color: done ? const Color(0xFF2DE1C2) : color, size: 24),
        Text(done ? 'DONE' : '×$left',
            style: const TextStyle(
                color: _ink, fontSize: 11, fontWeight: FontWeight.w900)),
      ]),
      ),
    );
  }

  Widget _powerButton(IconData icon, String label, VoidCallback tap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: OutlinedButton(
          onPressed: tap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 8),
            backgroundColor: Colors.white.withOpacity(.08),
            side: BorderSide(color: _cyan.withOpacity(.5)),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: _cyan, size: 22),
            const SizedBox(height: 3),
            Text(label,
                style: const TextStyle(
                    color: _ink, fontSize: 11.5, fontWeight: FontWeight.w800)),
            Text('TEST AD',
                style: TextStyle(
                    color: _amber.withOpacity(.9),
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .8)),
          ]),
        ),
      ),
    );
  }

  Widget _board(LanternGame game) {
    return LayoutBuilder(builder: (context, constraints) {
      final laneCount = game.lanes.length;
      final maxDepth = game.lanes.fold(1, (m, lane) => max(m, lane.length));
      final itemH = min(76.0, (constraints.maxHeight - 16) / maxDepth);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var l = 0; l < laneCount; l++)
              Expanded(child: _lane(game, l, itemH)),
          ],
        ),
      );
    });
  }

  Widget _lane(LanternGame game, int lane, double itemH) {
    final lanterns = game.lanes[lane];
    final isHint = _hintLane == lane;
    return AnimatedBuilder(
      animation: Listenable.merge([_boardAnim, _shakeAnim, _pulseAnim]),
      builder: (_, __) {
        final entrance =
            Curves.easeOutBack.transform(min(1.0, _boardAnim.value * 1.4));
        var dx = 0.0;
        if (_shakeLane == lane && _shakeAnim.isAnimating) {
          dx = sin(_shakeAnim.value * pi * 6) * 7 * (1 - _shakeAnim.value);
        }
        return Transform.translate(
          offset: Offset(dx, (1 - entrance) * 46),
          child: Opacity(
            opacity: entrance.clamp(0, 1),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF16265E).withOpacity(.88),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isHint
                      ? _amber
                      : _cyan.withOpacity(.28 + _pulseAnim.value * .12),
                  width: isHint ? 3 : 1.4,
                ),
                boxShadow: isHint
                    ? [
                        BoxShadow(
                            color: _amber.withOpacity(.6), blurRadius: 20)
                      ]
                    : null,
              ),
              child: CustomPaint(
                painter: const _RiverPainter(),
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    if (lanterns.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 18),
                        child: Icon(Icons.check_circle_outline,
                            color: Colors.white24, size: 26),
                      ),
                    for (var i = 0; i < lanterns.length; i++)
                      GestureDetector(
                        onTapDown: (d) => _tapLantern(lane, i, d.globalPosition),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 2.5),
                          child: Transform.translate(
                            offset: Offset(
                                0,
                                i == 0
                                    ? sin((_pulseAnim.value + lane * .18) *
                                            pi) *
                                        -3.5
                                    : 0),
                            child: _LanternView(
                              color: _lanternColors[lanterns[i]],
                              height: itemH - 5,
                              front: i == 0,
                              dimmed: i > 0,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _floatingLantern(_FloatingLantern item) {
    final size = MediaQuery.of(context).size;
    final target = Offset(size.width / 2, 185);
    return TweenAnimationBuilder<double>(
      key: ValueKey(item.id),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeInOut,
      onEnd: () => _lanternArrived(item),
      builder: (_, t, __) {
        final pos =
            Offset.lerp(item.from, target, t)! + Offset(0, -sin(t * pi) * 46);
        return Positioned(
          left: pos.dx - 34,
          top: pos.dy - 30,
          width: 68,
          child: Transform.scale(
            scale: 1 - t * .35,
            child:
                _LanternView(color: _lanternColors[item.color], height: 60, front: true),
          ),
        );
      },
    );
  }

  Widget _endOverlay(LanternGame game) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withOpacity(.62),
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: .8, end: 1),
            duration: const Duration(milliseconds: 450),
            curve: Curves.elasticOut,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 30),
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_violet, _midnight],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(28),
                border:
                    Border.all(color: _cyan.withOpacity(.55), width: 1.6),
                boxShadow: [
                  BoxShadow(color: _cyan.withOpacity(.35), blurRadius: 34)
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_won) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var s = 0; s < 3; s++)
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: Duration(milliseconds: 400 + s * 220),
                            curve: Curves.elasticOut,
                            builder: (_, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: Icon(Icons.star_rounded,
                                size: s == 1 ? 58 : 44,
                                color:
                                    s < game.stars ? _amber : Colors.white24),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text('RIVER LIT!',
                        style: TextStyle(
                            color: _ink,
                            fontSize: 27,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4)),
                  ] else ...[
                    const Icon(Icons.waves,
                        color: Color(0xFFFF6B57), size: 54),
                    const SizedBox(height: 8),
                    const Text('LANTERNS ADRIFT!',
                        style: TextStyle(
                            color: _ink,
                            fontSize: 27,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4)),
                    const SizedBox(height: 6),
                    Text(_loseReason,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _ink.withOpacity(.8))),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _chip(Icons.star_rounded, '${game.score}', _amber),
                      const SizedBox(width: 10),
                      _chip(
                          Icons.monetization_on, '+${game.coinsEarned}', _cyan),
                      const SizedBox(width: 10),
                      _chip(Icons.bolt, 'x${max(1, game.bestCombo)}',
                          const Color(0xFFFF3EA5)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (!_won && !game.secondChanceUsed) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton.icon(
                        onPressed: _secondChance,
                        icon: const Icon(Icons.ondemand_video),
                        label: const Text('SECOND CHANCE (TEST AD)',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _amber,
                          foregroundColor: _midnight,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_won)
                    SizedBox(
                      width: double.infinity,
                      height: 58,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _playSfx('click');
                          _nextLevel();
                        },
                        icon: const Icon(Icons.skip_next_rounded, size: 28),
                        label: Text('NEXT LEVEL ${_level + 1}',
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w900)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _cyan,
                          foregroundColor: _midnight,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18)),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          _playSfx('click');
                          _startLevel(_level);
                        },
                        icon: const Icon(Icons.replay, color: _amber),
                        label: const Text('Replay',
                            style: TextStyle(
                                color: _ink, fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: _amber.withOpacity(.6)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          _playSfx('click');
                          setState(() => _screen = _Screen.home);
                        },
                        icon: const Icon(Icons.home_rounded, color: _cyan),
                        label: const Text('Home',
                            style: TextStyle(
                                color: _ink, fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: _cyan.withOpacity(.6)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glowing paper lantern: ribbed oval body, warm core, top/bottom
/// caps and a tassel. Front lanterns glow bright; blocked ones dim.
class _LanternView extends StatelessWidget {
  const _LanternView({
    required this.color,
    required this.height,
    this.front = false,
    this.dimmed = false,
  });
  final Color color;
  final double height;
  final bool front;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final dark = Color.lerp(color, Colors.black, .35)!;
    final light = Color.lerp(color, Colors.white, .55)!;
    return Opacity(
      opacity: dimmed ? .6 : 1,
      child: SizedBox(
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Halo
            Container(
              width: height * 1.15,
              height: height * .98,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                      color: color.withOpacity(front ? .8 : .3),
                      blurRadius: front ? 20 : 8,
                      spreadRadius: front ? 2 : 0),
                ],
              ),
            ),
            // Body
            Container(
              width: height * .92,
              height: height * .78,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-.25, -.3),
                  radius: 1.05,
                  colors: [light, color, dark],
                ),
                borderRadius: BorderRadius.all(
                    Radius.elliptical(height * .46, height * .39)),
                border: Border.all(
                    color: front ? Colors.white : Colors.white38,
                    width: front ? 2 : 1),
              ),
              child: CustomPaint(painter: _RibPainter(dark)),
            ),
            // Warm core
            Container(
              width: height * .34,
              height: height * .34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  const Color(0xFFFFF3C4).withOpacity(front ? .95 : .55),
                  Colors.transparent,
                ]),
              ),
            ),
            // Caps + tassel
            Positioned(
              top: height * .04,
              child: Container(
                width: height * .34,
                height: max(3.0, height * .09),
                decoration: BoxDecoration(
                  color: const Color(0xFF3A2410),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            Positioned(
              bottom: height * .02,
              child: Column(children: [
                Container(
                  width: height * .3,
                  height: max(3.0, height * .08),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3A2410),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Container(
                  width: 2.5,
                  height: height * .14,
                  color: const Color(0xFFFFC93D),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vertical ribs over the lantern body.
class _RibPainter extends CustomPainter {
  const _RibPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(.45)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    for (final f in [.22, .38, .5, .62, .78]) {
      final x = size.width * f;
      final bow = (f - .5).abs() * size.width * .55;
      final path = Path()
        ..moveTo(x, 2)
        ..quadraticBezierTo(
            x + (f < .5 ? -bow : bow), size.height / 2, x, size.height - 2);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RibPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Wavy water lines down each river channel.
class _RiverPainter extends CustomPainter {
  const _RiverPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _cyan.withOpacity(.32)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var row = 0; row < 3; row++) {
      final x0 = size.width * (.22 + row * .28);
      final path = Path()..moveTo(x0, 8);
      for (var y = 8.0; y < size.height - 10; y += 22) {
        path.quadraticBezierTo(
            x0 + (row.isEven ? 7 : -7), y + 11, x0, y + 22);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Indigo night gradient, stars, moon and a dark riverbank with
/// distant glowing lanterns along the bottom.
class _NightRiver extends StatelessWidget {
  const _NightRiver();
  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2B2A72), _midnight, Color(0xFF081A33)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: CustomPaint(painter: _RiverbankPainter(), size: Size.infinite),
    );
  }
}

class _RiverbankPainter extends CustomPainter {
  const _RiverbankPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    final star = Paint()..color = Colors.white.withOpacity(.7);
    for (var i = 0; i < 70; i++) {
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width,
            rng.nextDouble() * size.height * .5),
        rng.nextDouble() * 1.5 + .5,
        star,
      );
    }
    // Moon + halo
    canvas.drawCircle(Offset(size.width * .86, size.height * .09), 52,
        Paint()..color = const Color(0xFFFFF3C4).withOpacity(.16));
    canvas.drawCircle(Offset(size.width * .86, size.height * .09), 30,
        Paint()..color = const Color(0xFFFFF3C4).withOpacity(.92));
    // Riverbank silhouette with reeds and distant lantern glows.
    final bank = Paint()..color = const Color(0xFF07122B);
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height - 54);
    final rng2 = Random(11);
    var x = 0.0;
    while (x < size.width) {
      x += 30 + rng2.nextDouble() * 40;
      path.lineTo(x, size.height - 44 - rng2.nextDouble() * 42);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, bank);
    final reed = Paint()
      ..color = const Color(0xFF0E3B3A)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 46; i++) {
      final rx = rng2.nextDouble() * size.width;
      final rh = 16 + rng2.nextDouble() * 30;
      canvas.drawLine(Offset(rx, size.height - 30),
          Offset(rx + (rng2.nextDouble() - .5) * 8, size.height - 30 - rh),
          reed);
    }
    for (var i = 0; i < 14; i++) {
      final c = _lanternColors[i % _lanternColors.length];
      final pos = Offset(rng2.nextDouble() * size.width,
          size.height - 66 - rng2.nextDouble() * 60);
      canvas.drawCircle(
          pos, 9, Paint()..color = c.withOpacity(.22));
      canvas.drawCircle(pos, 3.4, Paint()..color = c.withOpacity(.9));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Slow drifting glow motes / fireflies over the river (idle
/// premium ambience on every screen).
class _GlowDriftPainter extends CustomPainter {
  const _GlowDriftPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(41);
    for (var i = 0; i < 34; i++) {
      final baseX = rng.nextDouble();
      final baseY = rng.nextDouble();
      final speed = .5 + rng.nextDouble();
      final y = ((baseY - t * .06 * speed) % 1.0) * size.height;
      final x = baseX * size.width +
          sin((t * 2 + i * .7) * pi) * 14;
      final c = _lanternColors[i % _lanternColors.length];
      final twinkle = .35 + .65 * (0.5 + 0.5 * sin((t * 3 + i) * pi));
      canvas.drawCircle(Offset(x, y), 7,
          Paint()..color = c.withOpacity(.10 * twinkle));
      canvas.drawCircle(Offset(x, y), 2.2,
          Paint()..color = c.withOpacity(.55 * twinkle));
    }
  }

  @override
  bool shouldRepaint(covariant _GlowDriftPainter oldDelegate) =>
      oldDelegate.t != t;
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rng = Random(23);
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = .55 + rng.nextDouble() * .7;
      final y = ((rng.nextDouble() + t * speed) % 1.15) * size.height;
      final paint = Paint()
        ..color = _lanternColors[i % _lanternColors.length]
            .withOpacity((1 - t).clamp(0, 1));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 9 + i);
      canvas.drawRect(const Rect.fromLTWH(-4, -2.5, 8, 5), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.t != t;
}
