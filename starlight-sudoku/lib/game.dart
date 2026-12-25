// Starlight Sudoku — premium purple / gold / silver observatory game.
// Splash -> Home -> How to Play -> Game -> Win/Lose, More Games
// (50 logo+name boxes, remote Firestore list + bundled fallback),
// rewarded TEST power-ups (Hint, Reveal, Mistake Eraser, +60s),
// banner fixed at the bottom, interstitial every 10 levels,
// separate Music/Sound toggles, background-e gele music+sfx+timer
// pause. App-er vitore dashboard nai — dashboard owner-only alada.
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
import 'sudoku.dart';

const _violet = Color(0xFF7B4DFF);
const _violetLight = Color(0xFFB388FF);
const _deep = Color(0xFF160A33);
const _deep2 = Color(0xFF241047);
const _gold = Color(0xFFFFD94D);
const _goldDeep = Color(0xFFE8A81C);
const _silver = Color(0xFFE8EAF6);
const _cyan = Color(0xFF4DD8FF);
const _pink = Color(0xFFFF5E9C);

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
      await music.setVolume(0.38);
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

class _Popup {
  _Popup(this.id, this.text, this.at, this.color);
  final int id;
  final String text;
  final Offset at;
  final Color color;
}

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

  SudokuPuzzle? _puzzle;
  List<int> _board = List.filled(81, 0);
  List<Set<int>> _notes = List.generate(81, (_) => <int>{});
  int? _selected;
  bool _notesMode = false;
  int? _shakeId;
  int? _hinted;
  int _score = 0;
  int _combo = 0;
  int _mistakes = 0;
  int _seconds = 0;
  int _secondsTotal = 1;
  Timer? _timer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  bool _generating = false;
  List<MoreGame> _moreGames = kMoreGames;
  final List<_Popup> _popups = [];
  int _popupSeq = 0;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat(reverse: true);
  late final AnimationController _twinkle = AnimationController(
      vsync: this, duration: const Duration(seconds: 3))
    ..repeat();
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  List<(Offset, Color)> _burstAt = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    MoreGamesService.instance.refresh().then((g) {
      if (mounted) setState(() => _moreGames = g);
    });
    PushService.instance.foregroundMessage.addListener(_onPush);
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
        _audio.startMusic();
        _audio.play('splash');
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _pulse.dispose();
    _twinkle.dispose();
    _burst.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Background-e gele background sound bajtei thakbe na: music,
    // sfx ar timer sob pause; fire ele music shudhu toggle on
    // thaklei resume.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _audio.pauseAll();
      if (_screen == _Screen.game && !_paused) {
        setState(() => _paused = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      _audio.resume();
    }
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    if (msg == null || !mounted) return;
    final title = msg.notification?.title ?? 'Starlight Sudoku';
    final body = msg.notification?.body ?? '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(body.isEmpty ? title : '$title — $body')),
    );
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

  Future<void> _savePrefs() async {
    await _prefs?.setInt('unlocked', _unlocked);
    await _prefs?.setInt('coins', _coins);
    await _prefs?.setInt('best', _best);
    await _prefs?.setBool('music', _audio.musicOn);
    await _prefs?.setBool('sound', _audio.soundOn);
  }

  // ---------- game flow ----------

  Future<void> _startLevel(int level) async {
    setState(() {
      _generating = true;
      _screen = _Screen.game;
    });
    // Generation can take a moment on hard levels; keep UI alive.
    final puzzle = await Future(() => generatePuzzle(level, rng: _rng));
    if (!mounted) return;
    final diff = difficultyForLevel(level);
    setState(() {
      _level = level;
      _puzzle = puzzle;
      _board = List.of(puzzle.givens);
      _notes = List.generate(81, (_) => <int>{});
      _selected = null;
      _notesMode = false;
      _score = 0;
      _combo = 0;
      _mistakes = 0;
      _seconds = diff.seconds;
      _secondsTotal = diff.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _generating = false;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
      setState(() => _seconds--);
      if (_seconds <= 15 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) {
        _seconds = 0;
        _lose('time');
      }
    });
  }

  int get _filled =>
      _board.where((v) => v != 0).length -
      (_puzzle?.clueCount ?? 0);
  int get _toFill => 81 - (_puzzle?.clueCount ?? 81);

  void _tapCell(int idx) {
    if (_paused || _adBusy || _generating) return;
    setState(() {
      _selected = idx;
      _hinted = null;
    });
    _audio.play('click');
  }

  void _popup(String text, Offset at, Color color) {
    final id = ++_popupSeq;
    setState(() => _popups.add(_Popup(id, text, at, color)));
    Future.delayed(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _popups.removeWhere((p) => p.id == id));
    });
  }

  void _burstAtCell(int idx) {
    final r = idx ~/ 9, c = idx % 9;
    _burstAt = [
      (Offset((c + 0.5) / 9, (r + 0.5) / 9), _gold),
      (Offset((c + 0.5) / 9, (r + 0.5) / 9), _cyan),
      (Offset((c + 0.5) / 9, (r + 0.5) / 9), _pink),
    ];
    _burst.forward(from: 0);
  }

  void _enterNumber(int v) {
    final idx = _selected;
    final puzzle = _puzzle;
    if (idx == null || puzzle == null || _paused || _adBusy) return;
    if (puzzle.givens[idx] != 0) {
      _shake(idx);
      return;
    }
    if (_notesMode) {
      setState(() {
        if (_notes[idx].contains(v)) {
          _notes[idx].remove(v);
        } else {
          _notes[idx].add(v);
        }
      });
      _audio.play('click');
      return;
    }
    if (_board[idx] == v) return;
    if (v == puzzle.solution[idx]) {
      _combo++;
      final mult = min(5, _combo);
      final gained = 20 * mult;
      setState(() {
        _board[idx] = v;
        _notes[idx].clear();
        // Clear that number from peer notes.
        for (final p in peersOf(idx)) {
          _notes[p].remove(v);
        }
      });
      _audio.play(_combo >= 3 ? 'star' : 'place');
      _burstAtCell(idx);
      final r = idx ~/ 9, c = idx % 9;
      _popup('+$gained${mult > 1 ? '  x$mult' : ''}',
          Offset((c + 0.5) / 9, (r + 0.2) / 9), _gold);
      // Score banks AFTER the star-burst animation.
      Future.delayed(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _score += gained);
      });
      if (isComplete(_board, puzzle.solution)) {
        Future.delayed(const Duration(milliseconds: 700), _win);
      }
    } else {
      _combo = 0;
      _mistakes++;
      _audio.play('wrong');
      _shake(idx);
      if (_mistakes >= 3) {
        Future.delayed(const Duration(milliseconds: 500), () => _lose('mistakes'));
      }
    }
    setState(() {});
  }

  void _shake(int idx) {
    setState(() => _shakeId = idx);
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) setState(() => _shakeId = null);
    });
  }

  void _erase() {
    final idx = _selected;
    final puzzle = _puzzle;
    if (idx == null || puzzle == null || _paused) return;
    if (puzzle.givens[idx] != 0) {
      _shake(idx);
      return;
    }
    setState(() {
      _board[idx] = 0;
      _notes[idx].clear();
    });
    _audio.play('erase');
  }

  void _win() {
    if (!mounted || _screen != _Screen.game) return;
    _timer?.cancel();
    final timeBonus = _seconds * 2;
    _score += 500 + timeBonus;
    final earned = 30 + _level * 2;
    _coins += earned;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _savePrefs();
    Backend.instance.log('game_end', {
      'level': _level,
      'score': _score,
      'result': 'win',
      'mistakes': _mistakes,
    });
    Backend.instance.log('level_up', {'level': _level + 1});
    PushService.instance
        .updateProfile({'bestScore': _best, 'level': _unlocked});
    _audio.play('win');
    setState(() => _screen = _Screen.win);
  }

  void _lose(String reason) {
    if (!mounted || _screen != _Screen.game) return;
    _timer?.cancel();
    if (_score > _best) _best = _score;
    _savePrefs();
    Backend.instance.log('game_end', {
      'level': _level,
      'score': _score,
      'result': 'lose_$reason',
      'mistakes': _mistakes,
    });
    PushService.instance
        .updateProfile({'bestScore': _best, 'level': _unlocked});
    _audio.play('lose');
    setState(() => _screen = _Screen.lose);
  }

  void _nextLevel() {
    final next = _level + 1;
    if (next % 10 == 0) {
      // Interstitial every 10 levels, at the natural break.
      Ads.instance.showInterstitial(() => _startLevel(next));
    } else {
      _startLevel(next);
    }
  }

  // ---------- rewarded power-ups ----------

  void _rewarded(VoidCallback apply) {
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
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Ad load hoyni — internet on kore abar try korun.')));
      },
    );
  }

  void _powerHint() {
    final puzzle = _puzzle;
    if (puzzle == null) return;
    _rewarded(() {
      final empty = [
        for (var i = 0; i < 81; i++)
          if (_board[i] == 0) i
      ];
      if (empty.isEmpty) return;
      final idx = _selected != null && _board[_selected!] == 0
          ? _selected!
          : empty[_rng.nextInt(empty.length)];
      setState(() {
        _selected = idx;
        _hinted = idx;
      });
      _audio.play('hint');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Hint: highlighted cell-e ${puzzle.solution[idx]} bosbe.')));
    });
  }

  void _powerReveal() {
    final puzzle = _puzzle;
    if (puzzle == null) return;
    _rewarded(() {
      final empty = [
        for (var i = 0; i < 81; i++)
          if (_board[i] == 0) i
      ];
      if (empty.isEmpty) return;
      final idx = _selected != null && _board[_selected!] == 0
          ? _selected!
          : empty[_rng.nextInt(empty.length)];
      setState(() {
        _selected = idx;
        _board[idx] = puzzle.solution[idx];
        _notes[idx].clear();
        for (final p in peersOf(idx)) {
          _notes[p].remove(puzzle.solution[idx]);
        }
      });
      _audio.play('golden');
      _burstAtCell(idx);
      if (isComplete(_board, puzzle.solution)) {
        Future.delayed(const Duration(milliseconds: 700), _win);
      }
    });
  }

  void _powerEraser() {
    _rewarded(() {
      setState(() {
        if (_mistakes > 0) _mistakes--;
      });
      _audio.play('hint');
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ekta mistake muche gelo!')));
    });
  }

  void _powerTime() {
    _rewarded(() {
      setState(() {
        _seconds += 60;
        _secondsTotal += 60;
      });
      _audio.play('golden');
    });
  }

  void _secondChance() {
    if (_secondChanceUsed) return;
    _rewarded(() {
      setState(() {
        _secondChanceUsed = true;
        _mistakes = max(0, _mistakes - 2);
        _seconds += 60;
        _secondsTotal += 60;
        _screen = _Screen.game;
      });
      _startTimer();
    });
  }

  // ---------- UI ----------

  String get _timeText {
    final m = _seconds ~/ 60;
    final s = _seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _twinkle,
              builder: (_, __) =>
                  CustomPaint(painter: _BackdropPainter(_twinkle.value)),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Expanded(child: _buildScreen()),
                const BannerAdBox(),
              ],
            ),
          ),
          if (_adBusy)
            Positioned.fill(
              child: Container(
                color: Colors.black54,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: _gold),
                      SizedBox(height: 14),
                      Text('TEST AD load hocche...',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildScreen() {
    switch (_screen) {
      case _Screen.splash:
        return _splash();
      case _Screen.home:
        return _home();
      case _Screen.howTo:
        return _howTo();
      case _Screen.game:
        return _game();
      case _Screen.win:
        return _end(win: true);
      case _Screen.lose:
        return _end(win: false);
      case _Screen.moreGames:
        return _moreGamesPage();
    }
  }

  Widget _logo(double size) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Transform.scale(
        scale: 1 + _pulse.value * 0.04,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.24),
            boxShadow: [
              BoxShadow(
                  color: _violet.withOpacity(0.65),
                  blurRadius: 34,
                  spreadRadius: 4),
              BoxShadow(
                  color: _gold.withOpacity(0.35), blurRadius: 18),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.24),
            child: Image.asset('assets/logo.png',
                width: size, height: size, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }

  Widget _title() {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [_silver, _violetLight, _gold],
      ).createShader(r),
      child: const Text(
        'STARLIGHT\nSUDOKU',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 44,
          height: 1.02,
          fontWeight: FontWeight.w900,
          letterSpacing: 3,
          color: Colors.white,
          shadows: [Shadow(color: _violet, blurRadius: 22)],
        ),
      ),
    );
  }

  Widget _splash() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _logo(170),
          const SizedBox(height: 26),
          _title(),
          const SizedBox(height: 14),
          const Text('★  OBSERVATORY NUMBER PUZZLE  ★',
              style: TextStyle(
                  color: _silver,
                  letterSpacing: 2.5,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 30),
          const CircularProgressIndicator(color: _gold),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: [color.withOpacity(0.35), color.withOpacity(0.15)]),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.8), width: 1.4),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, List<Color> colors,
      VoidCallback onTap,
      {double fontSize = 24}) {
    return GestureDetector(
      onTap: () {
        _audio.play('click');
        onTap();
      },
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, child) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 17),
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: colors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.6),
            boxShadow: [
              BoxShadow(
                  color: colors.last.withOpacity(0.55 + _pulse.value * 0.25),
                  blurRadius: 22,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: fontSize + 4),
              const SizedBox(width: 10),
              Text(label,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                      shadows: const [
                        Shadow(color: Colors.black38, blurRadius: 6)
                      ])),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toggle(String label, IconData icon, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: on
              ? [_violet, _deep2]
              : [Colors.grey.shade700, Colors.grey.shade900]),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
              color: on ? _violetLight : Colors.grey, width: 1.4),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: on ? _gold : Colors.grey, size: 19),
          const SizedBox(width: 7),
          Text('$label ${on ? 'ON' : 'OFF'}',
              style: TextStyle(
                  color: on ? Colors.white : Colors.grey.shade400,
                  fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }

  Widget _home() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _pill(Icons.monetization_on, '$_coins', _gold),
              _pill(Icons.emoji_events, 'Best $_best', _cyan),
            ],
          ),
          const SizedBox(height: 20),
          _logo(138),
          const SizedBox(height: 18),
          _title(),
          const SizedBox(height: 10),
          Text('Level $_unlocked  •  prottek row, column ar box-e 1-9',
              style: const TextStyle(color: _silver, fontSize: 15)),
          const SizedBox(height: 24),
          _bigButton('PLAY', Icons.play_arrow, [_gold, _goldDeep],
              () => _startLevel(_unlocked),
              fontSize: 30),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: _bigButton('Levels', Icons.grid_view,
                  [_violet, _deep2], _showLevels,
                  fontSize: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _bigButton('How to Play', Icons.help_outline,
                  [_cyan, const Color(0xFF1565C0)],
                  () => setState(() => _screen = _Screen.howTo),
                  fontSize: 19),
            ),
          ]),
          const SizedBox(height: 14),
          _bigButton('More Games', Icons.sports_esports,
              [_pink, const Color(0xFF8E24AA)],
              () => setState(() => _screen = _Screen.moreGames),
              fontSize: 20),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _toggle('Music', Icons.music_note, _audio.musicOn, () {
                setState(() => _audio.musicOn = !_audio.musicOn);
                _savePrefs();
                if (_audio.musicOn) {
                  _audio.startMusic();
                } else {
                  _audio.music.pause();
                }
              }),
              const SizedBox(width: 12),
              _toggle('Sound', Icons.volume_up, _audio.soundOn, () {
                setState(() => _audio.soundOn = !_audio.soundOn);
                _savePrefs();
                if (_audio.soundOn) _audio.play('click');
              }),
            ],
          ),
        ],
      ),
    );
  }

  void _showLevels() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _deep2,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) {
        final maxShow = max(_unlocked + 12, 30);
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Level beche nin  (∞ unlimited)',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900)),
              const SizedBox(height: 16),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 5,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10),
                  itemCount: maxShow,
                  itemBuilder: (_, i) {
                    final lv = i + 1;
                    final open = lv <= _unlocked;
                    return GestureDetector(
                      onTap: open
                          ? () {
                              Navigator.pop(ctx);
                              _startLevel(lv);
                            }
                          : null,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: open
                              ? [_violet, _deep]
                              : [Colors.grey.shade800, Colors.grey.shade900]),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: lv == _unlocked
                                  ? _gold
                                  : Colors.white24,
                              width: lv == _unlocked ? 2.2 : 1),
                        ),
                        child: Center(
                          child: open
                              ? Text('$lv',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 18))
                              : const Icon(Icons.lock,
                                  color: Colors.grey, size: 19),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _howTo() {
    Widget row(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_violet, _deep2]),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _violetLight),
              ),
              child: Icon(icon, color: _gold, size: 23),
            ),
            const SizedBox(width: 14),
            Expanded(
                child: Text(text,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, height: 1.35))),
          ]),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: _gold, size: 28),
            ),
            const Text('How to Play',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Center(child: _logo(96)),
          const SizedBox(height: 16),
          row(Icons.touch_app,
              'Khali cell-e tap korun, tarpor niche theke number bosan.'),
          row(Icons.grid_3x3,
              'Prottek row, column ar 3×3 box-e 1 theke 9 ekbar korei thakbe.'),
          row(Icons.edit_note,
              'Notes mode-e somvabbo number chhoto kore likhe rakhun.'),
          row(Icons.favorite,
              'Bhul number-e 1 heart jabe. 3 bhul ba time sesh hole game over.'),
          row(Icons.star,
              'Por por thik bosale combo bare — score star burst-er pore jog hoy.'),
          row(Icons.ondemand_video,
              'Hint, Reveal, Mistake Eraser ar +60s — TEST AD dekhe nin.'),
          const SizedBox(height: 20),
          _bigButton('PLAY', Icons.play_arrow, [_gold, _goldDeep],
              () => _startLevel(_unlocked),
              fontSize: 26),
        ],
      ),
    );
  }

  Widget _game() {
    if (_generating || _puzzle == null) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: _gold),
          SizedBox(height: 16),
          Text('Tara sajano hocche...',
              style: TextStyle(color: Colors.white, fontSize: 17)),
        ]),
      );
    }
    final progress = _toFill == 0 ? 1.0 : _filled / _toFill;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  _timer?.cancel();
                  setState(() => _screen = _Screen.home);
                },
                icon: const Icon(Icons.home, color: _gold, size: 27),
              ),
              Text('LEVEL $_level',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5)),
              const Spacer(),
              _pill(Icons.star, '$_score', _gold),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => setState(() => _paused = !_paused),
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                    color: _silver, size: 27),
              ),
            ],
          ),
          Row(
            children: [
              Icon(Icons.timer,
                  color: _seconds <= 15 ? Colors.redAccent : _cyan, size: 20),
              const SizedBox(width: 5),
              Text(_timeText,
                  style: TextStyle(
                      color: _seconds <= 15 ? Colors.redAccent : Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 17)),
              const SizedBox(width: 12),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (progress * 0.7 + (_secondsTotal == 0 ? 0 : _seconds / _secondsTotal) * 0.3).clamp(0, 1),
                    minHeight: 11,
                    backgroundColor: Colors.white12,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(_gold),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              for (var i = 0; i < 3; i++)
                Icon(i < 3 - _mistakes ? Icons.favorite : Icons.favorite_border,
                    color: _pink, size: 21),
              if (_combo >= 2) ...[
                const SizedBox(width: 8),
                Text('COMBO x${min(5, _combo)}',
                    style: const TextStyle(
                        color: _gold, fontWeight: FontWeight.w900)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Expanded(child: Center(child: _boardWidget())),
          const SizedBox(height: 10),
          _powerRow(),
          const SizedBox(height: 10),
          _numberPad(),
        ],
      ),
    );
  }

  Widget _boardWidget() {
    return LayoutBuilder(builder: (context, c) {
      final size = min(c.maxWidth, c.maxHeight);
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF2D1560), _deep],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _gold, width: 2.4),
                boxShadow: [
                  BoxShadow(
                      color: _violet.withOpacity(0.6),
                      blurRadius: 26,
                      spreadRadius: 2),
                ],
              ),
              padding: const EdgeInsets.all(6),
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 9),
                itemCount: 81,
                itemBuilder: (_, i) => _cell(i),
              ),
            ),
            // Star burst + score popups over the board.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _burst,
                  builder: (_, __) => CustomPaint(
                      painter: _BurstPainter(_burstAt, _burst.value)),
                ),
              ),
            ),
            for (final p in _popups)
              Positioned(
                left: p.at.dx * size - 34,
                top: p.at.dy * size - 12,
                width: 68,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 900),
                    builder: (_, t, child) => Opacity(
                      opacity: 1 - t,
                      child: Transform.translate(
                          offset: Offset(0, -34 * t), child: child),
                    ),
                    child: Text(p.text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: p.color,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                            shadows: const [
                              Shadow(color: Colors.black, blurRadius: 5)
                            ])),
                  ),
                ),
              ),
            if (_paused)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.72),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.nightlight_round,
                          color: _gold, size: 52),
                      const SizedBox(height: 10),
                      const Text('PAUSED',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 3)),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: 210,
                        child: _bigButton('Resume', Icons.play_arrow,
                            [_gold, _goldDeep],
                            () => setState(() => _paused = false),
                            fontSize: 20),
                      ),
                    ]),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget _cell(int idx) {
    final puzzle = _puzzle!;
    final r = idx ~/ 9, c = idx % 9;
    final given = puzzle.givens[idx] != 0;
    final value = _board[idx];
    final selected = _selected == idx;
    final peer =
        _selected != null && peersOf(_selected!).contains(idx);
    final sameNumber = _selected != null &&
        value != 0 &&
        value == _board[_selected!] &&
        !selected;
    final boxShade = ((r ~/ 3) + (c ~/ 3)) % 2 == 0;
    Color bg;
    if (selected) {
      bg = _gold.withOpacity(0.85);
    } else if (_hinted == idx) {
      bg = _pink.withOpacity(0.75);
    } else if (sameNumber) {
      bg = _cyan.withOpacity(0.45);
    } else if (peer) {
      bg = _violet.withOpacity(0.38);
    } else {
      bg = boxShade
          ? Colors.white.withOpacity(0.10)
          : Colors.white.withOpacity(0.04);
    }
    final shake = _shakeId == idx;
    return GestureDetector(
      onTap: () => _tapCell(idx),
      child: TweenAnimationBuilder<double>(
        key: ValueKey('cell-$idx-$shake'),
        tween: Tween(begin: 0, end: shake ? 1 : 0),
        duration: const Duration(milliseconds: 420),
        builder: (_, t, child) => Transform.translate(
          offset: Offset(shake ? sin(t * pi * 6) * 4 : 0, 0),
          child: child,
        ),
        child: Container(
          margin: EdgeInsets.only(
            left: c % 3 == 0 ? 2.2 : 0.7,
            right: c == 8 ? 2.2 : 0.7,
            top: r % 3 == 0 ? 2.2 : 0.7,
            bottom: r == 8 ? 2.2 : 0.7,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [bg, bg.withOpacity(bg.opacity * 0.72)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(7),
            border: selected
                ? Border.all(color: Colors.white, width: 2)
                : Border.all(color: Colors.white.withOpacity(0.13)),
            boxShadow: selected
                ? [
                    BoxShadow(
                        color: _gold.withOpacity(0.8), blurRadius: 12)
                  ]
                : null,
          ),
          child: value != 0
              ? Center(
                  child: Text('$value',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight:
                            given ? FontWeight.w900 : FontWeight.w700,
                        color: selected
                            ? _deep
                            : given
                                ? _silver
                                : _gold,
                        shadows: given
                            ? null
                            : const [
                                Shadow(color: _goldDeep, blurRadius: 7)
                              ],
                      )),
                )
              : _notes[idx].isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.all(2),
                      child: GridView.count(
                        crossAxisCount: 3,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          for (var n = 1; n <= 9; n++)
                            Center(
                              child: Text(
                                _notes[idx].contains(n) ? '$n' : '',
                                style: const TextStyle(
                                    color: _cyan,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _powerRow() {
    Widget power(IconData icon, String label, VoidCallback onTap) {
      return Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_deep2, _deep]),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _violetLight.withOpacity(0.8)),
            ),
            child: Column(children: [
              Icon(icon, color: _gold, size: 22),
              const SizedBox(height: 3),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800)),
              const Text('TEST AD',
                  style: TextStyle(
                      color: _cyan,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900)),
            ]),
          ),
        ),
      );
    }

    return Row(children: [
      power(Icons.lightbulb, 'Hint', _powerHint),
      power(Icons.auto_awesome, 'Reveal', _powerReveal),
      power(Icons.healing, 'Eraser', _powerEraser),
      power(Icons.more_time, '+60s', _powerTime),
    ]);
  }

  Widget _numberPad() {
    final counts = List<int>.filled(10, 0);
    for (final v in _board) {
      if (v != 0) counts[v]++;
    }
    return Column(
      children: [
        Row(
          children: [
            for (var n = 1; n <= 9; n++)
              Expanded(
                child: GestureDetector(
                  onTap: () => _enterNumber(n),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: counts[n] >= 9
                            ? [Colors.grey.shade700, Colors.grey.shade900]
                            : [_violet, _deep2],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: counts[n] >= 9
                              ? Colors.grey
                              : _violetLight),
                      boxShadow: counts[n] >= 9
                          ? null
                          : [
                              BoxShadow(
                                  color: _violet.withOpacity(0.5),
                                  blurRadius: 9,
                                  offset: const Offset(0, 4))
                            ],
                    ),
                    child: Column(children: [
                      Text('$n',
                          style: TextStyle(
                              color: counts[n] >= 9
                                  ? Colors.grey
                                  : Colors.white,
                              fontSize: 23,
                              fontWeight: FontWeight.w900)),
                      Text('${9 - counts[n]} baki',
                          style: TextStyle(
                              color: counts[n] >= 9
                                  ? Colors.grey
                                  : _cyan,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 9),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _toggle('Notes', Icons.edit_note, _notesMode,
                () => setState(() => _notesMode = !_notesMode)),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: _erase,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                decoration: BoxDecoration(
                  gradient:
                      const LinearGradient(colors: [_pink, Color(0xFF8E24AA)]),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white38),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.backspace, color: Colors.white, size: 19),
                  SizedBox(width: 7),
                  Text('Erase',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _end({required bool win}) {
    final stars = !win
        ? 0
        : _mistakes == 0
            ? 3
            : _mistakes == 1
                ? 2
                : 1;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
      child: Column(
        children: [
          _logo(118),
          const SizedBox(height: 18),
          Text(win ? 'LEVEL COMPLETE!' : 'GAME OVER',
              style: TextStyle(
                  color: win ? _gold : _pink,
                  fontSize: 33,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                  shadows: const [
                    Shadow(color: _violet, blurRadius: 18)
                  ])),
          const SizedBox(height: 12),
          if (win)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 500 + i * 260),
                    curve: Curves.elasticOut,
                    builder: (_, t, child) =>
                        Transform.scale(scale: t, child: child),
                    child: Icon(
                      i < stars ? Icons.star : Icons.star_border,
                      color: _gold,
                      size: i == 1 ? 58 : 46,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_deep2, _deep]),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _violetLight),
            ),
            child: Column(children: [
              _statRow('Score', '$_score'),
              _statRow('Best', '$_best'),
              _statRow('Level', '$_level'),
              _statRow('Mistakes', '$_mistakes / 3'),
              _statRow('Coins', '$_coins'),
            ]),
          ),
          const SizedBox(height: 22),
          if (win)
            _bigButton('NEXT LEVEL', Icons.arrow_forward,
                [_gold, _goldDeep], _nextLevel,
                fontSize: 25)
          else if (!_secondChanceUsed)
            _bigButton('SECOND CHANCE (TEST AD)', Icons.favorite,
                [_pink, const Color(0xFF8E24AA)], _secondChance,
                fontSize: 19),
          const SizedBox(height: 13),
          Row(children: [
            Expanded(
              child: _bigButton(win ? 'Replay' : 'Try Again', Icons.replay,
                  [_violet, _deep2], () => _startLevel(_level),
                  fontSize: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _bigButton('Home', Icons.home,
                  [_cyan, const Color(0xFF1565C0)],
                  () => setState(() => _screen = _Screen.home),
                  fontSize: 19),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _statRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(color: _silver, fontSize: 16)),
          Text(v,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }

  Widget _moreGamesPage() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: _gold, size: 28),
            ),
            const Text('More Games',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900)),
            const Spacer(),
            _pill(Icons.sports_esports, '${_moreGames.length}', _pink),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.78,
              ),
              itemCount: _moreGames.length,
              itemBuilder: (_, i) {
                final g = _moreGames[i];
                return GestureDetector(
                  onTap: () async {
                    _audio.play('click');
                    final uri = Uri.parse(g.storeUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    }
                  },
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: g.colors),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                                color: Colors.white.withOpacity(0.5),
                                width: 1.4),
                            boxShadow: [
                              BoxShadow(
                                  color: g.colors.last.withOpacity(0.55),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6)),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(21),
                            child: Image.asset(
                              g.logoAsset,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Center(
                                child: Icon(moreGameSymbol(g),
                                    color: Colors.white, size: 46),
                              ),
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
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              height: 1.15)),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Observatory backdrop: violet gradient sky, twinkling stars,
/// glowing moon, distant dome + hills silhouette.
class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF2A1160), _deep2, _deep],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(rect),
    );
    final rng = Random(42);
    for (var i = 0; i < 130; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.82;
      final r = 0.8 + rng.nextDouble() * 1.9;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * sin((t + rng.nextDouble()) * pi * 2));
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = Colors.white.withOpacity(0.75 * tw),
      );
      if (r > 2.2) {
        final p = Paint()
          ..color = _gold.withOpacity(0.55 * tw)
          ..strokeWidth = 1.1;
        canvas.drawLine(Offset(x - 6, y), Offset(x + 6, y), p);
        canvas.drawLine(Offset(x, y - 6), Offset(x, y + 6), p);
      }
    }
    // Moon with glow.
    final moon = Offset(size.width * 0.84, size.height * 0.10);
    canvas.drawCircle(moon, 52,
        Paint()..color = _gold.withOpacity(0.16));
    canvas.drawCircle(moon, 34,
        Paint()..color = const Color(0xFFFFF3C4));
    canvas.drawCircle(Offset(moon.dx - 11, moon.dy - 7), 7,
        Paint()..color = const Color(0xFFE8D9A0));
    canvas.drawCircle(Offset(moon.dx + 9, moon.dy + 12), 5,
        Paint()..color = const Color(0xFFE8D9A0));
    // Hills + observatory dome silhouette.
    final hill = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.90)
      ..quadraticBezierTo(size.width * 0.28, size.height * 0.82,
          size.width * 0.55, size.height * 0.90)
      ..quadraticBezierTo(size.width * 0.82, size.height * 0.97,
          size.width, size.height * 0.92)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(hill, Paint()..color = const Color(0xFF0D0524));
    final domeC = Offset(size.width * 0.20, size.height * 0.895);
    canvas.drawArc(
      Rect.fromCircle(center: domeC, radius: 34),
      pi,
      pi,
      true,
      Paint()..color = const Color(0xFF1B0B3D),
    );
    canvas.drawRect(
      Rect.fromLTWH(domeC.dx - 34, domeC.dy, 68, 26),
      Paint()..color = const Color(0xFF1B0B3D),
    );
    // Telescope slit glow.
    canvas.drawLine(
      Offset(domeC.dx + 4, domeC.dy - 30),
      Offset(domeC.dx + 20, domeC.dy - 8),
      Paint()
        ..color = _gold.withOpacity(0.85)
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t;
}

/// Star burst particles at board-relative positions.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.at, this.t);
  final List<(Offset, Color)> at;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    for (final (rel, color) in at) {
      final center = Offset(rel.dx * size.width, rel.dy * size.height);
      for (var i = 0; i < 10; i++) {
        final ang = i / 10 * pi * 2 + color.value % 7;
        final dist = 12 + t * 46;
        final pos = center + Offset(cos(ang), sin(ang)) * dist;
        canvas.drawCircle(
          pos,
          3.4 * (1 - t) + 0.8,
          Paint()..color = color.withOpacity(1 - t),
        );
      }
      canvas.drawCircle(
        center,
        8 + t * 30,
        Paint()
          ..color = color.withOpacity(0.35 * (1 - t))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.at != at;
}
