// Rose Garden Pairs UI: splash, home, how-to, level select,
// more-games, memory board, win/lose/pause popups. Premium garden
// theme: deep-green dusk, blush/cream cards, golden arch, falling
// petals. Each rose variety has its own colour AND symbol, so
// colour-blind players can match by icon.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'more_games.dart';
import 'push.dart';
import 'rose.dart';

const _ink = Color(0xFF14301F);
const _deep = Color(0xFF1E4D2E);
const _leaf = Color(0xFF3FA45B);
const _rose = Color(0xFFE5486C);
const _blush = Color(0xFFFFB3C6);
const _cream = Color(0xFFFFF6EC);
const _gold = Color(0xFFFFC94D);

const _roseColors = <Color>[
  Color(0xFFE5486C), Color(0xFFFF8FA3), Color(0xFFF6BD60),
  Color(0xFFB565D8), Color(0xFFFF6B4A), Color(0xFF4CC9F0),
  Color(0xFFFFD166), Color(0xFFEF476F), Color(0xFF8AC926),
  Color(0xFF6A4C93), Color(0xFFFF9E6D), Color(0xFF2EC4B6),
];
const _roseIcons = <IconData>[
  Icons.local_florist, Icons.spa, Icons.wb_sunny, Icons.auto_awesome,
  Icons.local_fire_department, Icons.water_drop, Icons.star,
  Icons.favorite, Icons.eco, Icons.nights_stay, Icons.music_note,
  Icons.diamond,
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
  List<int> _deck = [];
  final Set<int> _matched = {};
  final Set<int> _faceUp = {};
  int? _firstPick;
  int _movesLeft = 0;
  int _score = 0;
  int _combo = 0;
  bool _preview = false;
  bool _busy = false;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  int _earnedStars = 0;
  int _earnedCoins = 0;
  int _lastGain = 0;
  Set<int> _hintCards = {};
  Timer? _idleTimer;
  Timer? _previewTimer;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  late final AnimationController _petalAnim =
      AnimationController(vsync: this, duration: const Duration(seconds: 11))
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
    _previewTimer?.cancel();
    _petalAnim.dispose();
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
    _previewTimer?.cancel();
    setState(() {
      _level = level;
      _selectedLevel = level;
      _deck = generateDeck(_cfg.pairs, _cfg.cols, _rng);
      _matched.clear();
      _faceUp.clear();
      _firstPick = null;
      _movesLeft = _cfg.moves;
      _score = 0;
      _combo = 0;
      _preview = true;
      _busy = false;
      _ended = false;
      _won = false;
      _paused = false;
      _secondChanceUsed = false;
      _lastGain = 0;
      _hintCards = {};
      _screen = _Screen.playing;
    });
    _sfx('levelup');
    Backend.instance.log('level_start', {'level': level});
    PushService.instance
        .updateProfile({'level': level, 'best_score': _bestScore});
    _previewTimer = Timer(Duration(milliseconds: _cfg.previewMs), () {
      if (mounted && _screen == _Screen.playing) {
        setState(() => _preview = false);
        _armIdleHint();
      }
    });
  }

  void _armIdleHint() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _screen == _Screen.playing && !_ended && !_paused) {
        final pair = hintPair(_deck, _matched);
        if (pair.isNotEmpty) setState(() => _hintCards = {pair.first});
      }
    });
  }

  Future<void> _tapCard(int index) async {
    if (_busy || _ended || _paused || _adBusy || _preview) return;
    if (_matched.contains(index) || _faceUp.contains(index)) return;
    _idleTimer?.cancel();
    _sfx('select');
    setState(() {
      _faceUp.add(index);
      _hintCards = {};
    });
    if (_firstPick == null) {
      _firstPick = index;
      _armIdleHint();
      return;
    }
    final first = _firstPick!;
    _firstPick = null;
    _busy = true;
    await Future<void>.delayed(const Duration(milliseconds: 620));
    if (!mounted) return;
    if (isMatch(_deck, first, index)) {
      _combo++;
      final gain = pairScore(_combo);
      setState(() {
        _matched.addAll([first, index]);
        _faceUp.removeAll([first, index]);
        _score += gain;
        _lastGain = gain;
        _movesLeft--;
        _busy = false;
      });
      _sfx(_combo >= 3 ? 'good' : 'snap');
      if (_matched.length >= _deck.length) {
        _finish(won: true);
      } else if (_movesLeft <= 0) {
        _finish(won: false);
      } else {
        _armIdleHint();
      }
    } else {
      _combo = 0;
      setState(() {
        _faceUp.removeAll([first, index]);
        _movesLeft--;
        _busy = false;
      });
      _sfx('wrong');
      if (_movesLeft <= 0) {
        _finish(won: false);
      } else {
        _armIdleHint();
      }
    }
  }

  void _finish({required bool won}) {
    _idleTimer?.cancel();
    setState(() {
      _ended = true;
      _won = won;
      if (won) {
        _earnedStars = starsFor(_movesLeft, _cfg.moves);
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

  void _powerPeek() => _rewarded(() {
        setState(() => _preview = true);
        _sfx('hint');
        _previewTimer?.cancel();
        _previewTimer = Timer(const Duration(milliseconds: 2000), () {
          if (mounted) setState(() => _preview = false);
        });
      }, 'peek');

  void _powerHint() => _rewarded(() {
        setState(() => _hintCards = hintPair(_deck, _matched));
        _sfx('hint');
      }, 'hint');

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
          animation: _petalAnim,
          builder: (_, __) =>
              CustomPaint(painter: _GardenPainter(_petalAnim.value)),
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
            Shadow(color: _rose, blurRadius: 18),
            Shadow(color: Colors.black54, offset: Offset(0, 3), blurRadius: 6),
          ]));

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {List<Color> colors = const [_rose, Color(0xFFC21847)]}) {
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
                Icon(Icons.local_florist, size: size * 0.8, color: _rose)),
      );

  Widget _splash() => _bg(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _logo(168),
            const SizedBox(height: 22),
            _title('Rose Garden Pairs', 38),
            const SizedBox(height: 8),
            const Text('Find every rose its pair',
                style: TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 26),
            const CircularProgressIndicator(color: _blush),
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
              _statChip(Icons.emoji_events, '$_bestScore', _blush),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                const SizedBox(height: 18),
                _logo(148),
                const SizedBox(height: 14),
                _title('Rose Garden Pairs', 38),
                const SizedBox(height: 6),
                const Text('Flip the cards, match the roses!',
                    style: TextStyle(color: Colors.white70, fontSize: 16)),
                const SizedBox(height: 26),
                _bigButton('PLAY', Icons.play_arrow,
                    () => _startLevel(_selectedLevel)),
                const SizedBox(height: 14),
                Text('Level $_selectedLevel',
                    style: const TextStyle(
                        color: _blush,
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
            _howRow(Icons.visibility,
                'At the start all roses show for a moment — remember where they are!'),
            _howRow(Icons.touch_app,
                'Tap two cards. Same rose = pair found, they stay open.'),
            _howRow(Icons.local_florist,
                'Match every pair before your moves run out.'),
            _howRow(Icons.whatshot,
                'Matches in a row build a combo for bigger score!'),
            _howRow(Icons.lightbulb,
                'Stuck? Peek, Hint or +5 Moves with a rewarded ad.'),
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
                gradient: const LinearGradient(colors: [_rose, _leaf]),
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
                            : [_roseColors[level % 12], _deep]),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white24),
                    boxShadow: locked
                        ? null
                        : [
                            BoxShadow(
                                color:
                                    _roseColors[level % 12].withOpacity(0.45),
                                blurRadius: 10,
                                offset: const Offset(0, 4))
                          ],
                  ),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(locked ? Icons.lock : Icons.local_florist,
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
                        color: _blush, strokeWidth: 2)),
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
                      gradient: LinearGradient(
                          colors: game.colors.length >= 2
                              ? game.colors
                              : [_rose, _deep],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.35),
                            blurRadius: 10,
                            offset: const Offset(0, 5))
                      ],
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.asset(game.logoAsset,
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                      width: 64,
                                      height: 64,
                                      color: Colors.white24,
                                      child: const Icon(Icons.sports_esports,
                                          color: Colors.white, size: 34),
                                    )),
                          ),
                          const SizedBox(height: 8),
                          Text(game.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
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
        ]),
      );

  Widget _card(int index) {
    final id = _deck[index];
    final matched = _matched.contains(index);
    final open = _preview || matched || _faceUp.contains(index);
    final hinted = _hintCards.contains(index);
    final color = _roseColors[id % _roseColors.length];
    return GestureDetector(
      onTap: () => _tapCard(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutBack,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: open
                ? [color, Color.lerp(color, _ink, 0.35)!]
                : [_deep, _ink],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: hinted
                  ? _gold
                  : (matched ? _gold.withOpacity(0.8) : Colors.white30),
              width: hinted ? 3 : 1.5),
          boxShadow: [
            BoxShadow(
                color: (open ? color : Colors.black).withOpacity(0.45),
                blurRadius: hinted ? 16 : 8,
                offset: const Offset(0, 4))
          ],
        ),
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: open
                ? Column(
                    key: ValueKey('open$index'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(_roseIcons[id % _roseIcons.length],
                          color: Colors.white, size: 34),
                      const SizedBox(height: 2),
                      const Icon(Icons.local_florist,
                          color: Colors.white70, size: 14),
                    ],
                  )
                : Icon(Icons.local_florist,
                    key: ValueKey('closed$index'),
                    color: _blush.withOpacity(0.85),
                    size: 30),
          ),
        ),
      ),
    );
  }

  Widget _playing() {
    final pairsFound = _matched.length ~/ 2;
    return _bg(
      child: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(children: [
              _chip(Icons.pause, '', () {
                if (!_ended) {
                  _sfx('click');
                  setState(() => _paused = true);
                }
              }),
              const SizedBox(width: 8),
              _statChip(Icons.local_florist, 'Lv $_level', _blush),
              const SizedBox(width: 8),
              _statChip(Icons.favorite, '$pairsFound/${_cfg.pairs}', _rose),
              const Spacer(),
              _statChip(Icons.touch_app, '$_movesLeft', _gold),
              const SizedBox(width: 8),
              _statChip(Icons.star, '$_score', _gold),
            ]),
          ),
          if (_preview)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text('Mone rakhun...',
                  style: TextStyle(
                      color: _gold,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
            )
          else if (_combo >= 2)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Combo x$_combo  +$_lastGain',
                  style: const TextStyle(
                      color: _gold,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
            )
          else
            const SizedBox(height: 22),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: _cfg.cols,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.82),
                  itemCount: _deck.length,
                  itemBuilder: (_, i) => _card(i),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip(Icons.visibility, 'Peek', _powerPeek),
                _chip(Icons.lightbulb, 'Hint', _powerHint),
                _chip(Icons.add_circle, '+5 Moves', _powerMoves),
                _chip(Icons.refresh, 'Restart', () {
                  _sfx('click');
                  _startLevel(_level);
                }),
              ],
            ),
          ),
          const BannerAdBox(),
        ]),
        if (_paused && !_ended) _pausePopup(),
        if (_ended) _endPopup(),
        if (_won && _ended)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confettiAnim,
                builder: (_, __) => CustomPaint(
                    painter: _ConfettiPainter(_confettiAnim.value)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _popupCard(List<Widget> children) {
    return Container(
      color: Colors.black54,
      child: Center(
        child: AnimatedBuilder(
          animation: _popAnim,
          builder: (_, child) => Transform.scale(
              scale: 0.7 + 0.3 * Curves.easeOutBack.transform(_popAnim.value),
              child: child),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [_deep, _ink],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: _blush.withOpacity(0.6), width: 1.5),
              boxShadow: [
                BoxShadow(
                    color: _rose.withOpacity(0.4),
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

  Widget _pausePopup() => _popupCard([
        _title('Paused', 30),
        const SizedBox(height: 18),
        _bigButton('RESUME', Icons.play_arrow, () {
          _sfx('click');
          setState(() => _paused = false);
          _armIdleHint();
        }),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center,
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

  Widget _endPopup() => _popupCard([
        Icon(_won ? Icons.emoji_events : Icons.local_florist,
            color: _gold, size: 56),
        const SizedBox(height: 10),
        _title(_won ? 'Garden Complete!' : 'Moves Ses!', 30),
        const SizedBox(height: 8),
        if (_won) ...[
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var s = 0; s < 3; s++)
              Icon(Icons.star,
                  size: 40,
                  color: s < _earnedStars ? _gold : Colors.white24),
          ]),
          const SizedBox(height: 8),
          Text('Score $_score   +$_earnedCoins coins',
              style: const TextStyle(
                  color: _cream, fontSize: 17, fontWeight: FontWeight.w800)),
        ] else
          Text(
              'Score $_score — ${_matched.length ~/ 2}/${_cfg.pairs} pair hoyeche',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: _cream, fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 20),
        if (_won)
          _bigButton('NEXT LEVEL', Icons.arrow_forward, _nextLevel)
        else if (!_secondChanceUsed)
          _bigButton('SECOND CHANCE +5', Icons.favorite, _secondChance,
              colors: const [_leaf, Color(0xFF1E7A3C)]),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center,
            children: [
              _chip(Icons.refresh, 'Retry', () => _startLevel(_level)),
              _chip(Icons.home, 'Home', () {
                _sfx('click');
                setState(() => _screen = _Screen.home);
              }),
            ]),
      ]);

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

/// Garden dusk: green gradient, golden arch, rose bushes at the
/// bottom, drifting petals.
class _GardenPainter extends CustomPainter {
  _GardenPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF0F2A1A), Color(0xFF1E4D2E), Color(0xFF3A1F33)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(rect));

    // Golden garden arch.
    final arch = Paint()
      ..color = _gold.withOpacity(0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    final archRect = Rect.fromLTWH(
        size.width * 0.08, size.height * 0.06, size.width * 0.84,
        size.height * 0.75);
    canvas.drawArc(archRect, pi, pi, false, arch);
    canvas.drawLine(Offset(archRect.left, archRect.center.dy),
        Offset(archRect.left, size.height), arch);
    canvas.drawLine(Offset(archRect.right, archRect.center.dy),
        Offset(archRect.right, size.height), arch);

    // Roses dotted along the arch.
    final rng = Random(43);
    for (var i = 0; i < 26; i++) {
      final angle = pi + (i / 25) * pi;
      final cx = archRect.center.dx + cos(angle) * archRect.width / 2;
      final cy = archRect.center.dy + sin(angle) * archRect.height / 2;
      final r = 5.0 + rng.nextDouble() * 7;
      canvas.drawCircle(
          Offset(cx, cy),
          r,
          Paint()
            ..color = _roseColors[i % _roseColors.length].withOpacity(0.85));
      canvas.drawCircle(Offset(cx - r * 0.3, cy - r * 0.3), r * 0.35,
          Paint()..color = Colors.white.withOpacity(0.5));
    }

    // Bushes at the bottom.
    for (var i = 0; i < 14; i++) {
      final x = (i / 13) * size.width + sin(i * 2.7) * 12;
      final r = 34.0 + (i % 4) * 12;
      canvas.drawCircle(Offset(x, size.height + r * 0.35), r,
          Paint()..color = _deep.withOpacity(0.9));
      canvas.drawCircle(
          Offset(x - 10, size.height - 6),
          6,
          Paint()
            ..color = _roseColors[i % _roseColors.length].withOpacity(0.9));
    }

    // Falling petals.
    final petal = Paint()..color = _blush.withOpacity(0.75);
    for (var i = 0; i < 22; i++) {
      final seed = i * 37.7;
      final x = ((seed * 13) % size.width) +
          sin((t * 2 * pi) + seed) * 18;
      final y = ((seed + t * size.height * (0.6 + (i % 5) * 0.12)) %
          (size.height + 30));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 4 + seed);
      canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 11, height: 7), petal);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_GardenPainter old) => old.t != t;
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
      final y = -20 + t * speed * (size.height + 40);
      final color = _roseColors[i % _roseColors.length];
      canvas.save();
      canvas.translate(x + sin(t * 9 + i) * 14, y);
      canvas.rotate(t * 7 + i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: 9, height: 6),
              const Radius.circular(2)),
          Paint()..color = color.withOpacity(0.95));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
