// Garden Hose Puzzle — premium green / sky-blue / sunny-yellow cottage garden
// game. Splash -> Home -> How to Play -> Game -> Win/Lose, More
// Games (50 logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Hint, Auto-Turn, +5 Moves,
// +30s), banner fixed at the bottom, interstitial every 10 levels,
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
import 'hose.dart';
import 'more_games.dart';
import 'push.dart';

const _bronze = Color(0xFF2E9E5B);
const _bronzeLight = Color(0xFFB7E778);
const _bronzeDeep = Color(0xFF166534);
const _burgundy = Color(0xFF14532D);
const _burgundyDeep = Color(0xFF082F2A);
const _parchment = Color(0xFFFFF7D6);
const _gold = Color(0xFFFFD94D);
const _teal = Color(0xFF38BDF8);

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
      await music.setVolume(0.4);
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
  ClockBoard? _board;
  int _boardEpoch = 0;
  Set<int> _flow = {};
  int? _hinted;
  int? _shakeId;
  int _score = 0;
  int _combo = 0;
  int _moves = 0;
  int _movesTotal = 1;
  int _seconds = 0;
  Timer? _timer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  List<MoreGame> _moreGames = kMoreGames;
  final List<_Popup> _popups = [];
  int _popupSeq = 0;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat(reverse: true);
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 14))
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
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Garden Hose Puzzle'});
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
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _pulse.dispose();
    _spin.dispose();
    _burst.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      behavior: SnackBarBehavior.floating,
      backgroundColor: _burgundy,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 70),
      duration: const Duration(seconds: 2),
    ));
  }

  void _savePrefs() {
    _prefs?.setInt('unlocked', _unlocked);
    _prefs?.setInt('coins', _coins);
    _prefs?.setInt('best', _best);
    _prefs?.setBool('music', _audio.musicOn);
    _prefs?.setBool('sound', _audio.soundOn);
  }

  void _startLevel(int level) {
    final cfg = configForLevel(level);
    setState(() {
      _level = level;
      _board = ClockBoard.generate(level, _rng);
      _boardEpoch++;
      _flow = _board!.flow();
      _hinted = null;
      _score = 0;
      _combo = 0;
      _moves = cfg.moves;
      _movesTotal = cfg.moves;
      _seconds = cfg.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused) return;
      setState(() => _seconds--);
      if (_seconds <= 5 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh!');
    });
  }

  void _tapTile(int i, Offset at) {
    final board = _board;
    if (board == null || _paused || _screen != _Screen.game) return;
    final tile = board.tiles[i];
    if (tile.locked) {
      _audio.play('wrong');
      setState(() => _shakeId = i);
      Future.delayed(const Duration(milliseconds: 350),
          () => mounted ? setState(() => _shakeId = null) : null);
      _toast('Riveted gear — eta ghure na!');
      return;
    }
    final flowBefore = _flow.length;
    setState(() {
      tile.rotation = (tile.rotation + 1) % 4;
      _moves--;
      if (_hinted == i) _hinted = null;
    });
    _audio.play('turn');
    // Score lands after the turn animation, when the golden flow
    // visibly extends through the newly connected channels.
    Future.delayed(const Duration(milliseconds: 280), () {
      if (!mounted || _screen != _Screen.game) return;
      final newFlow = board.flow();
      final gained = newFlow.length - flowBefore;
      setState(() {
        _flow = newFlow;
        if (gained > 0) {
          _combo = min(_combo + 1, 5);
          final pts = gained * 20 * _combo;
          _score += pts;
          _popups.add(_Popup(_popupSeq++, '+$pts', at, _gold));
          _burstAt = [(at, _gold), (at, _teal)];
          _burst.forward(from: 0);
        } else if (gained < 0) {
          _combo = 0;
        }
      });
      if (gained > 0) _audio.play('flow');
      if (board.solved) {
        _win();
      } else if (_moves <= 0) {
        _lose('Moves sesh!');
      }
    });
  }

  void _win() {
    _timer?.cancel();
    _audio.play('unlock');
    final bonus = _seconds * 5 + _moves * 15;
    final stars =
        _moves >= _movesTotal * 0.45 ? 3 : _moves >= _movesTotal * 0.2 ? 2 : 1;
    setState(() {
      _score += bonus;
      _coins += 20 + stars * 10;
      if (_score > _best) _best = _score;
      if (_level >= _unlocked) _unlocked = _level + 1;
      _screen = _Screen.win;
    });
    _savePrefs();
    Backend.instance.log('game_end',
        {'level': _level, 'score': _score, 'result': 'win', 'stars': stars});
    Backend.instance.log('level_up', {'level': _level + 1});
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Garden Hose Puzzle'});
  }

  void _lose(String reason) {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    _audio.play('lose');
    setState(() => _screen = _Screen.lose);
    Backend.instance.log('game_end',
        {'level': _level, 'score': _score, 'result': 'lose', 'reason': reason});
  }

  void _nextLevel() {
    final next = _level + 1;
    _audio.play('click');
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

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
        _toast('Ad load hoyni — internet on kore abar tap korun.');
      },
    );
  }

  void _powerHint() => _rewarded(() {
        final i = _board?.hintTile();
        if (i == null) {
          _toast('Sob path gear thik ache!');
          return;
        }
        _audio.play('hint');
        setState(() => _hinted = i);
        _toast('Golden gear-ta ghuriye thik korun!');
      });

  void _powerAutoTurn() => _rewarded(() {
        final board = _board;
        final i = board?.hintTile();
        if (board == null || i == null) {
          _toast('Auto-Turn lagbe na — path thik ache!');
          return;
        }
        _audio.play('golden');
        setState(() {
          board.tiles[i].rotation = board.tiles[i].solutionRotation;
          _hinted = null;
        });
        Future.delayed(const Duration(milliseconds: 300), () {
          if (!mounted || _screen != _Screen.game) return;
          setState(() => _flow = board.flow());
          if (board.solved) _win();
        });
      });

  void _powerMoves() => _rewarded(() {
        _audio.play('golden');
        setState(() {
          _moves += 5;
          _movesTotal += 5;
        });
        _toast('+5 Moves peyechen!');
      });

  void _powerTime() => _rewarded(() {
        _audio.play('golden');
        setState(() {
          _seconds += 30;
        });
        _toast('+30 second peyechen!');
      });

  void _secondChance() {
    if (_secondChanceUsed) return;
    _rewarded(() {
      _audio.play('golden');
      setState(() {
        _secondChanceUsed = true;
        _moves = max(_moves, 0) + 5;
        _movesTotal += 5;
        _seconds = max(_seconds, 0) + 30;
        _screen = _Screen.game;
        _paused = false;
      });
      _startTimer();
    });
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _Backdrop()),
          SafeArea(
            child: Column(
              children: [
                Expanded(child: _screenWidget()),
                const BannerAdBox(),
              ],
            ),
          ),
          if (_adBusy)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0xAA1A050D),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: _gold),
                      SizedBox(height: 14),
                      Text('Test ad load hocche…',
                          style: TextStyle(
                              color: _parchment,
                              fontWeight: FontWeight.w800,
                              fontSize: 16)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _screenWidget() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: switch (_screen) {
        _Screen.splash => _splash(),
        _Screen.home => _home(),
        _Screen.howTo => _howTo(),
        _Screen.game => _game(),
        _Screen.win => _end(win: true),
        _Screen.lose => _end(win: false),
        _Screen.moreGames => _moreGamesPage(),
      },
    );
  }

  Widget _logo(double size) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Transform.scale(
        scale: 1 + _pulse.value * 0.04,
        child: child,
      ),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.24),
          boxShadow: [
            BoxShadow(
                color: _gold.withOpacity(0.45),
                blurRadius: 34,
                spreadRadius: 2),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.24),
          child: Image.asset('assets/logo.png', fit: BoxFit.cover),
        ),
      ),
    );
  }

  Widget _title(String text, double size) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [_bronzeLight, _gold, _bronze, _bronzeLight],
      ).createShader(r),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
          color: Colors.white,
          shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
        ),
      ),
    );
  }

  Widget _splash() {
    return Center(
      key: const ValueKey('splash'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _logo(168),
          const SizedBox(height: 22),
          _title('CLOCKWORK\nKEYS', 42),
          const SizedBox(height: 12),
          const Text('Hose ghuriye ful fotan!',
              style: TextStyle(
                  color: _parchment,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 26),
          const SizedBox(
            width: 150,
            child: LinearProgressIndicator(
              color: _gold,
              backgroundColor: Color(0x44F6E7C8),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color, color.withOpacity(0.65)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _bronzeLight.withOpacity(0.7)),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: Colors.white),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, List<Color> colors,
      VoidCallback onTap,
      {double fontSize = 24}) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Transform.scale(
          scale: label == 'PLAY' ? 1 + _pulse.value * 0.03 : 1, child: child),
      child: GestureDetector(
        onTap: () {
          _audio.play('click');
          onTap();
        },
        child: Container(
          height: 66,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: colors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.6),
            boxShadow: [
              BoxShadow(
                  color: colors.last.withOpacity(0.55),
                  blurRadius: 18,
                  offset: const Offset(0, 6)),
            ],
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: Colors.white, size: 30),
            const SizedBox(width: 10),
            Text(label,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.4,
                    shadows: const [
                      Shadow(color: Colors.black45, blurRadius: 4)
                    ])),
          ]),
        ),
      ),
    );
  }

  Widget _toggle(String label, IconData icon, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: on ? _bronze : const Color(0x553A2410),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _bronzeLight.withOpacity(0.8)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: on ? Colors.white : _parchment.withOpacity(0.6)),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  color: on ? Colors.white : _parchment.withOpacity(0.6),
                  fontWeight: FontWeight.w900)),
          const SizedBox(width: 7),
          Icon(on ? Icons.check_circle : Icons.cancel,
              size: 18, color: on ? _gold : _parchment.withOpacity(0.5)),
        ]),
      ),
    );
  }

  Widget _home() {
    return SingleChildScrollView(
      key: const ValueKey('home'),
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _chip(Icons.monetization_on, '$_coins', _bronzeDeep),
              _chip(Icons.emoji_events, 'Best $_best', _burgundy),
            ],
          ),
          const SizedBox(height: 18),
          _logo(142),
          const SizedBox(height: 14),
          _title('CLOCKWORK KEYS', 34),
          const SizedBox(height: 6),
          const Text('Hose ghuriye pani ful porjonto nin!',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: _parchment,
                  fontWeight: FontWeight.w700,
                  fontSize: 15)),
          const SizedBox(height: 22),
          _bigButton('PLAY', Icons.play_arrow_rounded,
              const [Color(0xFFE8A33D), Color(0xFFB45F06)],
              () => _startLevel(_level)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: _bigButton('Level $_level', Icons.layers,
                  const [Color(0xFF8E2434), _burgundy], _levelSelect,
                  fontSize: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _bigButton('How to Play', Icons.help_outline,
                  const [Color(0xFF1F8A80), Color(0xFF0E5A54)],
                  () => setState(() => _screen = _Screen.howTo),
                  fontSize: 18),
            ),
          ]),
          const SizedBox(height: 12),
          _bigButton('More Games', Icons.sports_esports,
              const [Color(0xFF6D28A8), Color(0xFF3E1466)],
              () => setState(() => _screen = _Screen.moreGames),
              fontSize: 20),
          const SizedBox(height: 18),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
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
          ]),
        ],
      ),
    );
  }

  void _levelSelect() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _burgundyDeep,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _title('LEVEL BECHE NIN', 22),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 1; i <= min(_unlocked + 5, 60); i++)
                GestureDetector(
                  onTap: i <= _unlocked
                      ? () {
                          Navigator.pop(ctx);
                          _startLevel(i);
                        }
                      : null,
                  child: Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: i <= _unlocked
                              ? const [Color(0xFFE8A33D), Color(0xFFB45F06)]
                              : const [Color(0xFF4A3540), Color(0xFF33222B)]),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                          color: i == _level ? _gold : Colors.white24,
                          width: i == _level ? 2.4 : 1),
                    ),
                    child: i <= _unlocked
                        ? Text('$i',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 18))
                        : const Icon(Icons.local_florist, color: Colors.white54),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          const Text('Level unlimited — joto upore, toto kothin!',
              style: TextStyle(color: _parchment, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _howTo() {
    Widget row(IconData icon, String text, Color color) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
                child: Text(text,
                    style: const TextStyle(
                        color: _parchment,
                        fontSize: 16,
                        fontWeight: FontWeight.w700))),
          ]),
        );
    return SingleChildScrollView(
      key: const ValueKey('howto'),
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Column(children: [
        _title('KIVABE KHELBEN', 28),
        const SizedBox(height: 16),
        row(Icons.water_drop, 'Baam diker tap theke pani flow shuru hobe.',
            _bronzeDeep),
        row(Icons.touch_app, 'Hose tile-e tap korlei 90° ghure jabe.',
            const Color(0xFF8E2434)),
        row(Icons.route,
            'Pipe miliye pani dan diker ful porjonto pouchate hobe.',
            const Color(0xFF0E5A54)),
        row(Icons.push_pin, 'Riveted gear ghure na — or pas diye poth banan.',
            const Color(0xFF6D28A8)),
        row(Icons.timer, 'Moves ar time sesh howar agei ful fotan!',
            const Color(0xFFB45F06)),
        const SizedBox(height: 20),
        _bigButton('PLAY', Icons.play_arrow_rounded,
            const [Color(0xFFE8A33D), Color(0xFFB45F06)],
            () => _startLevel(_level)),
        const SizedBox(height: 12),
        _bigButton('Home', Icons.home,
            const [Color(0xFF8E2434), _burgundy],
            () => setState(() => _screen = _Screen.home),
            fontSize: 20),
      ]),
    );
  }

  Widget _hudChip(IconData icon, String text, Color color,
      {bool danger = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: danger
                ? const [Color(0xFFD32F2F), Color(0xFF8E1414)]
                : [color, color.withOpacity(0.65)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _bronzeLight.withOpacity(0.7)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: Colors.white),
        const SizedBox(width: 5),
        Text(text,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _game() {
    final board = _board!;
    final progress =
        board.path.isEmpty ? 0.0 : _flow.length / board.path.length;
    return Padding(
      key: ValueKey('game-$_boardEpoch'),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: () {
                  _timer?.cancel();
                  setState(() => _screen = _Screen.home);
                },
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: _burgundy,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _bronzeLight.withOpacity(0.7)),
                  ),
                  child: const Icon(Icons.home, color: _parchment),
                ),
              ),
              _title('LEVEL $_level', 24),
              GestureDetector(
                onTap: () => setState(() => _paused = !_paused),
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: _burgundy,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _bronzeLight.withOpacity(0.7)),
                  ),
                  child: Icon(_paused ? Icons.play_arrow : Icons.pause,
                      color: _parchment),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _hudChip(Icons.star, '$_score', _bronzeDeep),
              if (_combo > 1)
                _hudChip(Icons.local_fire_department, 'x$_combo',
                    const Color(0xFFB45F06)),
              _hudChip(Icons.touch_app, '$_moves', const Color(0xFF0E5A54),
                  danger: _moves <= 5),
              _hudChip(Icons.timer, '${_seconds}s', const Color(0xFF8E2434),
                  danger: _seconds <= 10),
            ],
          ),
          const SizedBox(height: 10),
          // Golden flow progress toward the lock.
          Container(
            height: 14,
            decoration: BoxDecoration(
              color: const Color(0x553A2410),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _bronzeLight.withOpacity(0.6)),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  gradient:
                      const LinearGradient(colors: [_bronzeLight, _gold]),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(child: _boardWidget(board)),
          const SizedBox(height: 10),
          Row(children: [
            _powerButton(Icons.lightbulb, 'Hint', _powerHint),
            _powerButton(Icons.auto_fix_high, 'Auto-Turn', _powerAutoTurn),
            _powerButton(Icons.add_circle, '+5 Moves', _powerMoves),
            _powerButton(Icons.more_time, '+30s', _powerTime),
          ]),
        ],
      ),
    );
  }

  Widget _powerButton(IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [Color(0xFF8E2434), _burgundy],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _bronzeLight.withOpacity(0.75)),
              boxShadow: const [
                BoxShadow(color: Colors.black38, blurRadius: 6)
              ],
            ),
            child: Column(children: [
              Icon(icon, color: _gold, size: 24),
              const SizedBox(height: 3),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 12)),
              const Text('TEST AD',
                  style: TextStyle(
                      color: _bronzeLight,
                      fontWeight: FontWeight.w800,
                      fontSize: 9)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _boardWidget(ClockBoard board) {
    return LayoutBuilder(builder: (context, constraints) {
      final side = min(constraints.maxWidth - 56,
          constraints.maxHeight * board.cols / board.rows);
      final tileSize = side / board.cols;
      final boardW = tileSize * board.cols;
      final boardH = tileSize * board.rows;
      return Center(
        child: SizedBox(
          width: boardW + 56,
          height: boardH,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Key (west) and lock (east) markers.
              Positioned(
                left: 0,
                top: board.entryRow * tileSize + tileSize / 2 - 20,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, __) => Transform.scale(
                    scale: 1 + _pulse.value * 0.12,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                            colors: [_bronzeLight, _bronzeDeep]),
                        boxShadow: [
                          BoxShadow(color: _gold, blurRadius: 16)
                        ],
                      ),
                      child: const Icon(Icons.water_drop,
                          color: Colors.white, size: 24),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: board.exitRow * tileSize + tileSize / 2 - 20,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                        colors: [Color(0xFFB03050), _burgundy]),
                    border: Border.all(color: _gold, width: 2),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 10)
                    ],
                  ),
                  child:
                      const Icon(Icons.local_florist, color: _gold, size: 24),
                ),
              ),
              Positioned(
                left: 28,
                top: 0,
                child: Container(
                  width: boardW,
                  height: boardH,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF4A2A12), Color(0xFF2A1608)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _bronze, width: 2.4),
                    boxShadow: const [
                      BoxShadow(color: Color(0xAA000000), blurRadius: 18)
                    ],
                  ),
                  child: Stack(
                    children: [
                      GridView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: board.cols,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                        ),
                        itemCount: board.tiles.length,
                        itemBuilder: (ctx, i) {
                          final tile = board.tiles[i];
                          return TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration:
                                Duration(milliseconds: 260 + (i % 9) * 45),
                            curve: Curves.easeOutBack,
                            builder: (_, v, child) => Transform.scale(
                                scale: v.clamp(0.0, 1.15), child: child),
                            child: GestureDetector(
                              onTapDown: (d) => _tapTile(
                                  i,
                                  Offset(
                                    28 +
                                        (i % board.cols) * tileSize +
                                        tileSize / 2,
                                    (i ~/ board.cols) * tileSize +
                                        tileSize / 2,
                                  )),
                              child: _TileWidget(
                                tile: tile,
                                flowing: _flow.contains(i),
                                hinted: _hinted == i,
                                shaking: _shakeId == i,
                                pulse: _pulse,
                                spin: _spin,
                              ),
                            ),
                          );
                        },
                      ),
                      // Score popups + sparkle burst.
                      for (final p in _popups)
                        Positioned(
                          left: p.at.dx - 28,
                          top: p.at.dy - 40,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(p.id),
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 900),
                            onEnd: () {
                              if (mounted) {
                                setState(() => _popups.remove(p));
                              }
                            },
                            builder: (_, v, __) => Opacity(
                              opacity: 1 - v,
                              child: Transform.translate(
                                offset: Offset(0, -34 * v),
                                child: Text(p.text,
                                    style: TextStyle(
                                        color: p.color,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        shadows: const [
                                          Shadow(
                                              color: Colors.black,
                                              blurRadius: 5)
                                        ])),
                              ),
                            ),
                          ),
                        ),
                      AnimatedBuilder(
                        animation: _burst,
                        builder: (_, __) {
                          if (_burst.value == 0 || _burst.value == 1) {
                            return const SizedBox.shrink();
                          }
                          return CustomPaint(
                            size: Size(boardW, boardH),
                            painter: _BurstPainter(_burstAt, _burst.value),
                          );
                        },
                      ),
                      if (_paused)
                        Positioned.fill(
                          child: ColoredBox(
                            color: const Color(0xBB1A050D),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _title('PAUSED', 32),
                                  const SizedBox(height: 16),
                                  SizedBox(
                                    width: 190,
                                    child: _bigButton(
                                        'Resume',
                                        Icons.play_arrow,
                                        const [
                                          Color(0xFFE8A33D),
                                          Color(0xFFB45F06)
                                        ],
                                        () =>
                                            setState(() => _paused = false),
                                        fontSize: 20),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _end({required bool win}) {
    final stars =
        _moves >= _movesTotal * 0.45 ? 3 : _moves >= _movesTotal * 0.2 ? 2 : 1;
    return SingleChildScrollView(
      key: ValueKey(win ? 'win' : 'lose'),
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
      child: Column(children: [
        if (win)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 450 + i * 220),
                curve: Curves.elasticOut,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Icon(Icons.star,
                    size: i == 1 ? 76 : 58,
                    color: i < stars ? _gold : const Color(0xFF6B5560)),
              ),
          ])
        else
          const Icon(Icons.local_florist, size: 84, color: _bronzeLight),
        const SizedBox(height: 14),
        _title(win ? 'FUL FUTECHE!' : 'FUL FUTLO NA', 32),
        const SizedBox(height: 8),
        Text(
          win
              ? 'Level $_level complete! Pani peye ful futeche.'
              : 'Level $_level — arektu holei hoto!',
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: _parchment, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 18),
        Wrap(spacing: 10, alignment: WrapAlignment.center, children: [
          _chip(Icons.star, 'Score $_score', _bronzeDeep),
          _chip(Icons.monetization_on, 'Coins $_coins', _burgundy),
          _chip(Icons.emoji_events, 'Best $_best', const Color(0xFF0E5A54)),
        ]),
        const SizedBox(height: 24),
        if (win)
          _bigButton('NEXT LEVEL', Icons.skip_next,
              const [Color(0xFFE8A33D), Color(0xFFB45F06)], _nextLevel)
        else if (!_secondChanceUsed)
          _bigButton('Second Chance', Icons.replay_circle_filled,
              const [Color(0xFF1F8A80), Color(0xFF0E5A54)], _secondChance,
              fontSize: 21),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _bigButton('Replay', Icons.replay,
                const [Color(0xFF8E2434), _burgundy],
                () => _startLevel(_level),
                fontSize: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _bigButton('Home', Icons.home,
                const [Color(0xFF6D28A8), Color(0xFF3E1466)],
                () => setState(() => _screen = _Screen.home),
                fontSize: 19),
          ),
        ]),
      ]),
    );
  }

  Widget _moreGamesPage() {
    return Column(
      key: const ValueKey('moreGames'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(children: [
            GestureDetector(
              onTap: () => setState(() => _screen = _Screen.home),
              child: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: _burgundy,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _bronzeLight.withOpacity(0.7)),
                ),
                child: const Icon(Icons.arrow_back, color: _parchment),
              ),
            ),
            const SizedBox(width: 14),
            _title('MORE GAMES', 26),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.82,
            ),
            itemCount: _moreGames.length,
            itemBuilder: (ctx, i) {
              final game = _moreGames[i];
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 240 + (i % 12) * 40),
                curve: Curves.easeOutBack,
                builder: (_, v, child) =>
                    Transform.scale(scale: v.clamp(0.0, 1.1), child: child),
                child: GestureDetector(
                  onTap: () async {
                    _audio.play('click');
                    final uri = Uri.parse(game.storeUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    }
                  },
                  child: Column(children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: _bronzeLight.withOpacity(0.65), width: 1.4),
                          boxShadow: const [
                            BoxShadow(color: Colors.black45, blurRadius: 8)
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(19),
                          child: Image.asset(
                            game.logoAsset,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: game.colors),
                              ),
                              child: Icon(moreGameSymbol(game),
                                  color: Colors.white, size: 44),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(game.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: _parchment,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5)),
                  ]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Steampunk backdrop: burgundy gradient, drifting brass gears,
/// parchment glow, floating dust motes.
class _Backdrop extends StatefulWidget {
  const _Backdrop();
  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 24))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => CustomPaint(
        painter: _BackdropPainter(_c.value),
        size: Size.infinite,
      ),
    );
  }
}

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
          colors: [Color(0xFF4A0E20), _burgundyDeep, Color(0xFF1C060E)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(rect),
    );
    // Warm parchment glow top-centre.
    canvas.drawCircle(
      Offset(size.width / 2, size.height * 0.16),
      size.width * 0.62,
      Paint()
        ..shader = RadialGradient(colors: [
          _bronzeLight.withOpacity(0.30),
          Colors.transparent,
        ]).createShader(Rect.fromCircle(
            center: Offset(size.width / 2, size.height * 0.16),
            radius: size.width * 0.62)),
    );
    // Slow rotating background gears.
    final gearPaint = Paint()..color = _bronze.withOpacity(0.13);
    final gears = <(double, double, double, double)>[
      (0.08, 0.10, 54, 1),
      (0.92, 0.22, 72, -1),
      (0.14, 0.78, 64, -1),
      (0.88, 0.86, 48, 1),
      (0.55, 0.55, 38, 1),
    ];
    for (final (fx, fy, r, dir) in gears) {
      _drawGear(canvas, Offset(size.width * fx, size.height * fy), r,
          t * 2 * pi * dir, gearPaint);
    }
    // Dust motes drifting up.
    final mote = Paint()..color = _parchment.withOpacity(0.5);
    final rng = Random(7);
    for (var i = 0; i < 34; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.02 + rng.nextDouble() * 0.05;
      final y = ((rng.nextDouble() - t * speed) % 1.0) * size.height;
      canvas.drawCircle(Offset(x, y), 1.2 + rng.nextDouble() * 1.8, mote);
    }
  }

  static void _drawGear(
      Canvas canvas, Offset center, double radius, double angle, Paint paint) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    const teeth = 10;
    for (var i = 0; i < teeth; i++) {
      canvas.save();
      canvas.rotate(i * 2 * pi / teeth);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-radius * 0.16, -radius * 1.18, radius * 0.32,
              radius * 0.42),
          Radius.circular(radius * 0.08),
        ),
        paint,
      );
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, radius * 0.86, paint);
    canvas.drawCircle(
        Offset.zero,
        radius * 0.34,
        Paint()..color = _burgundyDeep.withOpacity(0.55));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t;
}

/// One brass gear tile: plate, rotating channel, rivets, golden
/// flow glow when connected to the key.
class _TileWidget extends StatelessWidget {
  const _TileWidget({
    required this.tile,
    required this.flowing,
    required this.hinted,
    required this.shaking,
    required this.pulse,
    required this.spin,
  });

  final ClockTile tile;
  final bool flowing;
  final bool hinted;
  final bool shaking;
  final Animation<double> pulse;
  final Animation<double> spin;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([pulse, spin]),
      builder: (_, __) {
        final shakeX =
            shaking ? sin(pulse.value * pi * 6) * 4 : 0.0;
        return Transform.translate(
          offset: Offset(shakeX, 0),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: hinted
                    ? const [Color(0xFFFFE9A8), Color(0xFFD99A2B)]
                    : flowing
                        ? const [Color(0xFF8A5A24), Color(0xFF5E3A14)]
                        : const [Color(0xFF6E4520), Color(0xFF452A10)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hinted
                    ? _gold
                    : flowing
                        ? _gold.withOpacity(0.85)
                        : _bronze.withOpacity(0.75),
                width: hinted || flowing ? 2.2 : 1.3,
              ),
              boxShadow: [
                if (flowing || hinted)
                  BoxShadow(
                      color: _gold.withOpacity(
                          0.35 + pulse.value * 0.3),
                      blurRadius: 13),
                const BoxShadow(color: Colors.black45, blurRadius: 4),
              ],
            ),
            child: AnimatedRotation(
              turns: tile.rotation / 4,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              child: CustomPaint(
                painter: _TilePainter(
                  type: tile.type,
                  flowing: flowing,
                  locked: tile.locked,
                  glow: pulse.value,
                  gearAngle: spin.value * 2 * pi,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TilePainter extends CustomPainter {
  _TilePainter({
    required this.type,
    required this.flowing,
    required this.locked,
    required this.glow,
    required this.gearAngle,
  });

  final TileType type;
  final bool flowing;
  final bool locked;
  final double glow;
  final double gearAngle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = min(size.width, size.height) / 2;

    // Faint gear behind the channel, slowly turning.
    _BackdropPainter._drawGear(
      canvas,
      center,
      r * 0.72,
      gearAngle * (flowing ? 1 : 0.25),
      Paint()..color = _bronzeLight.withOpacity(flowing ? 0.34 : 0.18),
    );

    // Channel pipes to each open side (base rotation; the widget
    // rotates the whole tile).
    final dirs = baseConnections(type);
    Offset edge(int dir) => switch (dir) {
          0 => Offset(center.dx, 0),
          1 => Offset(size.width, center.dy),
          2 => Offset(center.dx, size.height),
          _ => Offset(0, center.dy),
        };
    final pipeOuter = Paint()
      ..color = _bronzeDeep
      ..strokeWidth = r * 0.52
      ..strokeCap = StrokeCap.round;
    final pipeInner = Paint()
      ..color = flowing ? _gold : const Color(0xFF3A2410)
      ..strokeWidth = r * 0.34
      ..strokeCap = StrokeCap.round;
    for (final dir in dirs) {
      canvas.drawLine(center, edge(dir), pipeOuter);
    }
    for (final dir in dirs) {
      canvas.drawLine(center, edge(dir), pipeInner);
    }
    // Glossy highlight along the flow.
    if (flowing) {
      final shine = Paint()
        ..color = Colors.white.withOpacity(0.35 + glow * 0.3)
        ..strokeWidth = r * 0.12
        ..strokeCap = StrokeCap.round;
      for (final dir in dirs) {
        canvas.drawLine(center, edge(dir), shine);
      }
    }
    // Centre hub.
    canvas.drawCircle(
      center,
      r * 0.30,
      Paint()
        ..shader = RadialGradient(colors: [
          flowing ? _gold : _bronzeLight,
          _bronzeDeep,
        ]).createShader(Rect.fromCircle(center: center, radius: r * 0.30)),
    );
    canvas.drawCircle(center, r * 0.30,
        Paint()..style = PaintingStyle.stroke..color = _bronzeDeep..strokeWidth = 2);
    canvas.drawCircle(center, r * 0.11, Paint()..color = _burgundyDeep);

    // Corner rivets; locked tiles get a big centre rivet cross.
    final rivet = Paint()..color = _bronzeLight.withOpacity(0.9);
    for (final p in [
      Offset(r * 0.22, r * 0.22),
      Offset(size.width - r * 0.22, r * 0.22),
      Offset(r * 0.22, size.height - r * 0.22),
      Offset(size.width - r * 0.22, size.height - r * 0.22),
    ]) {
      canvas.drawCircle(p, r * 0.07, rivet);
    }
    if (locked) {
      final cross = Paint()
        ..color = _parchment
        ..strokeWidth = r * 0.10
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(center + Offset(-r * 0.16, -r * 0.16),
          center + Offset(r * 0.16, r * 0.16), cross);
      canvas.drawLine(center + Offset(r * 0.16, -r * 0.16),
          center + Offset(-r * 0.16, r * 0.16), cross);
    }
  }

  @override
  bool shouldRepaint(_TilePainter old) =>
      old.type != type ||
      old.flowing != flowing ||
      old.locked != locked ||
      old.glow != glow ||
      old.gearAngle != gearAngle;
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.at, this.t);
  final List<(Offset, Color)> at;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(3);
    for (final (origin, color) in at) {
      for (var i = 0; i < 14; i++) {
        final angle = rng.nextDouble() * 2 * pi;
        final dist = (18 + rng.nextDouble() * 46) * t;
        final pos = origin + Offset(cos(angle) * dist, sin(angle) * dist);
        canvas.drawCircle(
          pos,
          3.4 * (1 - t) + 0.8,
          Paint()..color = color.withOpacity(1 - t),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.at != at;
}
