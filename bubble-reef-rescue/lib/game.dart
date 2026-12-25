// Bubble Reef Rescue — premium aqua / peach / lavender lagoon game.
// Splash -> Home -> How to Play -> Game -> Win/Lose, More Games
// (50 logo+name boxes, remote Firestore list + bundled fallback),
// rewarded TEST power-ups (Bomb, Rainbow, +5 Moves, Hint), banner
// fixed at the bottom, interstitial every 10 levels, separate
// Music/Sound toggles, background-e gele music+sfx+timer pause.
// App-er vitore dashboard nai — dashboard owner-only alada.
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
import 'reef.dart';

/// Bubble colours: (highlight, base, deep, symbol) — glossy lagoon
/// palette with a small symbol per colour so colour-blind players
/// can still tell clusters apart.
const _palette = <(Color, Color, Color, IconData)>[
  (Color(0xFFBFF3FF), Color(0xFF2EC5E8), Color(0xFF0E7FB8), Icons.water_drop),
  (Color(0xFFFFE3D3), Color(0xFFFF9E7A), Color(0xFFE85D3D), Icons.favorite),
  (Color(0xFFE9E2FF), Color(0xFFB79CFF), Color(0xFF7B5BD6), Icons.star),
  (Color(0xFFFFF6C9), Color(0xFFFFD94D), Color(0xFFF0A202), Icons.wb_sunny),
  (Color(0xFFD9FFE9), Color(0xFF4FE3A5), Color(0xFF0E9E6A), Icons.eco),
  (Color(0xFFFFDFF2), Color(0xFFFF8FC7), Color(0xFFE7549B), Icons.music_note),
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

  /// Resume after background only when the Music toggle is on.
  Future<void> resume() async {
    if (musicOn && _started) {
      try {
        await music.play();
      } catch (_) {}
    }
  }
}

enum _Screen { splash, home, howTo, game, win, lose, moreGames }

enum _Armed { none, bomb, rainbow }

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
  ReefBoard? _board;
  int _boardEpoch = 0;
  final Set<int> _popping = {};
  final Set<int> _hinted = {};
  int? _shakeId;
  _Armed _armed = _Armed.none;
  bool _busy = false;
  int _score = 0;
  int _combo = 0;
  int _moves = 0;
  int _movesTotal = 1;
  int _freed = 0;
  int _target = 1;
  int _seconds = 0;
  int _totalSeconds = 1;
  Timer? _timer;
  bool _paused = false;
  bool _adBusy = false;
  bool _secondChanceUsed = false;
  List<MoreGame> _moreGames = kMoreGames;
  final List<_Popup> _popups = [];
  int _popupSeq = 0;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);
  late final AnimationController _drift =
      AnimationController(vsync: this, duration: const Duration(seconds: 11))
        ..repeat();
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 620));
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
        {'score': _best, 'level': _level, 'game': 'Bubble Reef Rescue'});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      // Background-e gele music + sfx + timer sob pause.
      _audio.pauseAll();
      if (_screen == _Screen.game) _paused = true;
    } else if (state == AppLifecycleState.resumed) {
      _audio.resume(); // music only if its toggle is on
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _pulse.dispose();
    _drift.dispose();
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
      _boardEpoch++;
      _popping.clear();
      _hinted.clear();
      _popups.clear();
      _armed = _Armed.none;
      _busy = false;
      _score = 0;
      _combo = 0;
      _moves = spec.moves;
      _movesTotal = spec.moves;
      _freed = 0;
      _target = spec.target;
      _seconds = spec.seconds;
      _totalSeconds = spec.seconds;
      _paused = false;
      _secondChanceUsed = false;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
    _audio.startMusic();
    _audio.play('splash');
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
      setState(() => _seconds--);
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh!');
    });
  }

  void _tapBubble(Bubble b, Offset center) {
    final board = _board!;
    if (_paused || _adBusy || _busy) return;
    _hinted.clear();
    if (_armed == _Armed.bomb) {
      _armed = _Armed.none;
      _popBubbles(board.bombArea(b), center, consumeMove: false, sound: 'bomb');
      return;
    }
    if (_armed == _Armed.rainbow) {
      _armed = _Armed.none;
      _popBubbles(board.allOfColor(b.color), center,
          consumeMove: false, sound: 'rainbow');
      return;
    }
    final cluster = board.clusterOf(b);
    if (cluster.length < kMinCluster) {
      _audio.play('wrong');
      setState(() {
        _combo = 0;
        _shakeId = b.id;
      });
      _toast('3+ same colour bubble ekshathe lagbe!');
      Future.delayed(const Duration(milliseconds: 420),
          () => mounted ? setState(() => _shakeId = null) : null);
      return;
    }
    _popBubbles(cluster, center, consumeMove: true, sound: 'pop');
  }

  /// Pop animation first; score, gravity, refill and the win/lose
  /// check all land after it, so the player sees cause and effect.
  void _popBubbles(List<Bubble> popped, Offset center,
      {required bool consumeMove, required String sound}) {
    if (popped.isEmpty) return;
    _busy = true;
    _audio.play(sound);
    final combo = min(_combo + 1, 5);
    final points = clusterScore(popped.length, combo);
    final color = _palette[popped.first.color % _palette.length].$2;
    setState(() {
      _combo = combo;
      if (consumeMove) _moves--;
      _popping.addAll(popped.map((b) => b.id));
      _burstAt = [(center, color)];
    });
    _burst.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final freedNow = _board!.popAndRefill(popped);
      setState(() {
        _popping.clear();
        _busy = false;
        _freed += freedNow;
        _score += points; // score pop animation-er pore
        _popups.add(_Popup(_popupSeq++, '+$points', center, Colors.white));
        if (freedNow > 0) {
          _popups.add(_Popup(_popupSeq++, 'Rescued x$freedNow!',
              center + const Offset(0, -34), const Color(0xFFFFE3A3)));
        }
      });
      if (freedNow > 0) _audio.play('rescue');
      final popupIds = _popups.map((p) => p.id).toList();
      Future.delayed(const Duration(milliseconds: 950), () {
        if (mounted) {
          setState(() => _popups.removeWhere((p) => popupIds.contains(p.id)));
        }
      });
      if (_freed >= _target) {
        _win();
      } else if (_moves <= 0) {
        _lose('Move sesh!');
      }
    });
  }

  void _win() {
    _timer?.cancel();
    _audio.play('win');
    final reward = 50 + _moves * 5 + (_seconds > 0 ? _seconds : 0);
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
        {'score': _best, 'level': _level, 'game': 'Bubble Reef Rescue'});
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
        {'score': _best, 'level': _level, 'game': 'Bubble Reef Rescue'});
  }

  void _nextLevel() {
    final next = _level + 1;
    Backend.instance.log('level_up', {'level': next});
    if (next % 10 == 0) {
      // Interstitial every 10 levels.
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
            Color(0xFF5B5BD6),
            Color(0xFF1D9DB8),
            Color(0xFF3ED6C5),
            Color(0xFFFFC9A3),
          ],
          stops: [0, 0.4, 0.74, 1],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(
            child: CustomPaint(painter: _LagoonPainter(_pulse, _drift))),
        child,
      ]),
    );
  }

  Widget _pill(IconData icon, String text, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF073B4C).withOpacity(0.42),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withOpacity(0.4)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: color ?? const Color(0xFFFFE3A3)),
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
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withOpacity(0.6), width: 1.4),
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
              color: Colors.white.withOpacity(0.28),
              border: Border.all(color: Colors.white.withOpacity(0.65)),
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
                        color: Colors.white.withOpacity(0.92),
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
          color: Colors.white.withOpacity(on ? 0.96 : 0.5),
          borderRadius: BorderRadius.circular(99),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.22),
                blurRadius: 8,
                offset: const Offset(0, 3)),
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              size: 19, color: on ? const Color(0xFF0E7FB8) : Colors.black54),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: on ? const Color(0xFF073B4C) : Colors.black54)),
          const SizedBox(width: 6),
          Icon(on ? Icons.check_circle : Icons.cancel,
              size: 16, color: on ? const Color(0xFF0E9E6A) : Colors.black45),
        ]),
      ),
    );
  }

  Widget _toggles() {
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
      _Screen.howTo => _howTo(),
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
                CircularProgressIndicator(color: Color(0xFF7DF9FF)),
                SizedBox(height: 14),
                Text('Test ad load hocche...',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
      // Banner fixed at the bottom in its own reserved space — it
      // never overlaps or blocks bubble taps.
      bottomNavigationBar: const BannerAdBox(),
    );
  }

  Widget _logo(double size) {
    return ScaleTransition(
      scale: Tween(begin: 0.96, end: 1.04)
          .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.2),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFF7DF9FF).withOpacity(0.65),
                blurRadius: 38,
                spreadRadius: 3),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.2),
          child: Image.asset('assets/logo.png', width: size, height: size),
        ),
      ),
    );
  }

  Widget _title(double size) {
    return Column(children: [
      Text('BUBBLE REEF',
          style: TextStyle(
              color: Colors.white,
              fontSize: size,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
              shadows: const [Shadow(color: Colors.black45, blurRadius: 9)])),
      Text('R E S C U E',
          style: TextStyle(
              color: const Color(0xFFFFE3A3),
              fontSize: size * 0.52,
              fontWeight: FontWeight.w900,
              letterSpacing: 6,
              shadows: const [Shadow(color: Colors.black38, blurRadius: 7)])),
    ]);
  }

  Widget _splash() {
    return GestureDetector(
      onTap: () {
        setState(() => _screen = _Screen.home);
        _audio.startMusic();
      },
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _logo(196),
          const SizedBox(height: 24),
          _title(36),
          const SizedBox(height: 8),
          const Text('POP • RESCUE • LAGOON',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3)),
          const SizedBox(height: 26),
          const SizedBox(
            width: 150,
            child: LinearProgressIndicator(
              minHeight: 6,
              backgroundColor: Colors.white24,
              valueColor: AlwaysStoppedAnimation(Color(0xFF7DF9FF)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _home() {
    final spec = specForLevel(_level);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill(Icons.emoji_events, 'Best: $_best'),
          _pill(Icons.monetization_on, '$_coins'),
        ]),
        const SizedBox(height: 6),
        _logo(128),
        const SizedBox(height: 8),
        _title(31),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.95),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(0.22),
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
                    colors: [Color(0xFF3ED6C5), Color(0xFF0E7FB8)]),
              ),
              child:
                  const Icon(Icons.bubble_chart, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  'Level $_level  •  ${spec.target} sea friend rescue korun',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF073B4C),
                      fontSize: 15)),
            ),
            GestureDetector(
              onTap: _levelSelect,
              child: const Icon(Icons.grid_view, color: Color(0xFF0E7FB8)),
            ),
          ]),
        ),
        const SizedBox(height: 13),
        _bigButton(
            'PLAY',
            Icons.play_arrow,
            const [Color(0xFFFFB703), Color(0xFFFF7A59)],
            () => _startLevel(_level),
            sub: 'Level $_level theke shuru korun'),
        const SizedBox(height: 11),
        _bigButton(
            'How to Play',
            Icons.help_outline,
            const [Color(0xFFB79CFF), Color(0xFF7B5BD6)],
            () => setState(() => _screen = _Screen.howTo),
            sub: 'Bubble pop kore friend bachan'),
        const SizedBox(height: 11),
        _bigButton('More Games', Icons.sports_esports,
            const [Color(0xFF3ED6C5), Color(0xFF0E7FB8)], () {
          setState(() => _screen = _Screen.moreGames);
          MoreGamesService.instance.refresh().then((g) {
            if (mounted) setState(() => _moreGames = g);
          });
        }, sub: 'Amader baki game gulo dekhen'),
        const Spacer(),
        _toggles(),
        const SizedBox(height: 8),
        Text('AdMob TEST ads — ekhon income hobe na',
            style: TextStyle(
                color: Colors.white.withOpacity(0.85),
                fontSize: 11.5,
                fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _howTo() {
    Widget step(IconData icon, List<Color> colors, String title, String body) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.95),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 10,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: colors),
            ),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 13),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Color(0xFF073B4C))),
              const SizedBox(height: 3),
              Text(body,
                  style: const TextStyle(
                      color: Color(0xFF33565F),
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5)),
            ]),
          ),
        ]),
      );
    }

    return Padding(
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
        // Demo row: three glossy bubbles with trapped friends.
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++) ...[
            SizedBox(
              width: 64,
              height: 64,
              child: _bubbleFace(Bubble(9000 + i, i, 0, i, friend: i), 64),
            ),
            if (i < 2) const SizedBox(width: 10),
          ],
        ]),
        const SizedBox(height: 14),
        step(
            Icons.touch_app,
            const [Color(0xFF2EC5E8), Color(0xFF0E7FB8)],
            '1. Bubble cluster tap korun',
            'Ekshathe lege thaka 3+ same colour bubble tap korlei pop hobe. Boro cluster = beshi score, combo x5 porjonto!'),
        const SizedBox(height: 11),
        step(
            Icons.set_meal,
            const [Color(0xFFFF9E7A), Color(0xFFE85D3D)],
            '2. Sea friend rescue korun',
            'Bubble-er vitore atke thaka fish, turtle ar starfish ke pop kore mukto korun. Target puron holei level win.'),
        const SizedBox(height: 11),
        step(
            Icons.timer,
            const [Color(0xFFB79CFF), Color(0xFF7B5BD6)],
            '3. Move ar time kheyal rakhun',
            'Move ba time sesh howar age target puron korun. Level barle colour ar target barbe.'),
        const SizedBox(height: 11),
        step(
            Icons.auto_awesome,
            const [Color(0xFFFFD94D), Color(0xFFF0A202)],
            '4. Power-up (TEST ad)',
            'Bomb, Rainbow, +5 Moves ar Hint — test ad dekhe free power-up nin.'),
        const Spacer(),
        _bigButton(
            'PLAY',
            Icons.play_arrow,
            const [Color(0xFFFFB703), Color(0xFFFF7A59)],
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
                              ? const [Color(0xFF3ED6C5), Color(0xFF0E7FB8)]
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(children: [
        Row(children: [
          IconButton(
            onPressed: () => setState(() {
              _timer?.cancel();
              _armed = _Armed.none;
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
          IconButton(
            onPressed: () => setState(() => _paused = !_paused),
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                color: Colors.white),
          ),
        ]),
        Row(children: [
          _pill(Icons.touch_app, '$_moves moves',
              color: _moves <= 3
                  ? const Color(0xFFFF8A8A)
                  : const Color(0xFF7DF9FF)),
          const SizedBox(width: 8),
          _pill(Icons.set_meal, '$_freed/$_target rescued',
              color: const Color(0xFFFFC9A3)),
          if (_combo > 1) ...[
            const SizedBox(width: 8),
            _pill(Icons.local_fire_department, 'x$_combo',
                color: const Color(0xFFFF9E4D)),
          ],
        ]),
        const SizedBox(height: 7),
        Row(children: [
          Icon(Icons.timer,
              size: 18,
              color: _seconds <= 10
                  ? const Color(0xFFFF5D5D)
                  : const Color(0xFF7DF9FF)),
          const SizedBox(width: 4),
          Text('${_seconds}s',
              style: TextStyle(
                  color:
                      _seconds <= 10 ? const Color(0xFFFF8A8A) : Colors.white,
                  fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (_seconds / _totalSeconds).clamp(0, 1),
                minHeight: 9,
                backgroundColor: Colors.black.withOpacity(0.35),
                valueColor: AlwaysStoppedAnimation(_seconds <= 10
                    ? const Color(0xFFFF5D5D)
                    : const Color(0xFF2EE6A8)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Target progress.
          SizedBox(
            width: 84,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (_freed / _target).clamp(0, 1),
                minHeight: 9,
                backgroundColor: Colors.black.withOpacity(0.35),
                valueColor: const AlwaysStoppedAnimation(Color(0xFFFFB703)),
              ),
            ),
          ),
        ]),
        if (_armed != _Armed.none) ...[
          const SizedBox(height: 7),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [Color(0xFFFF5D8F), Color(0xFFC9184A)]),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withOpacity(0.6)),
            ),
            child: Row(children: [
              Icon(
                  _armed == _Armed.bomb
                      ? Icons.bubble_chart
                      : Icons.auto_awesome,
                  color: Colors.white,
                  size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    _armed == _Armed.bomb
                        ? 'Bomb ready — ekta bubble tap korun!'
                        : 'Rainbow ready — ekta colour tap korun!',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900)),
              ),
              GestureDetector(
                onTap: () => setState(() => _armed = _Armed.none),
                child: const Icon(Icons.close, color: Colors.white),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 8),
        Expanded(child: _boardWidget()),
        const SizedBox(height: 8),
        Row(children: [
          _power(Icons.bubble_chart, 'Bomb', _armed == _Armed.bomb, () {
            _rewarded(() {
              _audio.play('golden');
              setState(() => _armed = _Armed.bomb);
              _toast('Bomb ready — ekta bubble tap korun!');
            });
          }),
          _power(Icons.auto_awesome, 'Rainbow', _armed == _Armed.rainbow, () {
            _rewarded(() {
              _audio.play('rainbow');
              setState(() => _armed = _Armed.rainbow);
              _toast('Rainbow ready — ekta colour tap korun!');
            });
          }),
          _power(Icons.touch_app, '+5 Moves', false, () {
            _rewarded(() {
              _audio.play('golden');
              setState(() {
                _moves += 5;
                _movesTotal += 5;
              });
              _toast('+5 moves peyechen!');
            });
          }),
          _power(Icons.lightbulb, 'Hint', false, () {
            _rewarded(() {
              final cluster = _board!.bestCluster();
              if (cluster == null) {
                _toast('Cluster nai — board reshuffle hocche');
                setState(() => _board!.ensurePlayable());
              } else {
                _audio.play('hint');
                setState(() => _hinted.addAll(cluster.map((b) => b.id)));
              }
            });
          }),
        ]),
      ]),
    );
  }

  Widget _power(IconData icon, String label, bool active, VoidCallback tap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xFFC9184A).withOpacity(0.85)
                  : const Color(0xFF073B4C).withOpacity(0.5),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: const Color(0xFFFFE3A3).withOpacity(0.8)),
            ),
            child: Column(children: [
              Icon(icon, color: const Color(0xFFFFE3A3), size: 22),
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

  Widget _boardWidget() {
    final board = _board!;
    return LayoutBuilder(builder: (context, box) {
      final cell = min(box.maxWidth / kCols, box.maxHeight / kRows);
      final boardW = cell * kCols;
      final boardH = cell * kRows;
      final originX = (box.maxWidth - boardW) / 2;
      final originY = (box.maxHeight - boardH) / 2;
      return Stack(children: [
        Positioned(
          left: originX - 7,
          top: originY - 7,
          width: boardW + 14,
          height: boardH + 14,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF073B4C).withOpacity(0.34),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: Colors.white.withOpacity(0.45)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.25),
                    blurRadius: 18,
                    offset: const Offset(0, 8)),
              ],
            ),
          ),
        ),
        for (final b in board.bubbles)
          AnimatedPositioned(
            key: ValueKey('bubble-${b.id}'),
            duration: const Duration(milliseconds: 460),
            curve: Curves.easeOutCubic,
            left: originX + b.col * cell,
            top: originY + b.row * cell,
            width: cell,
            height: cell,
            child: _bubbleWidget(
                b,
                cell,
                Offset(originX + (b.col + 0.5) * cell,
                    originY + (b.row + 0.5) * cell)),
          ),
        // Pop burst particles.
        if (_burstAt.isNotEmpty)
          AnimatedBuilder(
            animation: _burst,
            builder: (_, __) {
              final v = _burst.value;
              if (v == 0 || v == 1) return const SizedBox.shrink();
              return Stack(children: [
                for (final (c, color) in _burstAt)
                  for (var i = 0; i < 14; i++)
                    Positioned(
                      left: c.dx + cos(i * 0.449) * (18 + 52 * v) - 4,
                      top: c.dy + sin(i * 0.449) * (18 + 52 * v) - 4,
                      child: Opacity(
                        opacity: 1 - v,
                        child: Container(
                          width: i.isEven ? 9 : 6,
                          height: i.isEven ? 9 : 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i % 3 == 0 ? Colors.white : color,
                            border: Border.all(
                                color: Colors.white.withOpacity(0.7)),
                          ),
                        ),
                      ),
                    ),
              ]);
            },
          ),
        // Floating score / rescue popups.
        for (final p in _popups)
          TweenAnimationBuilder<double>(
            key: ValueKey('popup-${p.id}'),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 920),
            curve: Curves.easeOut,
            builder: (_, v, __) => Positioned(
              left: p.at.dx - 60,
              top: p.at.dy - 18 - 46 * v,
              width: 120,
              child: Opacity(
                opacity: 1 - v * v,
                child: Text(p.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: p.color,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 6)
                        ])),
              ),
            ),
          ),
        if (_paused)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF073B4C).withOpacity(0.62),
                borderRadius: BorderRadius.circular(26),
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.pause_circle_filled,
                        size: 64, color: Color(0xFF7DF9FF)),
                    const SizedBox(height: 8),
                    const Text('PAUSED',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2)),
                    const SizedBox(height: 16),
                    _bigButton(
                        'Resume',
                        Icons.play_arrow,
                        const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)],
                        () => setState(() => _paused = false)),
                    const SizedBox(height: 11),
                    _bigButton('Home', Icons.home,
                        const [Color(0xFFB79CFF), Color(0xFF7B5BD6)], () {
                      setState(() {
                        _timer?.cancel();
                        _paused = false;
                        _screen = _Screen.home;
                      });
                    }),
                    const SizedBox(height: 16),
                    _toggles(),
                  ]),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _bubbleWidget(Bubble b, double cell, Offset center) {
    final popping = _popping.contains(b.id);
    final hinted = _hinted.contains(b.id);
    // Staggered entrance per board, then gentle idle bobbing.
    final start = ((b.row + b.col) / (kRows + kCols)) * 0.55;
    return GestureDetector(
      onTap: () => _tapBubble(b, center),
      child: TweenAnimationBuilder<double>(
        key: ValueKey('enter-$_boardEpoch-${b.id}'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 820),
        curve: Interval(start, 1, curve: Curves.easeOutBack),
        builder: (_, enter, child) => AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) {
            final bob = sin(_pulse.value * pi * 2 + b.id * 0.9) * 1.6;
            return Transform.translate(
              offset: Offset(_shakeId == b.id ? 4 : 0, bob),
              child: Transform.scale(
                scale: enter.clamp(0, 1.15),
                child: child,
              ),
            );
          },
        ),
        child: AnimatedScale(
          scale: popping ? 1.32 : (hinted ? 1.1 : 1),
          duration: const Duration(milliseconds: 230),
          curve: Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: popping ? 0 : 1,
            duration: const Duration(milliseconds: 340),
            child: Padding(
              padding: EdgeInsets.all(cell * 0.045),
              child: _bubbleFace(b, cell, hinted: hinted),
            ),
          ),
        ),
      ),
    );
  }

  /// One glossy bubble: radial highlight, rim light, colour symbol,
  /// and a drawn sea friend when one is trapped inside.
  Widget _bubbleFace(Bubble b, double size, {bool hinted = false}) {
    final (light, base, deep, symbol) = _palette[b.color % _palette.length];
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.45, -0.5),
          radius: 1.05,
          colors: [light, base, deep],
          stops: const [0, 0.55, 1],
        ),
        border: Border.all(
          color: hinted ? const Color(0xFFFF5D8F) : Colors.white,
          width: hinted ? 3.2 : 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: (hinted ? const Color(0xFFFF5D8F) : deep)
                .withOpacity(hinted ? 0.85 : 0.5),
            blurRadius: hinted ? 16 : 7,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(children: [
        // Glossy highlight.
        Positioned(
          left: size * 0.16,
          top: size * 0.1,
          child: Transform.rotate(
            angle: -0.6,
            child: Container(
              width: size * 0.34,
              height: size * 0.17,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                color: Colors.white.withOpacity(0.75),
              ),
            ),
          ),
        ),
        // Small secondary sparkle.
        Positioned(
          right: size * 0.18,
          bottom: size * 0.16,
          child: Container(
            width: size * 0.09,
            height: size * 0.09,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.55),
            ),
          ),
        ),
        Center(
          child: b.hasFriend
              ? SizedBox(
                  width: size * 0.68,
                  height: size * 0.68,
                  child: CustomPaint(painter: _FriendPainter(b.friend)),
                )
              : Icon(symbol,
                  size: size * 0.36, color: Colors.white.withOpacity(0.6)),
        ),
      ]),
    );
  }

  Widget _end(bool won) {
    final stars = !won
        ? 0
        : (_moves >= _movesTotal * 0.4
            ? 3
            : _moves >= _movesTotal * 0.15
                ? 2
                : 1);
    return Padding(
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
        Text(won ? 'REEF RESCUED!' : 'FRIEND RA ATKE GELO',
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text('$_freed/$_target sea friend mukto hoyeche',
            style: TextStyle(
                color: Colors.white.withOpacity(0.92),
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++)
            Icon(Icons.star,
                size: 44,
                color: i < stars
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
              const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)], _nextLevel,
              sub: 'Level ${_level + 1} — aro kothin hobe!'),
        if (!won && !_secondChanceUsed) ...[
          _bigButton('Second Chance', Icons.favorite,
              const [Color(0xFFFF5D8F), Color(0xFFC9184A)], () {
            _rewarded(() {
              setState(() {
                _secondChanceUsed = true;
                _moves += 5;
                _movesTotal += 5;
                _seconds = max(_seconds, 30);
                _totalSeconds = max(_totalSeconds, _seconds);
                _paused = false;
                _screen = _Screen.game;
              });
              _startTimer();
            });
          }, sub: 'Test ad dekhe +5 moves, +30s (ekbar-i)'),
          const SizedBox(height: 11),
        ],
        const SizedBox(height: 11),
        _bigButton(
            'Replay',
            Icons.replay,
            const [Color(0xFFFFB703), Color(0xFFFF7A59)],
            () => _startLevel(_level)),
        const SizedBox(height: 11),
        _bigButton(
            'Home',
            Icons.home,
            const [Color(0xFFB79CFF), Color(0xFF7B5BD6)],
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
                    color: Colors.white.withOpacity(0.96),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.22),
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
                            color: Color(0xFF073B4C))),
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

/// Drawn sea friends (no emoji): fish, turtle, starfish.
class _FriendPainter extends CustomPainter {
  _FriendPainter(this.kind);
  final int kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = Offset(w / 2, h / 2);
    if (kind == kFriendFish) {
      final body = Paint()..color = const Color(0xFFFF8A3D);
      final fin = Paint()..color = const Color(0xFFE85D3D);
      // Tail.
      final tail = Path()
        ..moveTo(c.dx - w * 0.18, c.dy)
        ..lineTo(c.dx - w * 0.46, c.dy - h * 0.3)
        ..lineTo(c.dx - w * 0.46, c.dy + h * 0.3)
        ..close();
      canvas.drawPath(tail, fin);
      // Body.
      canvas.drawOval(
          Rect.fromCenter(center: c, width: w * 0.72, height: h * 0.52), body);
      // Stripe + fin.
      canvas.drawArc(
          Rect.fromCenter(
              center: Offset(c.dx - w * 0.02, c.dy),
              width: w * 0.34,
              height: h * 0.5),
          -1.2,
          2.4,
          false,
          Paint()
            ..color = Colors.white.withOpacity(0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.07);
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(c.dx - w * 0.05, c.dy + h * 0.08),
              width: w * 0.24,
              height: h * 0.18),
          fin);
      // Eye + smile.
      canvas.drawCircle(Offset(c.dx + w * 0.2, c.dy - h * 0.08), w * 0.055,
          Paint()..color = const Color(0xFF073B4C));
      canvas.drawCircle(Offset(c.dx + w * 0.22, c.dy - h * 0.1), w * 0.02,
          Paint()..color = Colors.white);
      canvas.drawArc(
          Rect.fromCenter(
              center: Offset(c.dx + w * 0.24, c.dy + h * 0.04),
              width: w * 0.18,
              height: h * 0.16),
          0.3,
          1.6,
          false,
          Paint()
            ..color = const Color(0xFF073B4C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.035);
    } else if (kind == kFriendTurtle) {
      final skin = Paint()..color = const Color(0xFF7BD88A);
      final shell = Paint()..color = const Color(0xFF1E9E6A);
      // Flippers.
      for (final s in const [-1, 1]) {
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(c.dx + s * w * 0.34, c.dy + h * 0.26),
                width: w * 0.26,
                height: h * 0.16),
            skin);
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(c.dx + s * w * 0.38, c.dy - h * 0.12),
                width: w * 0.22,
                height: h * 0.14),
            skin);
      }
      // Head.
      canvas.drawCircle(Offset(c.dx, c.dy - h * 0.36), w * 0.15, skin);
      for (final s in const [-1, 1]) {
        canvas.drawCircle(Offset(c.dx + s * w * 0.06, c.dy - h * 0.39),
            w * 0.028, Paint()..color = const Color(0xFF073B4C));
      }
      // Shell with pattern.
      canvas.drawOval(
          Rect.fromCenter(center: c, width: w * 0.68, height: h * 0.66), shell);
      canvas.drawOval(
          Rect.fromCenter(center: c, width: w * 0.44, height: h * 0.42),
          Paint()..color = const Color(0xFFBFF0C9));
      canvas.drawCircle(c, w * 0.09, shell);
      for (var i = 0; i < 6; i++) {
        final a = i * pi / 3;
        canvas.drawCircle(
            c + Offset(cos(a) * w * 0.24, sin(a) * h * 0.23),
            w * 0.045,
            Paint()..color = const Color(0xFF1E9E6A).withOpacity(0.65));
      }
    } else {
      // Starfish.
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final a = -pi / 2 + i * pi / 5;
        final r = i.isEven ? w * 0.48 : w * 0.22;
        final p = c + Offset(cos(a) * r, sin(a) * r);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = const Color(0xFFFFB703));
      canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFFF0A202)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.04);
      for (var i = 0; i < 5; i++) {
        final a = -pi / 2 + i * 2 * pi / 5;
        canvas.drawCircle(c + Offset(cos(a) * w * 0.3, sin(a) * w * 0.3),
            w * 0.04, Paint()..color = Colors.white.withOpacity(0.85));
      }
      for (final s in const [-1, 1]) {
        canvas.drawCircle(Offset(c.dx + s * w * 0.08, c.dy - h * 0.04),
            w * 0.035, Paint()..color = const Color(0xFF073B4C));
      }
      canvas.drawArc(
          Rect.fromCenter(
              center: Offset(c.dx, c.dy + h * 0.03),
              width: w * 0.2,
              height: h * 0.16),
          0.3,
          2.5,
          false,
          Paint()
            ..color = const Color(0xFF073B4C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.035);
    }
  }

  @override
  bool shouldRepaint(covariant _FriendPainter old) => old.kind != kind;
}

/// Lagoon backdrop: sun rays through water, floating bubbles,
/// coral + swaying seaweed over a peach sand floor.
class _LagoonPainter extends CustomPainter {
  _LagoonPainter(this.pulse, this.drift) : super(repaint: drift);
  final Animation<double> pulse;
  final Animation<double> drift;

  @override
  void paint(Canvas canvas, Size size) {
    // Light rays.
    final ray = Paint()..color = Colors.white.withOpacity(0.1);
    for (var i = 0; i < 4; i++) {
      final x = size.width * (0.12 + i * 0.24);
      final sway = sin(pulse.value * pi + i) * 14;
      final path = Path()
        ..moveTo(x, 0)
        ..lineTo(x + size.width * 0.09, 0)
        ..lineTo(x + size.width * 0.2 + sway, size.height * 0.72)
        ..lineTo(x + size.width * 0.05 + sway, size.height * 0.72)
        ..close();
      canvas.drawPath(path, ray);
    }
    // Floating bubbles rising.
    final rng = Random(11);
    for (var i = 0; i < 26; i++) {
      final seedX = rng.nextDouble();
      final seedY = rng.nextDouble();
      final r = 2.5 + rng.nextDouble() * 7;
      final progress = (drift.value + seedY) % 1.0;
      final x = seedX * size.width + sin(progress * pi * 4 + i) * 7;
      final y = size.height * (1.04 - progress * 1.1);
      canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..color = Colors.white.withOpacity(0.16)
            ..style = PaintingStyle.fill);
      canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..color = Colors.white.withOpacity(0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1);
      canvas.drawCircle(Offset(x - r * 0.35, y - r * 0.35), r * 0.22,
          Paint()..color = Colors.white.withOpacity(0.7));
    }
    // Sand floor.
    final sand = Paint()..color = const Color(0xFFFFD9B0).withOpacity(0.85);
    final sandPath = Path()
      ..moveTo(0, size.height * 0.94)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.895,
          size.width * 0.55, size.height * 0.945)
      ..quadraticBezierTo(
          size.width * 0.8, size.height * 0.985, size.width, size.height * 0.93)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(sandPath, sand);
    // Seaweed swaying.
    void seaweed(double x, double h, Color color) {
      final sway = sin(pulse.value * pi * 2 + x) * 10;
      final paint = Paint()
        ..color = color.withOpacity(0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(x, size.height)
        ..quadraticBezierTo(
            x + sway, size.height - h * 0.55, x - sway * 0.6, size.height - h);
      canvas.drawPath(path, paint);
    }

    seaweed(size.width * 0.05, size.height * 0.17, const Color(0xFF0E9E6A));
    seaweed(size.width * 0.11, size.height * 0.12, const Color(0xFF2EE6A8));
    seaweed(size.width * 0.92, size.height * 0.19, const Color(0xFF0E9E6A));
    seaweed(size.width * 0.97, size.height * 0.13, const Color(0xFF2EE6A8));
    // Coral branches.
    void coral(double x, double h, Color color) {
      final paint = Paint()
        ..color = color.withOpacity(0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round;
      final base = Offset(x, size.height * 0.995);
      canvas.drawLine(base, Offset(x, size.height - h), paint);
      canvas.drawLine(Offset(x, size.height - h * 0.55),
          Offset(x - h * 0.34, size.height - h * 0.92), paint);
      canvas.drawLine(Offset(x, size.height - h * 0.7),
          Offset(x + h * 0.3, size.height - h * 1.08), paint);
      canvas.drawLine(Offset(x - h * 0.34, size.height - h * 0.92),
          Offset(x - h * 0.44, size.height - h * 1.18), paint);
    }

    coral(size.width * 0.17, size.height * 0.075, const Color(0xFFFF8FA3));
    coral(size.width * 0.85, size.height * 0.09, const Color(0xFFFF7A59));
    coral(size.width * 0.78, size.height * 0.055, const Color(0xFFB79CFF));
  }

  @override
  bool shouldRepaint(covariant _LagoonPainter old) => true;
}
