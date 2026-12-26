// Aurora Tiles UI: splash, home, how-to, level select, more-games,
// board, win/lose/pause popups. Polar-night theme: deep teal sky,
// flowing green/violet aurora ribbons, stars, snowy mountains, and
// glossy glowing tiles (each colour also has its own symbol, so
// colour-blind players can match by icon).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'aurora.dart';
import 'backend.dart';
import 'more_games.dart';
import 'push.dart';

const _ink = Color(0xFF06182B);
const _teal = Color(0xFF0B3552);
const _mint = Color(0xFF2EE6A8);
const _violet = Color(0xFF9B5DE5);
const _pink = Color(0xFFFF6FA5);
const _cream = Color(0xFFF2FBFF);
const _gold = Color(0xFFFFC94D);

const _tileColors = <Color>[
  Color(0xFF2EE6A8),
  Color(0xFF38C8FF),
  Color(0xFF9B5DE5),
  Color(0xFFFF6FA5),
  Color(0xFFFFC94D),
  Color(0xFFFF7A59),
];
const _tileIcons = <IconData>[
  Icons.auto_awesome,
  Icons.ac_unit,
  Icons.nights_stay,
  Icons.favorite,
  Icons.star,
  Icons.local_fire_department,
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
  final Random _rng = Random();

  int _selectedLevel = 1;
  int _unlockedLevel = 1;
  int _bestScore = 0;
  int _coins = 0;
  Map<int, int> _stars = {};

  int _level = 1;
  LevelConfig _cfg = levelConfig(1);
  List<int> _board = [];
  int _movesLeft = 0;
  int _score = 0;
  Set<int> _hintGroup = {};
  Set<int> _clearing = {};
  bool _busy = false;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  int _earnedStars = 0;
  int _earnedCoins = 0;
  int _lastGain = 0;
  Timer? _idleTimer;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  late final AnimationController _auroraAnim =
      AnimationController(vsync: this, duration: const Duration(seconds: 9))
        ..repeat();
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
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
    Timer(const Duration(milliseconds: 1700), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _idleTimer?.cancel();
    _auroraAnim.dispose();
    _pulseAnim.dispose();
    _confettiAnim.dispose();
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
    _inForeground = fg;
    if (!fg) {
      _music.pause().catchError((_) {});
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
      }
    } else if (_musicOn && _musicReady) {
      _music.play().catchError((_) {});
    }
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    if (msg == null || !mounted) return;
    final text = pushToastText(
        title: msg.notification?.title,
        body: msg.notification?.body,
        data: msg.data);
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      if (!mounted) return;
      setState(() {
        _musicOn = prefs.getBool('music_on') ?? true;
        _soundOn = prefs.getBool('sound_on') ?? true;
        _unlockedLevel = prefs.getInt('unlocked_level') ?? 1;
        _selectedLevel = _unlockedLevel;
        _bestScore = prefs.getInt('best_score') ?? 0;
        _coins = prefs.getInt('coins') ?? 0;
        final raw = prefs.getString('stars');
        if (raw != null) {
          _stars = (jsonDecode(raw) as Map<String, dynamic>)
              .map((k, v) => MapEntry(int.parse(k), v as int));
        }
      });
    } catch (_) {}
    unawaited(_startMusic());
    Backend.instance.log('app_open');
  }

  Future<void> _savePrefs() async {
    try {
      final p = _prefs ??= await SharedPreferences.getInstance();
      await p.setBool('music_on', _musicOn);
      await p.setBool('sound_on', _soundOn);
      await p.setInt('unlocked_level', _unlockedLevel);
      await p.setInt('best_score', _bestScore);
      await p.setInt('coins', _coins);
      await p.setString(
          'stars', jsonEncode(_stars.map((k, v) => MapEntry('$k', v))));
    } catch (_) {}
  }

  Future<void> _startMusic() async {
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.55);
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
    _savePrefs();
    if (_musicOn && _musicReady && _inForeground) {
      _music.play().catchError((_) {});
    } else {
      _music.pause().catchError((_) {});
    }
    _sfx('click');
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    _savePrefs();
    _sfx('click');
  }

  void _startLevel(int level) {
    _cfg = levelConfig(level);
    setState(() {
      _level = level;
      _selectedLevel = level;
      _board = generateBoard(_cfg.colors, _rng);
      _movesLeft = _cfg.moves;
      _score = 0;
      _hintGroup = {};
      _clearing = {};
      _busy = false;
      _ended = false;
      _won = false;
      _paused = false;
      _secondChanceUsed = false;
      _lastGain = 0;
      _screen = _Screen.playing;
    });
    _sfx('levelup');
    Backend.instance.log('level_start', {'level': level});
    PushService.instance
        .updateProfile({'level': level, 'best_score': _bestScore});
    _armIdleHint();
  }

  void _armIdleHint() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _screen == _Screen.playing && !_ended && !_paused) {
        setState(() => _hintGroup = largestGroup(_board));
      }
    });
  }

  Future<void> _tapTile(int index) async {
    if (_busy || _ended || _paused || _adBusy) return;
    final group = groupAt(_board, index);
    if (group.length < 3) {
      _sfx('wrong');
      setState(() => _hintGroup = group);
      return;
    }
    _busy = true;
    _idleTimer?.cancel();
    final gain = groupScore(group.length);
    setState(() {
      _clearing = group;
      _hintGroup = {};
      _lastGain = gain;
    });
    _sfx(group.length >= 6 ? 'good' : 'snap');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    setState(() {
      _board = clearAndRefill(_board, group, _cfg.colors, _rng);
      _clearing = {};
      _score += gain;
      _movesLeft--;
      _busy = false;
    });
    if (_score >= _cfg.target) {
      _finish(won: true);
    } else if (_movesLeft <= 0) {
      _finish(won: false);
    } else {
      _armIdleHint();
    }
  }

  void _finish({required bool won}) {
    setState(() {
      _ended = true;
      _won = won;
      if (won) {
        _earnedStars = starsFor(_score, _cfg.target);
        _earnedCoins = 10 + _earnedStars * 10 + _movesLeft * 2;
        _coins += _earnedCoins;
        if ((_stars[_level] ?? 0) < _earnedStars) {
          _stars[_level] = _earnedStars;
        }
        if (_unlockedLevel < _level + 1) _unlockedLevel = _level + 1;
        _selectedLevel = _level + 1;
      }
      if (_score > _bestScore) _bestScore = _score;
    });
    _savePrefs();
    _sfx(won ? 'win' : 'lose');
    if (won) {
      _confettiAnim.forward(from: 0);
      _sfx('coin');
    }
    _popAnim.forward(from: 0);
    Backend.instance.log(
        won ? 'level_win' : 'level_lose', {'level': _level, 'score': _score});
    PushService.instance
        .updateProfile({'level': _level, 'best_score': _bestScore});
  }

  void _nextLevel() {
    final next = _level + 1;
    _sfx('click');
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  Future<void> _rewarded(void Function() apply, String what) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        apply();
        Backend.instance.log('powerup', {'kind': what, 'level': _level});
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Ad ekhon ready na, ektu pore abar try korun'),
            behavior: SnackBarBehavior.floating));
      },
    );
  }

  void _powerHint() => _rewarded(() {
        setState(() => _hintGroup = largestGroup(_board));
        _sfx('hint');
      }, 'hint');

  void _powerShuffle() => _rewarded(() {
        setState(() {
          _board = shuffledBoard(_board, _rng);
          _hintGroup = {};
        });
        _sfx('good');
        _armIdleHint();
      }, 'shuffle');

  void _powerMoves() => _rewarded(() {
        setState(() => _movesLeft += 5);
        _sfx('coin');
      }, 'extra_moves');

  void _secondChance() => _rewarded(() {
        setState(() {
          _ended = false;
          _secondChanceUsed = true;
          _movesLeft += 5;
        });
        _armIdleHint();
      }, 'second_chance');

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

  Widget _bg({required Widget child}) {
    return Stack(children: [
      Positioned.fill(
        child: AnimatedBuilder(
          animation: _auroraAnim,
          builder: (_, __) =>
              CustomPaint(painter: _AuroraPainter(_auroraAnim.value)),
        ),
      ),
      SafeArea(child: child),
    ]);
  }

  Widget _title(String text, double size) => Text(text,
      textAlign: TextAlign.center,
      style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: _cream,
          letterSpacing: 0.5,
          shadows: const [
            Shadow(color: _mint, blurRadius: 18),
            Shadow(color: Colors.black54, offset: Offset(0, 3), blurRadius: 6),
          ]));

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {List<Color> colors = const [_mint, Color(0xFF0E9F8A)]}) {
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
            border: Border.all(color: Colors.white38, width: 1.5),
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
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: active ? Colors.white.withOpacity(0.16) : Colors.black26,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white30),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: active ? _cream : Colors.white54, size: 20),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 7),
            Text(label,
                style: TextStyle(
                    color: active ? _cream : Colors.white54,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ],
        ]),
      ),
    );
  }

  Widget _statChip(IconData icon, String value, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.35),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withOpacity(0.6))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 6),
          Text(value,
              style: const TextStyle(
                  color: _cream, fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _logo(double size) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Image.asset('assets/logo.png',
            width: size,
            height: size,
            errorBuilder: (_, __, ___) =>
                Icon(Icons.nights_stay, size: size * 0.8, color: _mint)),
      );

  Widget _splash() => _bg(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _logo(168),
            const SizedBox(height: 22),
            _title('Aurora Tiles', 40),
            const SizedBox(height: 8),
            const Text('Northern lights tile puzzle',
                style: TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 26),
            const CircularProgressIndicator(color: _mint),
          ]),
        ),
      );

  Widget _home() => _bg(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              _statChip(Icons.monetization_on, '$_coins', _gold),
              const Spacer(),
              _statChip(Icons.emoji_events, '$_bestScore', _mint),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                const SizedBox(height: 18),
                _logo(148),
                const SizedBox(height: 14),
                _title('Aurora Tiles', 40),
                const SizedBox(height: 6),
                const Text('Tap glowing tiles, light up the sky!',
                    style: TextStyle(color: Colors.white70, fontSize: 16)),
                const SizedBox(height: 26),
                _bigButton('PLAY', Icons.play_arrow,
                    () => _startLevel(_selectedLevel)),
                const SizedBox(height: 14),
                Text('Level $_selectedLevel',
                    style: const TextStyle(
                        color: _mint,
                        fontSize: 18,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _chip(Icons.grid_view, 'Levels', () {
                      _sfx('click');
                      setState(() => _screen = _Screen.levels);
                    }),
                    _chip(Icons.help_outline, 'How to Play', () {
                      _sfx('click');
                      setState(() => _screen = _Screen.howTo);
                    }),
                    _chip(Icons.sports_esports, 'More Games', _openMoreGames),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _chip(_musicOn ? Icons.music_note : Icons.music_off,
                        'Music', _toggleMusic,
                        active: _musicOn),
                    _chip(_soundOn ? Icons.volume_up : Icons.volume_off,
                        'Sound', _toggleSound,
                        active: _soundOn),
                  ],
                ),
                const SizedBox(height: 20),
              ]),
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _howTo() => _bg(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            Row(children: [
              _chip(Icons.arrow_back, 'Back', () {
                _sfx('click');
                setState(() => _screen = _Screen.home);
              }),
              const Spacer(),
            ]),
            const SizedBox(height: 16),
            _title('How to Play', 32),
            const SizedBox(height: 20),
            _howRow(Icons.touch_app,
                'Tap a group of 3 or more same-colour tiles to clear them. Bigger group = much bigger score!'),
            _howRow(Icons.arrow_downward,
                'Tiles fall down and new glowing tiles rain in.'),
            _howRow(Icons.flag,
                'Reach the target score before your moves run out.'),
            _howRow(Icons.lightbulb,
                'Stuck? Use Hint, Shuffle or +5 Moves with a rewarded ad.'),
            _howRow(Icons.star,
                'Finish with moves to spare for coins and 3 stars!'),
            const Spacer(),
            _bigButton(
                'PLAY', Icons.play_arrow, () => _startLevel(_selectedLevel)),
            const SizedBox(height: 12),
          ]),
        ),
      );

  Widget _howRow(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_mint, _violet]),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
              child: Text(text,
                  style: const TextStyle(
                      color: _cream, fontSize: 17, height: 1.35))),
        ]),
      );

  Widget _levels() {
    final count = max(90, _unlockedLevel + 12);
    return _bg(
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
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5, mainAxisSpacing: 12, crossAxisSpacing: 12),
            itemCount: count,
            itemBuilder: (_, i) {
              final level = i + 1;
              final locked = level > _unlockedLevel;
              final stars = _stars[level] ?? 0;
              return GestureDetector(
                onTap: locked ? () => _sfx('wrong') : () => _startLevel(level),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: locked
                            ? [Colors.white10, Colors.white10]
                            : [_tileColors[level % 6], _violet]),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white24),
                    boxShadow: locked
                        ? null
                        : [
                            BoxShadow(
                                color: _tileColors[level % 6].withOpacity(0.45),
                                blurRadius: 10,
                                offset: const Offset(0, 4))
                          ],
                  ),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(locked ? Icons.lock : Icons.star,
                            color: locked ? Colors.white38 : _gold, size: 18),
                        Text('$level',
                            style: TextStyle(
                                color: locked ? Colors.white38 : Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w900)),
                        if (stars > 0)
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var s = 0; s < 3; s++)
                                  Icon(Icons.star,
                                      size: 11,
                                      color:
                                          s < stars ? _gold : Colors.white30),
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
  }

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
                        color: _mint, strokeWidth: 2)),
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
                      color: Colors.white.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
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
                              color: _cream,
                              fontSize: 14,
                              fontWeight: FontWeight.w700)),
                    ]),
                  ),
                );
              },
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _playing() {
    final progress = (_score / _cfg.target).clamp(0.0, 1.0);
    return _bg(
      child: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
            child: Row(children: [
              _chip(Icons.pause, '', () {
                _sfx('click');
                setState(() => _paused = true);
                _popAnim.forward(from: 0);
              }),
              const SizedBox(width: 10),
              _statChip(Icons.flag, 'Level $_level', _mint),
              const Spacer(),
              _statChip(Icons.touch_app, '$_movesLeft', _pink),
              const SizedBox(width: 8),
              _statChip(Icons.monetization_on, '$_coins', _gold),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Column(children: [
              Row(children: [
                Text('Score $_score',
                    style: const TextStyle(
                        color: _cream,
                        fontSize: 18,
                        fontWeight: FontWeight.w900)),
                const Spacer(),
                if (_lastGain > 0)
                  Text('+$_lastGain',
                      style: const TextStyle(
                          color: _mint,
                          fontSize: 18,
                          fontWeight: FontWeight.w900)),
                const SizedBox(width: 10),
                Text('Target ${_cfg.target}',
                    style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 14,
                  backgroundColor: Colors.white12,
                  valueColor: const AlwaysStoppedAnimation(_mint),
                ),
              ),
            ]),
          ),
          Expanded(child: Center(child: _boardWidget())),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                _chip(Icons.lightbulb, 'Hint', _powerHint),
                _chip(Icons.shuffle, 'Shuffle', _powerShuffle),
                _chip(Icons.add_circle, '+5 Moves', _powerMoves),
                _chip(Icons.refresh, 'Restart', () => _startLevel(_level)),
              ],
            ),
          ),
          const BannerAdBox(),
        ]),
        if (_paused) _pausePopup(),
        if (_ended) _endPopup(),
        if (_adBusy)
          Container(
            color: Colors.black54,
            child: const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: _mint),
                SizedBox(height: 14),
                Text('Ad loading...',
                    style: TextStyle(color: _cream, fontSize: 17)),
              ]),
            ),
          ),
        if (_won && _ended)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _confettiAnim,
              builder: (_, __) => CustomPaint(
                  painter: _ConfettiPainter(_confettiAnim.value),
                  size: Size.infinite),
            ),
          ),
      ]),
    );
  }

  Widget _boardWidget() {
    return LayoutBuilder(builder: (context, constraints) {
      final width = min(constraints.maxWidth - 24, 420.0);
      final tile = width / kCols;
      final height = tile * kRows;
      return Container(
        width: width + 16,
        height: height + 16,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.38),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _mint.withOpacity(0.45), width: 1.5),
          boxShadow: [
            BoxShadow(
                color: _violet.withOpacity(0.35),
                blurRadius: 28,
                offset: const Offset(0, 8))
          ],
        ),
        child: GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: kCols, mainAxisSpacing: 5, crossAxisSpacing: 5),
          itemCount: _board.length,
          itemBuilder: (_, i) => _tile(i),
        ),
      );
    });
  }

  Widget _tile(int i) {
    final colorIndex = _board[i] % _tileColors.length;
    final color = _tileColors[colorIndex];
    final clearing = _clearing.contains(i);
    final hinted = _hintGroup.contains(i);
    return GestureDetector(
      onTap: () => _tapTile(i),
      child: AnimatedScale(
        scale: clearing ? 0.1 : (hinted ? 1.08 : 1.0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: clearing ? 0 : 1,
          duration: const Duration(milliseconds: 260),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(color, Colors.white, 0.45)!,
                  color,
                  Color.lerp(color, Colors.black, 0.28)!,
                ],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                  color: hinted ? Colors.white : Colors.white38,
                  width: hinted ? 2.6 : 1),
              boxShadow: [
                BoxShadow(
                    color: color.withOpacity(hinted ? 0.9 : 0.5),
                    blurRadius: hinted ? 16 : 8,
                    offset: const Offset(0, 3))
              ],
            ),
            child: Stack(children: [
              Positioned(
                left: 5,
                top: 4,
                child: Container(
                  width: 16,
                  height: 8,
                  decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.55),
                      borderRadius: BorderRadius.circular(6)),
                ),
              ),
              Center(
                  child: Icon(_tileIcons[colorIndex],
                      color: Colors.white.withOpacity(0.92), size: 24)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _popupShell(List<Widget> children) {
    return Container(
      color: Colors.black.withOpacity(0.62),
      child: Center(
        child: ScaleTransition(
          scale: CurvedAnimation(parent: _popAnim, curve: Curves.easeOutBack),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 28),
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_teal, _ink]),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: _mint.withOpacity(0.6), width: 1.5),
              boxShadow: [
                BoxShadow(
                    color: _mint.withOpacity(0.35),
                    blurRadius: 30,
                    offset: const Offset(0, 10))
              ],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }

  Widget _pausePopup() => _popupShell([
        _title('Paused', 30),
        const SizedBox(height: 18),
        _bigButton('RESUME', Icons.play_arrow, () {
          _sfx('click');
          setState(() => _paused = false);
          _armIdleHint();
        }),
        const SizedBox(height: 12),
        Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              _chip(_musicOn ? Icons.music_note : Icons.music_off, 'Music',
                  _toggleMusic,
                  active: _musicOn),
              _chip(_soundOn ? Icons.volume_up : Icons.volume_off, 'Sound',
                  _toggleSound,
                  active: _soundOn),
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
    if (_won) {
      return _popupShell([
        _title('Level Complete!', 30),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var s = 0; s < 3; s++)
            Icon(Icons.star,
                size: s == 1 ? 54 : 42,
                color: s < _earnedStars ? _gold : Colors.white24),
        ]),
        const SizedBox(height: 12),
        Text('Score $_score   •   +$_earnedCoins coins',
            style: const TextStyle(
                color: _cream, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 20),
        _bigButton('NEXT LEVEL', Icons.arrow_forward, _nextLevel),
        const SizedBox(height: 12),
        Wrap(spacing: 10, alignment: WrapAlignment.center, children: [
          _chip(Icons.refresh, 'Replay', () => _startLevel(_level)),
          _chip(Icons.home, 'Home', () {
            _sfx('click');
            setState(() => _screen = _Screen.home);
          }),
        ]),
      ]);
    }
    return _popupShell([
      _title('Out of Moves', 30),
      const SizedBox(height: 12),
      Text('Score $_score / Target ${_cfg.target}',
          style: const TextStyle(
              color: _cream, fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 20),
      if (!_secondChanceUsed) ...[
        _bigButton('+5 MOVES', Icons.play_circle, _secondChance,
            colors: const [_pink, _violet]),
        const SizedBox(height: 6),
        const Text('Watch a rewarded ad for a second chance',
            style: TextStyle(color: Colors.white60, fontSize: 14)),
        const SizedBox(height: 14),
      ],
      Wrap(spacing: 10, alignment: WrapAlignment.center, children: [
        _chip(Icons.refresh, 'Retry', () => _startLevel(_level)),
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
      canPop: _screen == _Screen.home || _screen == _Screen.splash,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_paused) {
          setState(() => _paused = false);
        } else if (_screen == _Screen.playing && !_ended) {
          setState(() => _paused = true);
          _popAnim.forward(from: 0);
        } else {
          setState(() => _screen = _Screen.home);
        }
      },
      child: Scaffold(
        backgroundColor: _ink,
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

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF04101F), _teal, Color(0xFF0A2A44)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    final starPaint = Paint()..color = Colors.white;
    final rng = Random(41);
    for (var i = 0; i < 110; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.62;
      final r = 0.7 + rng.nextDouble() * 1.6;
      starPaint.color = Colors.white.withOpacity(0.35 + 0.6 * rng.nextDouble());
      canvas.drawCircle(Offset(x, y), r, starPaint);
    }

    final moon = Offset(size.width * 0.84, size.height * 0.10);
    canvas.drawCircle(moon, 34, Paint()..color = _cream.withOpacity(0.18));
    canvas.drawCircle(moon, 24, Paint()..color = _cream);
    canvas.drawCircle(moon + const Offset(-9, -5), 5,
        Paint()..color = Colors.black.withOpacity(0.08));
    canvas.drawCircle(moon + const Offset(7, 8), 4,
        Paint()..color = Colors.black.withOpacity(0.08));

    _ribbon(canvas, size, 0.10, 90, _mint, 0.34, 0);
    _ribbon(canvas, size, 0.20, 70, const Color(0xFF38C8FF), 0.26, 2.1);
    _ribbon(canvas, size, 0.30, 56, _violet, 0.24, 4.2);
    _ribbon(canvas, size, 0.16, 40, _pink, 0.16, 1.2);

    final mountain = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.82)
      ..lineTo(size.width * 0.22, size.height * 0.68)
      ..lineTo(size.width * 0.42, size.height * 0.84)
      ..lineTo(size.width * 0.62, size.height * 0.70)
      ..lineTo(size.width * 0.82, size.height * 0.86)
      ..lineTo(size.width, size.height * 0.76)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(mountain, Paint()..color = const Color(0xFF0D2C47));
    final snow = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.93)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.885,
          size.width * 0.55, size.height * 0.93)
      ..quadraticBezierTo(
          size.width * 0.8, size.height * 0.97, size.width, size.height * 0.925)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(snow, Paint()..color = const Color(0xFFDFF4FF));
  }

  void _ribbon(Canvas canvas, Size size, double baseY, double height,
      Color color, double opacity, double phase) {
    final path = Path();
    const steps = 40;
    double waveAt(int i) =>
        sin(i / steps * pi * 2.2 + t * pi * 2 + phase) * 26 +
        sin(i / steps * pi * 5 + t * pi * 3 + phase) * 9;
    for (var i = 0; i <= steps; i++) {
      final x = size.width * i / steps;
      final y = size.height * baseY + waveAt(i);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    for (var i = steps; i >= 0; i--) {
      path.lineTo(
          size.width * i / steps, size.height * baseY + waveAt(i) + height);
    }
    path.close();
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withOpacity(opacity), color.withOpacity(0)],
      ).createShader(
          Rect.fromLTWH(0, size.height * baseY - 40, size.width, height + 80))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => old.t != t;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rng = Random(7);
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final y = (t * speed * 1.25 - rng.nextDouble() * 0.25) * size.height;
      if (y < 0 || y > size.height) continue;
      final paint = Paint()
        ..color = _tileColors[i % _tileColors.length].withOpacity(1 - t * 0.7);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 9 + i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTWH(-4, -3, 8, 6), const Radius.circular(2)),
          paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
