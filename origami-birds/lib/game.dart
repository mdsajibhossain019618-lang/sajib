// Origami Birds — premium dawn-sky paper-crane branch sort puzzle.
// Splash -> Home -> How to Play -> Game -> Win/Lose, level select,
// More Games (50 logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Hint / Undo / Extra Branch /
// +30s), fixed banner, interstitial every 10 levels, separate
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
import 'more_games.dart';
import 'origami.dart';
import 'push.dart';

/// Paper bird colours: name + light/base/dark paper shades.
const _birds = <(String, Color, Color, Color)>[
  ('Coral', Color(0xFFFFD9CF), Color(0xFFFF7A59), Color(0xFFC93B1E)),
  ('Sky', Color(0xFFD6F2FF), Color(0xFF4FC3F7), Color(0xFF0277BD)),
  ('Sun', Color(0xFFFFF3B0), Color(0xFFFFC93C), Color(0xFFC47F02)),
  ('Mint', Color(0xFFD2F7E8), Color(0xFF2EE6A8), Color(0xFF0E9E6A)),
  ('Violet', Color(0xFFE4D7FF), Color(0xFF9B6FE8), Color(0xFF5B2E9B)),
  ('Rose', Color(0xFFFFD3E8), Color(0xFFFF5D8F), Color(0xFFB81F5A)),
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

  Board _board = [];
  LevelSpec _spec = specForLevel(1);
  int _moves = 0;
  int _score = 0;
  int _combo = 0;
  int _seconds = 0;
  int _totalSeconds = 1;
  int? _selected;
  final Set<int> _hinted = {};
  int? _shakeBranch;
  bool _busy = false;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  bool _extraBranchUsed = false;
  String _loseReason = '';
  String _floatText = '';
  int _floatSeq = 0;
  final List<(Board, int, int)> _history = [];
  Timer? _timer;
  Timer? _idleTimer;
  List<MoreGame> _moreGames = kMoreGames;

  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);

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
      _audio.pauseAll();
      if (_screen == _Screen.game && !_adBusy) {
        setState(() => _paused = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      _audio.resume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _idleTimer?.cancel();
    _pulse.dispose();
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
    _spec = specForLevel(level);
    setState(() {
      _level = level;
      _board = generateBoard(_spec.colors, _rng);
      _moves = _spec.moves;
      _seconds = _spec.seconds;
      _totalSeconds = _spec.seconds;
      _score = 0;
      _combo = 0;
      _selected = null;
      _hinted.clear();
      _history.clear();
      _busy = false;
      _paused = false;
      _secondChanceUsed = false;
      _extraBranchUsed = false;
      _floatText = '';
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
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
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
      final hint = findHint(_board);
      if (hint != null) setState(() => _hinted.addAll([hint.$1, hint.$2]));
    });
  }

  bool get _inputLocked => _busy || _paused || _adBusy || _board.isEmpty;
  int get _doneBranches => _board.where(isCompleteBranch).length;

  Future<void> _tapBranch(int index) async {
    if (_inputLocked) return;
    _resetIdleHint();
    final sel = _selected;
    if (sel == null) {
      if (_board[index].isEmpty || isCompleteBranch(_board[index])) {
        _audio.play('wrong');
        setState(() => _shakeBranch = index);
        await Future.delayed(const Duration(milliseconds: 260));
        if (mounted) setState(() => _shakeBranch = null);
        return;
      }
      _audio.play('flutter');
      setState(() => _selected = index);
      return;
    }
    if (sel == index) {
      setState(() => _selected = null);
      return;
    }
    if (!canMove(_board, sel, index)) {
      _audio.play('wrong');
      setState(() => _shakeBranch = index);
      await Future.delayed(const Duration(milliseconds: 260));
      if (!mounted) return;
      setState(() {
        _shakeBranch = null;
        if (_board[index].isNotEmpty && !isCompleteBranch(_board[index])) {
          _selected = index;
        }
      });
      return;
    }
    _history.add((cloneBoard(_board), _moves, _score));
    if (_history.length > 60) _history.removeAt(0);
    final before = _doneBranches;
    setState(() {
      _busy = true;
      _selected = null;
      _hinted.clear();
    });
    _audio.play('flutter');
    await Future.delayed(const Duration(milliseconds: 240));
    if (!mounted) return;
    final moved = applyMove(_board, sel, index);
    final completed = _doneBranches > before;
    _combo = completed ? _combo + 1 : 0;
    final gained = moveScore(moved, completed, _combo);
    setState(() {
      _moves--;
      _score += gained;
      _floatText = completed
          ? '+$gained  FLOCK COMPLETE${_combo > 1 ? ' x$_combo' : ''}!'
          : '+$gained';
      _floatSeq++;
      _busy = false;
    });
    _audio.play(completed ? 'complete' : 'land');
    if (isSolved(_board)) {
      await Future.delayed(const Duration(milliseconds: 450));
      if (mounted) _win();
      return;
    }
    if (_moves <= 0) {
      _lose('Move sesh!');
      return;
    }
    if (!hasAnyMove(_board)) {
      _toast('Ar move nai — Undo ba Extra Branch nin!');
      _audio.play('wrong');
    }
    _resetIdleHint();
  }

  void _win() {
    _timer?.cancel();
    _idleTimer?.cancel();
    _audio.play('win');
    final reward = 50 + _moves * 3 + _seconds ~/ 2;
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
        {'score': _best, 'level': _level, 'game': 'Origami Birds'});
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
        {'score': _best, 'level': _level, 'game': 'Origami Birds'});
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

  Widget _bg(Widget child) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF1B2A6B),
            Color(0xFF7B4B94),
            Color(0xFFE88CA0),
            Color(0xFFFFC98B),
          ],
          stops: [0, 0.42, 0.75, 1],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _SkyPainter(_pulse))),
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
              size: 19, color: on ? const Color(0xFF7B2D8E) : Colors.black54),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: on ? const Color(0xFF2A1A5E) : Colors.black54)),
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
                CircularProgressIndicator(color: Color(0xFFFFC98B)),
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

  Widget _logo(double size, double radius) {
    return ScaleTransition(
      scale: Tween(begin: 0.96, end: 1.04)
          .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFFFF9E7A).withOpacity(0.65),
                blurRadius: 38,
                spreadRadius: 3),
            BoxShadow(
                color: const Color(0xFF7B4B94).withOpacity(0.45),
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
          const Text('ORIGAMI',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  shadows: [Shadow(color: Colors.black45, blurRadius: 10)])),
          const Text('BIRDS',
              style: TextStyle(
                  color: Color(0xFFFFC98B),
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 14,
                  shadows: [Shadow(color: Colors.black45, blurRadius: 10)])),
          const SizedBox(height: 8),
          const Text('SORT • FLY • SHINE',
              style: TextStyle(
                  color: Color(0xFFFFD166),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3)),
        ]),
      ),
    );
  }

  Widget _home() {
    final spec = specForLevel(_level);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill(Icons.emoji_events, 'Best: $_best'),
          _pill(Icons.monetization_on, '$_coins'),
        ]),
        const SizedBox(height: 10),
        _logo(132, 30),
        const SizedBox(height: 10),
        const Text('ORIGAMI BIRDS',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white,
                fontSize: 29,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                shadows: [Shadow(color: Colors.black45, blurRadius: 8)])),
        const Text('SORT • FLY • SHINE',
            style: TextStyle(
                color: Color(0xFFFFD166),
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
                    colors: [Color(0xFFFF9E7A), Color(0xFF7B2D8E)]),
              ),
              child: const Icon(Icons.flight, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  'Level $_level  •  ${spec.colors} rong-er pakhi, '
                  '${spec.moves} move',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2A1A5E),
                      fontSize: 15)),
            ),
            GestureDetector(
              onTap: _levelSelect,
              child: const Icon(Icons.grid_view, color: Color(0xFF7B2D8E)),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        _bigButton('PLAY', Icons.play_arrow,
            const [Color(0xFFFF9E7A), Color(0xFFC93B1E)],
            () => _startLevel(_level),
            sub: 'Level $_level theke shuru korun'),
        const SizedBox(height: 11),
        _bigButton('More Games', Icons.sports_esports,
            const [Color(0xFFB388FF), Color(0xFF5B2E9B)], () {
          setState(() => _screen = _Screen.moreGames);
          MoreGamesService.instance.refresh().then((g) {
            if (mounted) setState(() => _moreGames = g);
          });
        }, sub: 'Amader baki game gulo dekhen'),
        const SizedBox(height: 11),
        _bigButton('How to Play', Icons.help_outline,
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
              gradient:
                  LinearGradient(colors: [Color(0xFFFF9E7A), Color(0xFF7B2D8E)]),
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
                      color: Color(0xFF2A1A5E))),
              const SizedBox(height: 3),
              Text(body,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: Color(0xFF2A1A5E))),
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
              for (var i = 0; i < _birds.length; i++)
                Column(children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: CustomPaint(painter: _BirdPainter(i)),
                  ),
                  const SizedBox(height: 3),
                  Text(_birds[i].$1,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800)),
                ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        rule(Icons.touch_app, 'Branch tap korun',
            'Ekta branch tap korle uporer same-rong pakhi gulo ekshathe '
            'ure uthbe. Abar onno branch tap korle sekhane bosbe.'),
        rule(Icons.flight, 'Same rong-e bosan',
            'Pakhi shudhu khali branch-e ba same rong-er pakhir upore '
            'boste pare. Bhul jaygay tap korle move nosto hoy na.'),
        rule(Icons.celebration, '4 ta same = Flock Complete',
            'Ek branch-e 4 ta same rong-er pakhi hole flock complete — '
            'boro bonus score! Sob rong alada branch-e sajalei win.'),
        rule(Icons.local_fire_department, 'Combo Bonus',
            'Porpor flock complete korle combo bare — bonus x2, x3 '
            'kore gun hoy. Move ar time sesh howar age sajan.'),
        rule(Icons.card_giftcard, 'Power-up (Test Ad)',
            'Hint, Undo, Extra Branch ar +30s — test ad dekhe power-up '
            'nin. Atke gele Extra Branch sobcheye kajer.'),
        const SizedBox(height: 4),
        _bigButton('PLAY', Icons.play_arrow,
            const [Color(0xFFFF9E7A), Color(0xFFC93B1E)],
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
                              ? const [Color(0xFFFF9E7A), Color(0xFFC93B1E)]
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
    final progress =
        (_doneBranches / _spec.colors).clamp(0.0, 1.0);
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
              color: _moves <= 8
                  ? const Color(0xFFFF8A8A)
                  : const Color(0xFFFFD166)),
          const SizedBox(width: 7),
          _pill(Icons.timer, '${_seconds}s',
              color: _seconds <= 10
                  ? const Color(0xFFFF8A8A)
                  : const Color(0xFFFFD166)),
          IconButton(
            onPressed: () => setState(() => _paused = !_paused),
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                color: Colors.white),
          ),
        ]),
        Row(children: [
          const Icon(Icons.star, size: 19, color: Color(0xFFFFD166)),
          const SizedBox(width: 5),
          Text('$_score  •  Flock $_doneBranches/${_spec.colors}',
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
                : const Color(0xFFFFC98B)),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _boardWidget()),
        const SizedBox(height: 10),
        Row(children: [
          _power(Icons.lightbulb, 'Hint', () {
            if (_inputLocked) return;
            _rewarded(() {
              _audio.play('hint');
              Backend.instance
                  .log('powerup', {'kind': 'hint', 'level': _level});
              final hint = findHint(_board);
              if (hint != null) {
                setState(() => _hinted.addAll([hint.$1, hint.$2]));
              } else {
                _toast('Hint nai — Undo ba Extra Branch nin');
              }
            });
          }),
          _power(Icons.undo, 'Undo', () {
            if (_inputLocked || _history.isEmpty) {
              if (_history.isEmpty) _toast('Undo korar move nai');
              return;
            }
            _rewarded(() {
              _audio.play('undo');
              Backend.instance
                  .log('powerup', {'kind': 'undo', 'level': _level});
              final last = _history.removeLast();
              setState(() {
                _board = last.$1;
                _moves = last.$2;
                _score = last.$3;
                _selected = null;
                _combo = 0;
              });
            });
          }),
          _power(Icons.add_circle, 'Branch', () {
            if (_inputLocked || _extraBranchUsed) {
              if (_extraBranchUsed) _toast('Extra branch ekbar-i neya jay');
              return;
            }
            _rewarded(() {
              _audio.play('golden');
              Backend.instance
                  .log('powerup', {'kind': 'branch', 'level': _level});
              setState(() {
                _board.add(<int>[]);
                _extraBranchUsed = true;
              });
              _toast('Notun khali branch elo!');
            });
          }),
          _power(Icons.more_time, '+30s', () {
            if (_inputLocked) return;
            _rewarded(() {
              _audio.play('golden');
              Backend.instance
                  .log('powerup', {'kind': 'time', 'level': _level});
              setState(() {
                _seconds += 30;
                _totalSeconds = max(_totalSeconds, _seconds);
              });
              _toast('+30 second jog holo!');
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
                  Border.all(color: const Color(0xFFFFC98B).withOpacity(0.8)),
            ),
            child: Column(children: [
              Icon(icon, color: const Color(0xFFFFC98B), size: 22),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5)),
              const Text('TEST AD',
                  style: TextStyle(
                      color: Color(0xFFFFD166),
                      fontWeight: FontWeight.w900,
                      fontSize: 9.5)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _boardWidget() {
    return LayoutBuilder(builder: (context, box) {
      final perRow = _board.length <= 6 ? 3 : 4;
      final rows = (_board.length / perRow).ceil();
      final cellW = box.maxWidth / perRow;
      final cellH = box.maxHeight / rows;
      final bird = min(cellW * 0.82, cellH / (kCapacity + 0.9));
      return Stack(children: [
        Column(children: [
          for (var r = 0; r < rows; r++)
            Expanded(
              child: Row(children: [
                for (var c = 0; c < perRow; c++)
                  if (r * perRow + c < _board.length)
                    Expanded(child: _branchWidget(r * perRow + c, bird))
                  else
                    const Expanded(child: SizedBox()),
              ]),
            ),
        ]),
        if (_floatText.isNotEmpty)
          Positioned(
            top: box.maxHeight * 0.4,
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
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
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
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('PAUSED',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 3)),
                    const SizedBox(height: 16),
                    _bigButton('Resume', Icons.play_arrow,
                        const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)],
                        () => setState(() => _paused = false)),
                    const SizedBox(height: 14),
                    _togglesRow(),
                  ]),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _branchWidget(int index, double bird) {
    final branch = _board[index];
    final selected = _selected == index;
    final hinted = _hinted.contains(index);
    final complete = isCompleteBranch(branch);
    final runCount = selected ? (topRun(branch)?.$2 ?? 0) : 0;
    return GestureDetector(
      onTap: () => _tapBranch(index),
      child: Transform.translate(
        offset: Offset(_shakeBranch == index ? 4 : 0, 0),
        child: Container(
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.28),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? const Color(0xFF2EE6A8)
                  : hinted
                      ? const Color(0xFFFFD166)
                      : complete
                          ? const Color(0xFFFFD166).withOpacity(0.9)
                          : Colors.white.withOpacity(0.35),
              width: selected || hinted || complete ? 2.6 : 1.4,
            ),
            boxShadow: selected || hinted
                ? [
                    BoxShadow(
                        color: (selected
                                ? const Color(0xFF2EE6A8)
                                : const Color(0xFFFFD166))
                            .withOpacity(0.6),
                        blurRadius: 16)
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (complete)
                const Icon(Icons.celebration,
                    color: Color(0xFFFFD166), size: 18),
              for (var i = branch.length; i < kCapacity; i++)
                SizedBox(
                  height: bird,
                  child: Center(
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.28),
                      ),
                    ),
                  ),
                ),
              for (var i = branch.length - 1; i >= 0; i--)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutBack,
                  transform: Matrix4.translationValues(
                      0, selected && i >= branch.length - runCount ? -10 : 0, 0),
                  height: bird,
                  child: CustomPaint(
                    size: Size(bird, bird),
                    painter: _BirdPainter(branch[i]),
                  ),
                ),
              Container(
                height: 9,
                margin: const EdgeInsets.fromLTRB(6, 2, 6, 7),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [
                    Color(0xFFA9713F),
                    Color(0xFF6E421F),
                    Color(0xFFA9713F),
                  ]),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.4),
                        blurRadius: 5,
                        offset: const Offset(0, 3)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _end(bool won) {
    final stars = !won
        ? 0
        : _moves >= 20
            ? 3
            : _moves >= 8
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
          Text(won ? 'FLOCKS FLY FREE!' : _loseReason.toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900)),
          if (!won)
            Text('Flock $_doneBranches/${_spec.colors}  •  Score $_score',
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
          _pill(Icons.star, 'Score: $_score'),
          const SizedBox(height: 8),
          _pill(Icons.monetization_on, 'Coins: $_coins'),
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
                  _moves += 10;
                  _seconds = max(_seconds, 60);
                  _totalSeconds = max(_totalSeconds, _seconds);
                  _paused = false;
                  _screen = _Screen.game;
                });
                _startTimer();
                _resetIdleHint();
              });
            }, sub: 'Test ad dekhe +10 move, +60s (ekbar-i)'),
            const SizedBox(height: 11),
          ],
          const SizedBox(height: 11),
          _bigButton('Replay', Icons.replay,
              const [Color(0xFFFF9E7A), Color(0xFFC93B1E)],
              () => _startLevel(_level)),
          const SizedBox(height: 11),
          _bigButton('Home', Icons.home,
              const [Color(0xFFB388FF), Color(0xFF5B2E9B)],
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
                            color: Color(0xFF2A1A5E))),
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

/// Faceted origami crane per colour: folded wing, body, neck/head
/// with beak, tail — paper shading with gloss highlight and eye.
class _BirdPainter extends CustomPainter {
  _BirdPainter(this.color);
  final int color;

  @override
  void paint(Canvas canvas, Size size) {
    final (_, light, base, dark) = _birds[color % _birds.length];
    final w = size.width, h = size.height;
    Offset p(double x, double y) => Offset(w * x, h * y);
    void facet(List<Offset> pts, Color c) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final pt in pts.skip(1)) {
        path.lineTo(pt.dx, pt.dy);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = c);
      canvas.drawPath(
          path,
          Paint()
            ..color = Colors.white.withOpacity(0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
    }

    canvas.drawOval(
        Rect.fromLTWH(w * 0.18, h * 0.86, w * 0.64, h * 0.1),
        Paint()
          ..color = Colors.black.withOpacity(0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    facet([p(0.30, 0.62), p(0.04, 0.30), p(0.16, 0.72)], dark);
    facet([p(0.48, 0.58), p(0.30, 0.10), p(0.66, 0.42)], dark);
    facet([p(0.24, 0.70), p(0.50, 0.44), p(0.80, 0.62), p(0.55, 0.86)], base);
    facet([p(0.24, 0.70), p(0.55, 0.86), p(0.38, 0.88)], dark);
    facet([p(0.50, 0.62), p(0.38, 0.06), p(0.78, 0.50)], light);
    facet([p(0.50, 0.62), p(0.78, 0.50), p(0.62, 0.72)], base);
    facet([p(0.72, 0.60), p(0.84, 0.28), p(0.92, 0.34), p(0.82, 0.64)], base);
    facet([p(0.84, 0.28), p(0.98, 0.36), p(0.90, 0.42)], dark);
    canvas.drawCircle(
        p(0.875, 0.345), w * 0.028, Paint()..color = Colors.white);
    canvas.drawCircle(
        p(0.88, 0.35), w * 0.016, Paint()..color = const Color(0xFF2A1A5E));
    canvas.drawOval(Rect.fromLTWH(w * 0.42, h * 0.2, w * 0.2, h * 0.09),
        Paint()..color = Colors.white.withOpacity(0.5));
  }

  @override
  bool shouldRepaint(covariant _BirdPainter old) => old.color != color;
}

/// Dawn sky backdrop: sun glow, drifting clouds, distant paper
/// birds, falling petals, hills.
class _SkyPainter extends CustomPainter {
  _SkyPainter(this.pulse) : super(repaint: pulse);
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final sun = Offset(size.width * 0.78, size.height * 0.86);
    canvas.drawCircle(
        sun,
        size.width * 0.34,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFFE3A3).withOpacity(0.75),
            const Color(0xFFFFE3A3).withOpacity(0),
          ]).createShader(
              Rect.fromCircle(center: sun, radius: size.width * 0.34)));
    canvas.drawCircle(sun, size.width * 0.11,
        Paint()..color = const Color(0xFFFFF1CF).withOpacity(0.95));
    final rng = Random(33);
    for (var i = 0; i < 7; i++) {
      final cx = size.width *
          ((rng.nextDouble() + pulse.value * 0.02 * (i.isEven ? 1 : -1)) % 1.0);
      final cy = size.height * (0.06 + rng.nextDouble() * 0.4);
      final s = 26 + rng.nextDouble() * 40;
      final paint = Paint()..color = Colors.white.withOpacity(0.32);
      canvas.drawOval(Rect.fromLTWH(cx - s, cy, s * 2, s * 0.55), paint);
      canvas.drawOval(
          Rect.fromLTWH(cx - s * 0.55, cy - s * 0.32, s * 1.1, s * 0.6), paint);
    }
    for (var i = 0; i < 9; i++) {
      final x = size.width * ((rng.nextDouble() + pulse.value * 0.05) % 1.0);
      final y = size.height * (0.08 + rng.nextDouble() * 0.35);
      final s = 7 + rng.nextDouble() * 9;
      final path = Path()
        ..moveTo(x - s, y)
        ..lineTo(x, y - s * 0.55)
        ..lineTo(x + s, y)
        ..lineTo(x, y + s * 0.3)
        ..close();
      canvas.drawPath(path, Paint()..color = Colors.white.withOpacity(0.55));
    }
    const cols = [Color(0xFFFFD3E8), Color(0xFFFFF1F6), Color(0xFFFFC98B)];
    for (var i = 0; i < 46; i++) {
      final x = rng.nextDouble() * size.width;
      final y = size.height *
          ((rng.nextDouble() + pulse.value * (0.04 + rng.nextDouble() * 0.07)) %
              1.0);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rng.nextDouble() * 3 + pulse.value * 2);
      canvas.drawOval(const Rect.fromLTWH(-5, -2.6, 10, 5.2),
          Paint()..color = cols[i % 3].withOpacity(0.6));
      canvas.restore();
    }
    final hill = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.94)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.88,
          size.width * 0.55, size.height * 0.94)
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.99,
          size.width, size.height * 0.93)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
        hill, Paint()..color = const Color(0xFF2A1A5E).withOpacity(0.5));
  }

  @override
  bool shouldRepaint(covariant _SkyPainter old) => false;
}

/// Win confetti: falling paper petals.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.pulse) : super(repaint: pulse);
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [
      Color(0xFFFF7A59),
      Color(0xFF4FC3F7),
      Color(0xFFFFD166),
      Color(0xFFFF5D8F),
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
      canvas.drawOval(Rect.fromLTWH(-w / 2, -w / 4, w, w / 2),
          Paint()..color = colors[i % colors.length].withOpacity(0.9));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => false;
}
