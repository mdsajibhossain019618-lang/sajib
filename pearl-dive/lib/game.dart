// Pearl Dive — premium desert-ruins tile-pair matching.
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
import 'more_games.dart';
import 'push.dart';
import 'pearl.dart';

const _symbols = <(IconData, Color, String)>[
  (Icons.circle, Color(0xFFF8BBD0), 'Rose'),
  (Icons.circle, Color(0xFF80DEEA), 'Aqua'),
  (Icons.circle, Color(0xFFFFF59D), 'Gold'),
  (Icons.circle, Color(0xFFCE93D8), 'Lilac'),
  (Icons.circle, Color(0xFFA5D6A7), 'Mint'),
  (Icons.circle, Color(0xFFFFAB91), 'Coral'),
  (Icons.circle, Color(0xFF90CAF9), 'Sky'),
  (Icons.circle, Color(0xFFFFFFFF), 'White'),
  (Icons.circle, Color(0xFFFFCC80), 'Peach'),
  (Icons.circle, Color(0xFFB39DDB), 'Violet'),
  (Icons.circle, Color(0xFF80CBC4), 'Sea'),
  (Icons.circle, Color(0xFFF48FB1), 'Pink'),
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
  final _rng = Random();
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _level = 1;
  int _unlocked = 1;
  int _coins = 0;
  int _best = 0;
  PearlBoard? _board;
  Tile? _selected;
  final Set<int> _vanishing = {};
  final Set<int> _hinted = {};
  int? _shakeId;
  int _score = 0;
  int _combo = 0;
  int _hearts = 3;
  int _seconds = 0;
  int _totalSeconds = 1;
  Timer? _timer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  (Tile, Tile)? _lastPair;
  List<MoreGame> _moreGames = kMoreGames;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  List<Offset> _burstAt = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    MoreGamesService.instance.refresh().then((g) {
      if (mounted) setState(() => _moreGames = g);
    });
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
        _audio.startMusic();
      }
    });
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
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _audio.pauseAll();
      if (_screen == _Screen.game) _paused = true;
    } else if (state == AppLifecycleState.resumed) {
      _audio.resume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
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

  void _startLevel(int level) {
    final spec = specForLevel(level);
    setState(() {
      _level = level;
      _board = generateBoard(level, _rng);
      _selected = null;
      _vanishing.clear();
      _hinted.clear();
      _score = 0;
      _combo = 0;
      _hearts = 3;
      _seconds = spec.seconds;
      _totalSeconds = spec.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _lastPair = null;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
      setState(() => _seconds--);
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh!');
    });
    _audio.startMusic();
  }

  void _tapTile(Tile t, Offset center) {
    final board = _board!;
    if (_paused || _adBusy || _vanishing.isNotEmpty) return;
    if (!board.isFree(t) &&
        !(_selected != null &&
            _selected!.symbol == t.symbol &&
            board.remaining == 2)) {
      _audio.play('wrong');
      setState(() => _shakeId = t.id);
      _toast('Ei shell atke ache — niche-r pair age soran');
      Future.delayed(const Duration(milliseconds: 400),
          () => mounted ? setState(() => _shakeId = null) : null);
      return;
    }
    _hinted.clear();
    if (_selected == null) {
      _audio.play('click');
      setState(() => _selected = t);
      return;
    }
    if (_selected!.id == t.id) {
      setState(() => _selected = null);
      return;
    }
    final first = _selected!;
    if (first.symbol == t.symbol) {
      _match(first, t, center);
    } else {
      _audio.play('wrong');
      setState(() {
        _selected = null;
        _combo = 0;
        _hearts--;
        _shakeId = t.id;
      });
      Future.delayed(const Duration(milliseconds: 400),
          () => mounted ? setState(() => _shakeId = null) : null);
      if (_hearts <= 0) _lose('Heart sesh!');
    }
  }

  void _match(Tile a, Tile b, Offset center) {
    _audio.play('pop');
    setState(() {
      _selected = null;
      _vanishing.addAll([a.id, b.id]);
      _burstAt = [center];
    });
    _burst.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      a.removed = true;
      b.removed = true;
      _lastPair = (a, b);
      setState(() {
        _vanishing.clear();
        _combo = min(_combo + 1, 5);
        _score += 100 * _combo; // score vanish animation-er pore
      });
      if (_board!.cleared) {
        _win();
      } else if (_board!.findPair() == null) {
        _toast('Ar pair nai — Shuffle power-up use korun!');
        _audio.play('hint');
      }
    });
  }

  void _win() {
    _timer?.cancel();
    _audio.play('win');
    final reward = 50 + _hearts * 10 + (_seconds > 0 ? _seconds : 0);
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
        {'score': _best, 'level': _level, 'game': 'Pearl Dive'});
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    _audio.play('lose');
    setState(() {
      _best = max(_best, _score);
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
        {'score': _best, 'level': _level, 'game': 'Pearl Dive'});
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
            Color(0xFF062A4A),
            Color(0xFF0B6E8C),
            Color(0xFF19B3A6),
            Color(0xFF9FE8D8),
          ],
          stops: [0, 0.38, 0.72, 1],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _LagoonPainter(_pulse))),
        child,
      ]),
    );
  }

  Widget _pill(IconData icon, String text, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.32),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: color ?? const Color(0xFFFFD166)),
        const SizedBox(width: 5),
        Text(text,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, List<Color> colors,
      VoidCallback onTap,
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
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
              size: 19,
              color: on ? const Color(0xFF0B6E8C) : Colors.black54),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: on ? const Color(0xFF06324A) : Colors.black54)),
          const SizedBox(width: 6),
          Icon(on ? Icons.check_circle : Icons.cancel,
              size: 16,
              color: on ? const Color(0xFF1E9E6A) : Colors.black45),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_screen) {
      _Screen.splash => _splash(),
      _Screen.home => _home(),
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
                CircularProgressIndicator(color: Color(0xFFFFD166)),
                SizedBox(height: 14),
                Text('Test ad load hocche...',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
      bottomNavigationBar: const BannerAdBox(),
    );
  }

  Widget _splash() {
    return GestureDetector(
      onTap: () => setState(() => _screen = _Screen.home),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.04).animate(
                CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(36),
                boxShadow: [
                  BoxShadow(
                      color: const Color(0xFFFFB703).withOpacity(0.6),
                      blurRadius: 42,
                      spreadRadius: 4),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: Image.asset('assets/logo.png', width: 190, height: 190),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Text('PEARL DIVE',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  shadows: [Shadow(color: Colors.black45, blurRadius: 10)])),
          const SizedBox(height: 6),
          const Text('DIVE • MATCH • SHINE',
              style: TextStyle(
                  color: Color(0xFFFFE3A3),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3)),
        ]),
      ),
    );
  }

  Widget _home() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill(Icons.emoji_events, 'Best: $_best'),
          _pill(Icons.monetization_on, '$_coins'),
        ]),
        const SizedBox(height: 8),
        ScaleTransition(
          scale: Tween(begin: 0.97, end: 1.03).animate(
              CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                    color: const Color(0xFFFFB703).withOpacity(0.55),
                    blurRadius: 34),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Image.asset('assets/logo.png', width: 132, height: 132),
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text('PEARL DIVE',
            style: TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
                shadows: [Shadow(color: Colors.black45, blurRadius: 8)])),
        const Text('DIVE • MATCH • SHINE',
            style: TextStyle(
                color: Color(0xFFFFE3A3),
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
                    colors: [Color(0xFFFFD166), Color(0xFFF59E0B)]),
              ),
              child: const Icon(Icons.scuba_diving,
                  color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Level $_level  •  sob pearl pair miliye lagoon khali korun',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF06324A),
                      fontSize: 15)),
            ),
            GestureDetector(
              onTap: _levelSelect,
              child: const Icon(Icons.grid_view, color: Color(0xFF0B6E8C)),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        _bigButton('PLAY', Icons.play_arrow,
            const [Color(0xFFFFB703), Color(0xFFFB8500)],
            () => _startLevel(_level),
            sub: 'Level $_level theke shuru korun'),
        const SizedBox(height: 11),
        _bigButton('More Games', Icons.sports_esports,
            const [Color(0xFF2BB3A3), Color(0xFF0E7C86)], () {
          setState(() => _screen = _Screen.moreGames);
          MoreGamesService.instance.refresh().then((g) {
            if (mounted) setState(() => _moreGames = g);
          });
        }, sub: 'Amader baki game gulo dekhen'),
        const SizedBox(height: 11),
        _bigButton('How to Play', Icons.help_outline,
            const [Color(0xFF9D6BE8), Color(0xFF5B3FA8)], _howTo),
        const Spacer(),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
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
        ]),
      ]),
    );
  }

  void _howTo() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('How to Play'),
        content: const Text(
            'Niche-r free shell gulo theke same rong-er pearl pair tap korun. '
            'Pair millei shell khule pearl vanish hobe, upore-r shell unlock hobe. '
            'Dim shell atke ache. Bhul pair-e heart jabe. '
            'Time sesh howar age sob pearl milan!'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Bujhlam')),
        ],
      ),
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
                  crossAxisCount: 6,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8),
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
                              ? const [Color(0xFFFFB703), Color(0xFFFB8500)]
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

  Widget _game() {
    final board = _board!;
    final done = board.total - board.remaining;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(children: [
        Row(children: [
          IconButton(
            onPressed: () => setState(() {
              _timer?.cancel();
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
          _pill(Icons.star, '$_score'),
          const SizedBox(width: 7),
          Row(children: [
            for (var i = 0; i < 3; i++)
              Icon(Icons.favorite,
                  size: 21,
                  color: i < _hearts
                      ? const Color(0xFFFF5D8F)
                      : Colors.white.withOpacity(0.3)),
          ]),
          IconButton(
            onPressed: () => setState(() => _paused = !_paused),
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                color: Colors.white),
          ),
        ]),
        Row(children: [
          Icon(Icons.timer,
              size: 18,
              color: _seconds <= 10
                  ? const Color(0xFFFF5D5D)
                  : const Color(0xFF7DF9FF)),
          const SizedBox(width: 4),
          Text('${_seconds}s',
              style: TextStyle(
                  color: _seconds <= 10
                      ? const Color(0xFFFF8A8A)
                      : Colors.white,
                  fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (_seconds / _totalSeconds).clamp(0, 1),
                minHeight: 9,
                backgroundColor: Colors.black.withOpacity(0.35),
                valueColor: AlwaysStoppedAnimation(
                    _seconds <= 10
                        ? const Color(0xFFFF5D5D)
                        : const Color(0xFF2EE6A8)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text('$done/${board.total}',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800)),
          if (_combo > 1) ...[
            const SizedBox(width: 8),
            _pill(Icons.local_fire_department, 'x$_combo',
                color: const Color(0xFFFF9E4D)),
          ],
        ]),
        const SizedBox(height: 6),
        Expanded(child: _boardWidget(board)),
        const SizedBox(height: 8),
        Row(children: [
          _power(Icons.lightbulb, 'Hint', () {
            _rewarded(() {
              final pair = _board!.findPair();
              if (pair == null) {
                _toast('Pair nai — Shuffle korun');
              } else {
                _audio.play('hint');
                setState(() => _hinted.addAll([pair.$1.id, pair.$2.id]));
              }
            });
          }),
          _power(Icons.shuffle, 'Shuffle', () {
            _rewarded(() {
              _audio.play('golden');
              setState(() {
                _board!.shuffle(_rng, specForLevel(_level).symbols);
                _selected = null;
                _hinted.clear();
              });
            });
          }),
          _power(Icons.undo, 'Undo', () {
            if (_lastPair == null) {
              _toast('Undo korar moto pair nai');
              return;
            }
            _rewarded(() {
              _audio.play('click');
              setState(() {
                _lastPair!.$1.removed = false;
                _lastPair!.$2.removed = false;
                _lastPair = null;
                _selected = null;
              });
            });
          }),
          _power(Icons.more_time, '+30s', () {
            _rewarded(() {
              _audio.play('golden');
              setState(() {
                _seconds += 30;
                _totalSeconds += 30;
              });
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
              color: Colors.black.withOpacity(0.38),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: const Color(0xFFFFD166).withOpacity(0.7)),
            ),
            child: Column(children: [
              Icon(icon, color: const Color(0xFFFFD166), size: 22),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5)),
              const Text('TEST AD',
                  style: TextStyle(
                      color: Color(0xFFFFB703),
                      fontWeight: FontWeight.w900,
                      fontSize: 9.5)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _boardWidget(PearlBoard board) {
    return LayoutBuilder(builder: (context, box) {
      final bottomCount =
          board.tiles.where((t) => t.row == board.rows - 1).length;
      final tileW = min(box.maxWidth / bottomCount, 58.0);
      final tileH = tileW * 1.22;
      final stepY = tileH * 0.86;
      final boardH = stepY * (board.rows - 1) + tileH;
      final scale = min(1.0, box.maxHeight / boardH);
      final w = tileW * scale, h = tileH * scale, sy = stepY * scale;
      final topPad = (box.maxHeight - (sy * (board.rows - 1) + h)) / 2;
      return Stack(children: [
        for (final t in board.tiles)
          if (!t.removed) _tileWidget(board, t, box.maxWidth, w, h, sy, topPad),
        if (_burstAt.isNotEmpty)
          AnimatedBuilder(
            animation: _burst,
            builder: (_, __) {
              final v = _burst.value;
              if (v == 0 || v == 1) return const SizedBox.shrink();
              return Stack(children: [
                for (final c in _burstAt)
                  for (var i = 0; i < 10; i++)
                    Positioned(
                      left: c.dx + cos(i * 0.628) * 46 * v - 4,
                      top: c.dy + sin(i * 0.628) * 46 * v - 4,
                      child: Opacity(
                        opacity: 1 - v,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFFFD166),
                          ),
                        ),
                      ),
                    ),
              ]);
            },
          ),
        if (_paused)
          Positioned.fill(
            child: Container(
              color: Colors.black.withOpacity(0.45),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('PAUSED',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  _bigButton('Resume', Icons.play_arrow,
                      const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)],
                      () => setState(() => _paused = false)),
                ]),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _tileWidget(PearlBoard board, Tile t, double width, double w,
      double h, double sy, double topPad) {
    final rowCount = board.tiles.where((x) => x.row == t.row).length;
    final x = (width - rowCount * w) / 2 + t.col * w;
    final y = topPad + t.row * sy;
    final free = board.isFree(t);
    final selected = _selected?.id == t.id;
    final hinted = _hinted.contains(t.id);
    final vanishing = _vanishing.contains(t.id);
    final sym = _symbols[t.symbol % _symbols.length];
    return Positioned(
      left: x + 2,
      top: y,
      width: w - 4,
      height: h,
      child: GestureDetector(
        onTap: () => _tapTile(t, Offset(x + w / 2, y + h / 2)),
        child: AnimatedScale(
          scale: vanishing ? 1.25 : (selected ? 1.08 : 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: vanishing ? 0 : 1,
            duration: const Duration(milliseconds: 330),
            child: Transform.translate(
              offset: Offset(_shakeId == t.id ? 4 : 0, 0),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: free
                        ? const [Color(0xFFFFFFFF), Color(0xFFFCE4EC)]
                        : const [Color(0xFFB2DFDB), Color(0xFF80CBC4)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected
                        ? const Color(0xFF2EE6A8)
                        : hinted
                            ? const Color(0xFFFF5D8F)
                            : const Color(0xFFF48FB1),
                    width: selected || hinted ? 3 : 1.6,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (selected
                              ? const Color(0xFF2EE6A8)
                              : Colors.black)
                          .withOpacity(selected ? 0.65 : 0.35),
                      blurRadius: selected ? 16 : 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Stack(children: [
                  Positioned(
                    top: 3,
                    left: 5,
                    right: 5,
                    child: Container(
                      height: h * 0.32,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: Colors.white.withOpacity(0.5),
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: w * 0.52,
                      height: w * 0.52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: const Alignment(-0.4, -0.5),
                          colors: [
                            Colors.white,
                            free ? sym.$2 : sym.$2.withOpacity(0.45),
                            free
                                ? sym.$2.withOpacity(0.55)
                                : sym.$2.withOpacity(0.3),
                          ],
                          stops: const [0, 0.45, 1],
                        ),
                        boxShadow: [
                          BoxShadow(
                              color: sym.$2.withOpacity(free ? 0.7 : 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3)),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 2,
                    left: 0,
                    right: 0,
                    child: Text(sym.$3,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF00695C)
                                .withOpacity(free ? 0.9 : 0.5))),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _end(bool won) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(children: [
        const Spacer(),
        ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.05).animate(
              CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
          child: Icon(won ? Icons.emoji_events : Icons.heart_broken,
              size: 96,
              color: won ? const Color(0xFFFFD166) : const Color(0xFFFF8A8A)),
        ),
        const SizedBox(height: 10),
        Text(won ? 'PEARLS FOUND!' : 'LAGOON ATKE GELO',
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++)
            Icon(Icons.star,
                size: 44,
                color: won && i < _hearts
                    ? const Color(0xFFFFD166)
                    : Colors.white.withOpacity(0.3)),
        ]),
        const SizedBox(height: 14),
        _pill(Icons.star, 'Score: $_score'),
        const SizedBox(height: 8),
        _pill(Icons.monetization_on, 'Coins: $_coins'),
        const Spacer(),
        if (won)
          _bigButton('Next Level', Icons.arrow_forward,
              const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)], _nextLevel),
        if (!won && !_secondChanceUsed) ...[
          _bigButton('Second Chance', Icons.favorite,
              const [Color(0xFFFF5D8F), Color(0xFFC9184A)], () {
            _rewarded(() {
              setState(() {
                _secondChanceUsed = true;
                _hearts = 2;
                _seconds = max(_seconds, 30);
                _totalSeconds = max(_totalSeconds, _seconds);
                _screen = _Screen.game;
              });
              _timer?.cancel();
              _timer = Timer.periodic(const Duration(seconds: 1), (_) {
                if (!mounted ||
                    _screen != _Screen.game ||
                    _paused ||
                    _adBusy) {
                  return;
                }
                setState(() => _seconds--);
                if (_seconds <= 0) _lose('Time sesh!');
              });
            });
          }, sub: 'Test ad dekhe +2 heart, +30s'),
          const SizedBox(height: 11),
        ],
        const SizedBox(height: 11),
        _bigButton('Replay', Icons.replay,
            const [Color(0xFFFFB703), Color(0xFFFB8500)],
            () => _startLevel(_level)),
        const SizedBox(height: 11),
        _bigButton('Home', Icons.home,
            const [Color(0xFF9D6BE8), Color(0xFF5B3FA8)],
            () => setState(() => _screen = _Screen.home)),
      ]),
    );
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
                            color: Color(0xFF06324A))),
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

/// Lagoon: light rays, rising bubbles, coral silhouettes, sandy floor.
class _LagoonPainter extends CustomPainter {
  _LagoonPainter(this.pulse) : super(repaint: pulse);
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    // god rays
    final ray = Paint()..color = Colors.white.withOpacity(0.07);
    for (var i = 0; i < 5; i++) {
      final x = size.width * (0.08 + i * 0.22);
      final path = Path()
        ..moveTo(x, 0)
        ..lineTo(x + size.width * 0.10, 0)
        ..lineTo(x + size.width * 0.22, size.height * 0.75)
        ..lineTo(x + size.width * 0.02, size.height * 0.75)
        ..close();
      canvas.drawPath(path, ray);
    }
    // rising bubbles (animated with pulse)
    final rng = Random(11);
    for (var i = 0; i < 46; i++) {
      final bx = rng.nextDouble() * size.width;
      final speed = 0.05 + rng.nextDouble() * 0.12;
      final by = size.height *
          (1 - ((rng.nextDouble() + pulse.value * speed) % 1.0));
      final r = 2.0 + rng.nextDouble() * 7;
      canvas.drawCircle(Offset(bx, by), r,
          Paint()..color = Colors.white.withOpacity(0.20));
      canvas.drawCircle(Offset(bx - r * 0.35, by - r * 0.35), r * 0.32,
          Paint()..color = Colors.white.withOpacity(0.75));
    }
    // sandy floor
    final sand = Paint()..color = const Color(0xFFF7E3B0).withOpacity(0.85);
    final path = Path()
      ..moveTo(0, size.height * 0.93)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.885,
          size.width * 0.55, size.height * 0.935)
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.975, size.width,
          size.height * 0.92)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, sand);
    // coral + seaweed silhouettes
    void coral(double cx, Color c, double h) {
      final paint = Paint()
        ..color = c.withOpacity(0.8)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      final base = size.height * 0.965;
      canvas.drawLine(Offset(cx, base), Offset(cx, base - h), paint);
      canvas.drawLine(
          Offset(cx, base - h * 0.55), Offset(cx - 16, base - h * 0.85), paint);
      canvas.drawLine(
          Offset(cx, base - h * 0.7), Offset(cx + 16, base - h), paint);
    }

    coral(size.width * 0.07, const Color(0xFFFF8A80), size.height * 0.09);
    coral(size.width * 0.93, const Color(0xFFF48FB1), size.height * 0.11);
    coral(size.width * 0.85, const Color(0xFFFFAB91), size.height * 0.07);
    final weed = Paint()
      ..color = const Color(0xFF2E9E6B).withOpacity(0.75)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    for (final fx in [0.16, 0.22, 0.74]) {
      final x = size.width * fx;
      final sway = sin(pulse.value * 6.28 + fx * 20) * 8;
      final p = Path()
        ..moveTo(x, size.height * 0.97)
        ..quadraticBezierTo(x + sway, size.height * 0.92, x - sway,
            size.height * 0.875);
      canvas.drawPath(p, weed..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _LagoonPainter old) => false;
}
