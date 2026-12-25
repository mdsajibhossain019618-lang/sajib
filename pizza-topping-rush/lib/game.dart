// Pizza Topping Rush — premium tomato/basil/cream pizzeria.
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
import 'pizza.dart';

const _topColors = <Color>[
  Color(0xFFC1272D), Color(0xFFB08968), Color(0xFF2E9E4F),
  Color(0xFFD8B4E2), Color(0xFF3B3B3B), Color(0xFF1E7A34),
  Color(0xFFFFC93C), Color(0xFFE63946),
];
const _topIcons = <IconData>[
  Icons.circle, Icons.umbrella, Icons.eco, Icons.donut_large,
  Icons.circle_outlined, Icons.spa, Icons.grain, Icons.whatshot,
];

class _Audio {
  final music = AudioPlayer();
  final sfx = AudioPlayer();
  bool musicOn = true;
  bool soundOn = true;
  bool _started = false;
  Future<void> startMusic() async {
    if (_started) { if (musicOn) await music.play(); return; }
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
    try { await sfx.setAsset('assets/audio/$name.wav'); await sfx.play(); } catch (_) {}
  }
  Future<void> pauseAll() async {
    try { await music.pause(); await sfx.pause(); } catch (_) {}
  }
  Future<void> resume() async {
    if (musicOn && _started) { try { await music.play(); } catch (_) {} }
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
  int _level = 1, _unlocked = 1, _coins = 0, _best = 0;
  Order? _order;
  int _ordersDone = 0;
  final List<(int, Offset)> _placedDots = [];
  int _score = 0, _combo = 0, _hearts = 3;
  int _seconds = 0, _totalSeconds = 1;
  Timer? _timer;
  bool _paused = false, _adBusy = false, _secondChanceUsed = false;
  bool _baking = false;
  int? _hintTop;
  int? _shakeTop;
  List<MoreGame> _moreGames = kMoreGames;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));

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

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
      setState(() => _seconds--);
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh!');
    });
  }

  void _startLevel(int level) {
    final spec = specForLevel(level);
    setState(() {
      _level = level;
      _order = generateOrder(level, _rng);
      _ordersDone = 0;
      _placedDots.clear();
      _score = 0; _combo = 0; _hearts = 3;
      _seconds = spec.seconds; _totalSeconds = spec.seconds;
      _paused = false; _secondChanceUsed = false; _baking = false;
      _hintTop = null;
      _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
    _audio.startMusic();
  }

  Offset _dotPos() {
    final a = _rng.nextDouble() * 2 * pi;
    final r = sqrt(_rng.nextDouble()) * 0.36;
    return Offset(0.5 + cos(a) * r, 0.5 + sin(a) * r);
  }

  void _tapTopping(int t) {
    final order = _order!;
    if (_paused || _adBusy || _baking) return;
    _hintTop = null;
    if (order.wants(t)) {
      _audio.play('pop');
      setState(() {
        order.placed[t] = (order.placed[t] ?? 0) + 1;
        _placedDots.add((t, _dotPos()));
        _combo = min(_combo + 1, 5);
      });
      if (order.complete) _bake();
    } else {
      _audio.play('wrong');
      setState(() { _combo = 0; _hearts--; _shakeTop = t; });
      _toast('${kToppings[t].name} order-e nai!');
      Future.delayed(const Duration(milliseconds: 400),
          () => mounted ? setState(() => _shakeTop = null) : null);
      if (_hearts <= 0) _lose('Heart sesh!');
    }
  }

  void _bake() {
    setState(() => _baking = true);
    _audio.play('golden');
    _burst.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 750), () {
      if (!mounted) return;
      final spec = specForLevel(_level);
      setState(() {
        _ordersDone++;
        _score += 100 * max(1, _combo); // score bake animation-er pore
        _baking = false;
        _placedDots.clear();
        if (_ordersDone < spec.orders) {
          _order = generateOrder(_level, _rng);
        }
      });
      if (_ordersDone >= spec.orders) _win();
    });
  }

  void _win() {
    _timer?.cancel();
    _audio.play('win');
    final reward = 50 + _hearts * 10 + max<int>(0, _seconds);
    setState(() {
      _coins += reward;
      _best = max(_best, _score);
      _unlocked = max(_unlocked, _level + 1);
      _screen = _Screen.win;
    });
    _save();
    Backend.instance.log('game_end',
        {'level': _level, 'score': _score, 'result': 'win', 'coins': _coins});
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Pizza Topping Rush'});
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    _audio.play('lose');
    setState(() { _best = max(_best, _score); _screen = _Screen.lose; });
    _save();
    Backend.instance.log('game_end',
        {'level': _level, 'score': _score, 'result': 'lose', 'reason': why});
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Pizza Topping Rush'});
  }

  void _nextLevel() {
    final next = _level + 1;
    Backend.instance.log('level_up', {'level': next});
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() { if (mounted) _startLevel(next); });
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
          colors: [Color(0xFF4A0E0E), Color(0xFF8C1D18), Color(0xFFD64533), Color(0xFFF6C177)],
          stops: [0, 0.4, 0.75, 1],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _PizzeriaPainter(_pulse))),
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
        Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, List<Color> colors,
      VoidCallback onTap, {String? sub}) {
    return GestureDetector(
      onTap: () { _audio.play('click'); onTap(); },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.4),
          boxShadow: [BoxShadow(color: colors.last.withOpacity(0.55), blurRadius: 16, offset: const Offset(0, 6))],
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
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic)),
            if (sub != null)
              Text(sub, style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 13, fontWeight: FontWeight.w600)),
          ])),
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
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 19, color: on ? const Color(0xFF8C1D18) : Colors.black54),
          const SizedBox(width: 7),
          Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: on ? const Color(0xFF4A0E0E) : Colors.black54)),
          const SizedBox(width: 6),
          Icon(on ? Icons.check_circle : Icons.cancel, size: 16,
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
            child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(color: Color(0xFFFFD166)),
              SizedBox(height: 14),
              Text('Test ad load hocche...', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ])),
          ),
      ]),
      bottomNavigationBar: const BannerAdBox(),
    );
  }

  Widget _logo(double size) {
    return ScaleTransition(
      scale: Tween(begin: 0.95, end: 1.04).animate(
          CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.19),
          boxShadow: [BoxShadow(color: const Color(0xFFFFB703).withOpacity(0.6), blurRadius: 38, spreadRadius: 3)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.19),
          child: Image.asset('assets/logo.png', width: size, height: size),
        ),
      ),
    );
  }

  Widget _splash() {
    return GestureDetector(
      onTap: () => setState(() => _screen = _Screen.home),
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _logo(190),
        const SizedBox(height: 22),
        const Text('PIZZA TOPPING RUSH',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 1.5,
                shadows: [Shadow(color: Colors.black45, blurRadius: 10)])),
        const SizedBox(height: 6),
        const Text('TOP • BAKE • SERVE',
            style: TextStyle(color: Color(0xFFFFE3A3), fontWeight: FontWeight.w800, letterSpacing: 3)),
      ])),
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
        _logo(132),
        const SizedBox(height: 8),
        const Text('PIZZA TOPPING RUSH',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1,
                shadows: [Shadow(color: Colors.black45, blurRadius: 8)])),
        const Text('TOP • BAKE • SERVE',
            style: TextStyle(color: Color(0xFFFFE3A3), fontWeight: FontWeight.w800, letterSpacing: 3, fontSize: 12)),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.94),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 12, offset: const Offset(0, 5))],
          ),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [Color(0xFFFFD166), Color(0xFFF59E0B)])),
              child: const Icon(Icons.local_pizza, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('Level $_level  •  order onujayi topping diye bake korun',
                style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF4A0E0E), fontSize: 15))),
            GestureDetector(onTap: _levelSelect,
                child: const Icon(Icons.grid_view, color: Color(0xFF8C1D18))),
          ]),
        ),
        const SizedBox(height: 14),
        _bigButton('PLAY', Icons.play_arrow,
            const [Color(0xFF2E9E4F), Color(0xFF1E7A34)],
            () => _startLevel(_level), sub: 'Level $_level theke shuru korun'),
        const SizedBox(height: 11),
        _bigButton('More Games', Icons.sports_esports,
            const [Color(0xFFFFB703), Color(0xFFFB8500)], () {
          setState(() => _screen = _Screen.moreGames);
          MoreGamesService.instance.refresh().then((g) {
            if (mounted) setState(() => _moreGames = g);
          });
        }, sub: 'Amader baki game gulo dekhen'),
        const SizedBox(height: 11),
        _bigButton('How to Play', Icons.help_outline,
            const [Color(0xFFD64533), Color(0xFF8C1D18)], _howTo),
        const Spacer(),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _toggle('Music', Icons.music_note, _audio.musicOn, () {
            setState(() => _audio.musicOn = !_audio.musicOn);
            _save();
            if (_audio.musicOn) { _audio.startMusic(); } else { _audio.music.pause(); }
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
            'Order ticket-e ja topping chaiche, tray theke tap kore pizza-te bosan. '
            'Sob topping boslei pizza bake hobe, score paben. '
            'Bhul topping dile heart jabe. Time sesh howar age sob order sesh korun!'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Bujhlam')),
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
          const Text('Level beche nin', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Flexible(child: GridView.builder(
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8),
            itemCount: count,
            itemBuilder: (_, i) {
              final lv = i + 1;
              final open = lv <= _unlocked;
              return GestureDetector(
                onTap: open ? () { Navigator.pop(context); _startLevel(lv); } : null,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: open
                        ? const [Color(0xFF2E9E4F), Color(0xFF1E7A34)]
                        : const [Color(0xFFB8B2C4), Color(0xFF8E87A3)]),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(child: open
                      ? Text('$lv', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))
                      : const Icon(Icons.lock, color: Colors.white, size: 17)),
                ),
              );
            },
          )),
        ]),
      ),
    );
  }

  Widget _game() {
    final order = _order!;
    final spec = specForLevel(_level);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(children: [
        Row(children: [
          IconButton(
            onPressed: () => setState(() { _timer?.cancel(); _screen = _Screen.home; }),
            icon: const Icon(Icons.home, color: Colors.white, size: 27),
          ),
          Text('LEVEL $_level',
              style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: 1)),
          const Spacer(),
          _pill(Icons.star, '$_score'),
          const SizedBox(width: 7),
          Row(children: [
            for (var i = 0; i < 3; i++)
              Icon(Icons.favorite, size: 21,
                  color: i < _hearts ? const Color(0xFFFF5D8F) : Colors.white.withOpacity(0.3)),
          ]),
          IconButton(
            onPressed: () => setState(() => _paused = !_paused),
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: Colors.white),
          ),
        ]),
        Row(children: [
          Icon(Icons.timer, size: 18,
              color: _seconds <= 10 ? const Color(0xFFFF5D5D) : const Color(0xFFFFE3A3)),
          const SizedBox(width: 4),
          Text('${_seconds}s',
              style: TextStyle(color: _seconds <= 10 ? const Color(0xFFFF8A8A) : Colors.white,
                  fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          Expanded(child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (_seconds / _totalSeconds).clamp(0, 1),
              minHeight: 9,
              backgroundColor: Colors.black.withOpacity(0.35),
              valueColor: AlwaysStoppedAnimation(
                  _seconds <= 10 ? const Color(0xFFFF5D5D) : const Color(0xFF2EE6A8)),
            ),
          )),
          const SizedBox(width: 10),
          Text('Order $_ordersDone/${spec.orders}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          if (_combo > 1) ...[
            const SizedBox(width: 8),
            _pill(Icons.local_fire_department, 'x$_combo', color: const Color(0xFFFF9E4D)),
          ],
        ]),
        const SizedBox(height: 8),
        _orderTicket(order),
        Expanded(child: _pizzaWidget()),
        _tray(spec),
        const SizedBox(height: 8),
        Row(children: [
          _power(Icons.local_pizza, 'Perfect', () {
            _rewarded(() {
              // auto-place one needed topping
              for (final t in _order!.need.keys) {
                if (_order!.wants(t)) { _tapTopping(t); break; }
              }
            });
          }),
          _power(Icons.lightbulb, 'Hint', () {
            _rewarded(() {
              _audio.play('hint');
              for (final t in _order!.need.keys) {
                if (_order!.wants(t)) { setState(() => _hintTop = t); break; }
              }
            });
          }),
          _power(Icons.undo, 'Remove', () {
            if (_placedDots.isEmpty) { _toast('Sorano-r moto topping nai'); return; }
            _rewarded(() {
              _audio.play('click');
              setState(() {
                final last = _placedDots.removeLast();
                _order!.placed[last.$1] = (_order!.placed[last.$1] ?? 1) - 1;
              });
            });
          }),
          _power(Icons.more_time, '+20s', () {
            _rewarded(() {
              _audio.play('golden');
              setState(() { _seconds += 20; _totalSeconds += 20; });
            });
          }),
        ]),
      ]),
    );
  }

  Widget _orderTicket(Order order) {
    final entries = order.need.entries.toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E7),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE8B04B), width: 2),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Row(children: [
        const Icon(Icons.receipt_long, color: Color(0xFF8C1D18), size: 26),
        const SizedBox(width: 10),
        Expanded(child: Wrap(spacing: 8, runSpacing: 6, children: [
          for (final e in entries)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: order.remainingOf(e.key) == 0
                    ? const Color(0xFFD9F2E3) : Colors.white,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: _topColors[e.key], width: 1.6),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_topIcons[e.key], size: 16, color: _topColors[e.key]),
                const SizedBox(width: 4),
                Text('${kToppings[e.key].name} x${order.remainingOf(e.key)}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: Color(0xFF4A0E0E))),
                if (order.remainingOf(e.key) == 0)
                  const Icon(Icons.check_circle, size: 15, color: Color(0xFF1E9E6A)),
              ]),
            ),
        ])),
      ]),
    );
  }

  Widget _pizzaWidget() {
    return LayoutBuilder(builder: (context, box) {
      final size = min(box.maxWidth, box.maxHeight) * 0.94;
      return Center(child: Stack(alignment: Alignment.center, children: [
        AnimatedScale(
          scale: _baking ? 1.06 : 1,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutBack,
          child: Container(
            width: size, height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.3, -0.4),
                colors: [Color(0xFFFFE0A3), Color(0xFFF6C177), Color(0xFFD98E4A)],
                stops: [0, 0.75, 1],
              ),
              boxShadow: [
                BoxShadow(color: _baking ? const Color(0xFFFF9E4D) : Colors.black.withOpacity(0.45),
                    blurRadius: _baking ? 42 : 20, offset: const Offset(0, 8)),
              ],
              border: Border.all(color: const Color(0xFFB96A2B), width: size * 0.035),
            ),
            child: Container(
              margin: EdgeInsets.all(size * 0.07),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: Alignment(-0.35, -0.45),
                  colors: [Color(0xFFFFD166), Color(0xFFF4A950), Color(0xFFE07B39)],
                  stops: [0, 0.6, 1],
                ),
              ),
              child: Stack(children: [
                for (final d in _placedDots)
                  Positioned(
                    left: d.$2.dx * size * 0.86 - size * 0.045,
                    top: d.$2.dy * size * 0.86 - size * 0.045,
                    child: Container(
                      width: size * 0.09, height: size * 0.09,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: const Alignment(-0.4, -0.5),
                          colors: [Colors.white.withOpacity(0.85), _topColors[d.$1], _topColors[d.$1].withOpacity(0.7)],
                          stops: const [0, 0.45, 1],
                        ),
                        border: Border.all(color: Colors.white.withOpacity(0.7), width: 1.4),
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 4, offset: const Offset(0, 2))],
                      ),
                      child: Icon(_topIcons[d.$1], size: size * 0.045, color: Colors.white),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        if (_baking)
          const Text('BAKING!',
              style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900,
                  shadows: [Shadow(color: Color(0xFF8C1D18), blurRadius: 12)])),
        AnimatedBuilder(
          animation: _burst,
          builder: (_, __) {
            final v = _burst.value;
            if (v == 0 || v == 1) return const SizedBox.shrink();
            return Stack(children: [
              for (var i = 0; i < 14; i++)
                Positioned(
                  left: size / 2 + cos(i * 0.45) * size * 0.42 * v - 4,
                  top: size / 2 + sin(i * 0.45) * size * 0.42 * v - 4,
                  child: Opacity(opacity: 1 - v,
                      child: Container(width: 9, height: 9,
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFFD166)))),
                ),
            ]);
          },
        ),
        if (_paused)
          Positioned.fill(child: Container(
            color: Colors.black.withOpacity(0.45),
            child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('PAUSED', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 40),
                child: _bigButton('Resume', Icons.play_arrow,
                    const [Color(0xFF2EE6A8), Color(0xFF0E9E6A)],
                    () => setState(() => _paused = false))),
            ])),
          )),
      ]));
    });
  }

  Widget _tray(LevelSpec spec) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8, runSpacing: 8,
      children: [
        for (var t = 0; t < spec.kinds; t++)
          GestureDetector(
            onTap: () => _tapTopping(t),
            child: Transform.translate(
              offset: Offset(_shakeTop == t ? 4 : 0, 0),
              child: Container(
                width: 76,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    Colors.white, _topColors[t].withOpacity(0.35)]),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: _hintTop == t ? const Color(0xFF2EE6A8) : _topColors[t],
                      width: _hintTop == t ? 3.4 : 2),
                  boxShadow: [BoxShadow(color: _topColors[t].withOpacity(0.5), blurRadius: 10, offset: const Offset(0, 4))],
                ),
                child: Column(children: [
                  Container(
                    width: 34, height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(-0.4, -0.5),
                        colors: [Colors.white, _topColors[t]],
                        stops: const [0, 0.55],
                      ),
                    ),
                    child: Icon(_topIcons[t], size: 19, color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Text(kToppings[t].name,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5, color: Color(0xFF4A0E0E))),
                ]),
              ),
            ),
          ),
      ],
    );
  }

  Widget _power(IconData icon, String label, VoidCallback tap) {
    return Expanded(child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.38),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFD166).withOpacity(0.7)),
          ),
          child: Column(children: [
            Icon(icon, color: const Color(0xFFFFD166), size: 22),
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
            const Text('TEST AD', style: TextStyle(color: Color(0xFFFFB703), fontWeight: FontWeight.w900, fontSize: 9.5)),
          ]),
        ),
      ),
    ));
  }

  Widget _end(bool won) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(children: [
        const Spacer(),
        ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.05).animate(
              CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
          child: Icon(won ? Icons.emoji_events : Icons.heart_broken, size: 96,
              color: won ? const Color(0xFFFFD166) : const Color(0xFFFF8A8A)),
        ),
        const SizedBox(height: 10),
        Text(won ? 'ORDERS DONE!' : 'KITCHEN ATKE GELO',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++)
            Icon(Icons.star, size: 44,
                color: won && i < _hearts ? const Color(0xFFFFD166) : Colors.white.withOpacity(0.3)),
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
              _startTimer();
            });
          }, sub: 'Test ad dekhe +2 heart, +30s'),
          const SizedBox(height: 11),
        ],
        const SizedBox(height: 11),
        _bigButton('Replay', Icons.replay,
            const [Color(0xFFFFB703), Color(0xFFFB8500)], () => _startLevel(_level)),
        const SizedBox(height: 11),
        _bigButton('Home', Icons.home,
            const [Color(0xFFD64533), Color(0xFF8C1D18)],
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
              style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
          const Spacer(),
          _pill(Icons.sports_esports, '${_moreGames.length}'),
        ]),
        const SizedBox(height: 8),
        Expanded(child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.82),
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
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 10, offset: const Offset(0, 4))],
                ),
                padding: const EdgeInsets.all(9),
                child: Column(children: [
                  Expanded(child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset(g.logoAsset, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                              decoration: BoxDecoration(gradient: LinearGradient(colors: g.colors)),
                              child: Center(child: Icon(moreGameSymbol(g), color: Colors.white, size: 40)),
                            )),
                  )),
                  const SizedBox(height: 7),
                  Text(g.name, maxLines: 2, textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: Color(0xFF4A0E0E))),
                ]),
              ),
            );
          },
        )),
      ]),
    );
  }
}

/// Pizzeria: checkered awning, string lights, steam motes, counter.
class _PizzeriaPainter extends CustomPainter {
  _PizzeriaPainter(this.pulse) : super(repaint: pulse);
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    // awning stripes
    final stripeW = size.width / 12;
    for (var i = 0; i < 12; i++) {
      final paint = Paint()
        ..color = (i.isEven ? const Color(0xFF2E9E4F) : const Color(0xFFFFF8E7))
            .withOpacity(0.20);
      canvas.drawRect(Rect.fromLTWH(i * stripeW, 0, stripeW, size.height * 0.055), paint);
    }
    // string lights
    final rng = Random(7);
    for (var row = 0; row < 2; row++) {
      final y0 = size.height * (0.075 + row * 0.05);
      final wire = Paint()
        ..color = Colors.black.withOpacity(0.35)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(0, y0);
      for (var s = 0; s < 4; s++) {
        path.quadraticBezierTo(size.width * (s + 0.5) / 4, y0 + 26,
            size.width * (s + 1) / 4, y0);
      }
      canvas.drawPath(path, wire);
      for (var i = 0; i < 16; i++) {
        final x = size.width * (i + 0.5) / 16;
        final sag = sin((i % 4 + 0.5) / 4 * pi) * 20;
        final glow = 0.55 + 0.45 * sin(pulse.value * 6.28 + i * 1.3);
        canvas.drawCircle(Offset(x, y0 + sag + 6), 9,
            Paint()..color = const Color(0xFFFFD166).withOpacity(0.25 * glow));
        canvas.drawCircle(Offset(x, y0 + sag + 6), 4,
            Paint()..color = const Color(0xFFFFE3A3).withOpacity(0.9));
      }
    }
    // steam motes rising
    for (var i = 0; i < 36; i++) {
      final bx = rng.nextDouble() * size.width;
      final speed = 0.04 + rng.nextDouble() * 0.10;
      final by = size.height * (1 - ((rng.nextDouble() + pulse.value * speed) % 1.0));
      final r = 2.0 + rng.nextDouble() * 6;
      canvas.drawCircle(Offset(bx, by), r,
          Paint()..color = Colors.white.withOpacity(0.14));
    }
    // wooden counter
    final counter = Paint()..color = const Color(0xFF7A3B1E).withOpacity(0.55);
    canvas.drawRect(Rect.fromLTWH(0, size.height * 0.94, size.width, size.height * 0.06), counter);
    final line = Paint()..color = Colors.black.withOpacity(0.25)..strokeWidth = 2;
    for (var i = 1; i < 6; i++) {
      final x = size.width * i / 6;
      canvas.drawLine(Offset(x, size.height * 0.94), Offset(x, size.height), line);
    }
  }

  @override
  bool shouldRepaint(covariant _PizzeriaPainter old) => false;
}
