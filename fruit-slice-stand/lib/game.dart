// Fruit Slice Stand — premium lime/mango/magenta summer-market swipe game.
// Splash->Home->HowTo->Game->Win/Lose, More Games 50 logo+name remote list,
// rewarded TEST power-ups, banner, interstitial/10, separate Music/Sound,
// background-e sound+timer pause. Dashboard app-e nai, owner-only alada.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ads.dart';
import 'backend.dart';
import 'fruit.dart';
import 'more_games.dart';
import 'push.dart';

const _lime = Color(0xFF8FE000);
const _limeDeep = Color(0xFF3E7A00);
const _mango = Color(0xFFFFB300);
const _magenta = Color(0xFFFF2E88);
const _cream = Color(0xFFFFF6E0);

class _Audio {
  final music = AudioPlayer();
  final sfx = AudioPlayer();
  bool musicOn = true, soundOn = true, _started = false;
  Future<void> startMusic() async {
    if (_started) { if (musicOn) await music.play(); return; }
    _started = true;
    try {
      await music.setAsset('assets/audio/music.wav');
      await music.setLoopMode(LoopMode.one);
      await music.setVolume(0.38);
      if (musicOn) await music.play();
    } catch (_) {}
  }
  Future<void> play(String n) async {
    if (!soundOn) return;
    try { await sfx.setAsset('assets/audio/$n.wav'); await sfx.play(); } catch (_) {}
  }
  Future<void> pauseAll() async {
    try { await music.pause(); await sfx.pause(); } catch (_) {}
  }
  Future<void> resume() async {
    if (musicOn && _started) { try { await music.play(); } catch (_) {} }
  }
}

enum _Screen { splash, home, howTo, game, win, lose, moreGames }

class _Fruit {
  _Fruit(this.kind, this.pos, this.vel, this.r, this.spin);
  final int kind; Offset pos; Offset vel; final double r;
  double angle = 0; final double spin; bool sliced = false;
}
class _Half {
  _Half(this.kind, this.pos, this.vel, this.r, this.left);
  final int kind; Offset pos; Offset vel; final double r; final bool left;
  double angle = 0;
}
class _Dot {
  _Dot(this.pos, this.vel, this.color, this.life);
  Offset pos; Offset vel; final Color color; double life;
}
const _colors = [Color(0xFFFF3B30), Color(0xFFFF9500), Color(0xFFFFD60A),
  Color(0xFF34C759), Color(0xFFAF52DE), Color(0xFFFF2E88),
  Color(0xFF2B2B30), Color(0xFFFFC400)];
const _names = ['Apple','Orange','Lemon','Lime','Grape','Dragon','Bomb','Golden'];

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _audio = _Audio();
  final _rng = Random();
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _level = 1, _unlocked = 1, _coins = 0, _best = 0;
  int _score = 0, _sliced = 0, _hearts = 3, _seconds = 0, _chain = 0;
  LevelConfig _cfg = levelConfig(1);
  final List<_Fruit> _fruits = [];
  final List<_Half> _halves = [];
  final List<_Dot> _dots = [];
  final List<Offset> _blade = [];
  Size _board = Size.zero;
  double _spawnIn = 0, _slowLeft = 0, _doubleLeft = 0, _shake = 0;
  Timer? _tick;
  bool _paused = false, _adBusy = false, _secondUsed = false;
  List<MoreGame> _moreGames = kMoreGames;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);
  late final AnimationController _bob = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2200))
    ..repeat(reverse: true);

  @override void initState() {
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
        _audio.startMusic(); _audio.play('splash');
      }
    });
  }
  void _onPush() {
    final m = PushService.instance.foregroundMessage.value;
    if (m == null || !mounted) return;
    _toast(pushToastText(title: m.notification?.title,
        body: m.notification?.body, data: m.data));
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
        {'score': _best, 'level': _level, 'game': 'Fruit Slice Stand'});
  }
  @override void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive ||
        s == AppLifecycleState.hidden) {
      _audio.pauseAll();
      if (_screen == _Screen.game) setState(() => _paused = true);
    } else if (s == AppLifecycleState.resumed) { _audio.resume(); }
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel(); _pulse.dispose(); _bob.dispose(); super.dispose();
  }
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg), behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        duration: const Duration(seconds: 2)));
  }

  void _runTick() {
    _tick?.cancel();
    var acc = 0.0;
    _tick = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
      acc += 0.016; _step(0.016);
      if (acc >= 1) {
        acc = 0; setState(() => _seconds--);
        if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
        if (_seconds <= 0) _endLevel(false);
      }
    });
  }
  void _startLevel(int level) {
    _cfg = levelConfig(level);
    setState(() {
      _level = level; _screen = _Screen.game; _score = 0; _sliced = 0;
      _hearts = 3; _chain = 0; _seconds = _cfg.seconds;
      _fruits.clear(); _halves.clear(); _dots.clear(); _blade.clear();
      _spawnIn = 0.4; _slowLeft = 0; _doubleLeft = 0;
      _paused = false; _secondUsed = false;
    });
    Backend.instance.log('game_start', {'level': level});
    _runTick();
  }
  void _step(double dt) {
    final d = dt * (_slowLeft > 0 ? 0.35 : 1.0);
    if (_slowLeft > 0) _slowLeft -= dt;
    if (_doubleLeft > 0) _doubleLeft -= dt;
    if (_shake > 0) _shake -= dt;
    _spawnIn -= d;
    if (_spawnIn <= 0 && _board != Size.zero) {
      _spawnIn = _cfg.spawnEvery * (0.75 + _rng.nextDouble() * 0.5);
      _toss();
    }
    const g = 1500.0;
    for (final f in _fruits) {
      f.vel = Offset(f.vel.dx, f.vel.dy + g * d);
      f.pos += f.vel * d; f.angle += f.spin * d;
    }
    final fallen = _fruits.where((f) =>
        f.pos.dy - f.r > _board.height + 30 && f.vel.dy > 0).toList();
    for (final f in fallen) {
      _fruits.remove(f);
      if (f.kind != 6 && !f.sliced) {
        _hearts--; _chain = 0; _audio.play('wrong');
        _toast('${_names[f.kind]} pore gelo! Heart -1');
        if (_hearts <= 0) { _endLevel(false); return; }
      }
    }
    for (final h in _halves) {
      h.vel = Offset(h.vel.dx, h.vel.dy + g * d);
      h.pos += h.vel * d; h.angle += (h.left ? -2.4 : 2.4) * d;
    }
    _halves.removeWhere((h) => h.pos.dy > _board.height + 80);
    for (final s in _dots) {
      s.vel = Offset(s.vel.dx, s.vel.dy + g * 0.6 * d);
      s.pos += s.vel * d; s.life -= dt;
    }
    _dots.removeWhere((s) => s.life <= 0);
    if (_blade.isNotEmpty && _rng.nextBool()) _blade.removeAt(0);
    setState(() {});
  }
  void _toss() {
    final w = _board.width, h = _board.height;
    final count = 1 + (_rng.nextDouble() < 0.35 + _level * 0.01 ? 1 : 0) +
        (_level >= 8 && _rng.nextDouble() < 0.3 ? 1 : 0);
    for (var i = 0; i < count; i++) {
      final roll = _rng.nextDouble();
      final kind = roll < _cfg.bombChance ? 6
          : (roll > 0.97 ? 7 : _rng.nextInt(6));
      final x = w * (0.15 + _rng.nextDouble() * 0.7);
      _fruits.add(_Fruit(kind, Offset(x, h + 40),
          Offset((w / 2 - x) * (0.25 + _rng.nextDouble() * 0.35),
              -(h * 1.18 + _rng.nextDouble() * h * 0.22) * _cfg.speed),
          kind == 6 ? 30 : 34 + _rng.nextDouble() * 8,
          (_rng.nextDouble() - 0.5) * 3));
    }
    _audio.play('toss');
  }
  void _bladeTo(Offset p) {
    if (_screen != _Screen.game || _paused) return;
    final prev = _blade.isEmpty ? p : _blade.last;
    _blade.add(p);
    if (_blade.length > 14) _blade.removeAt(0);
    var hit = 0;
    for (final f in List.of(_fruits)) {
      if (f.sliced) continue;
      if (!bladeHits((f.pos.dx, f.pos.dy), f.r + 6,
          (prev.dx, prev.dy), (p.dx, p.dy))) continue;
      f.sliced = true; _fruits.remove(f);
      if (f.kind == 6) {
        _hearts--; _chain = 0; _shake = 0.45;
        _burst(f.pos, Colors.orange, 26); _audio.play('bomb');
        _toast('Bomb! Heart -1');
        if (_hearts <= 0) { _endLevel(false); return; }
      } else {
        hit++; _sliced++;
        _score += (f.kind == 7 ? 50 : 10) * (_doubleLeft > 0 ? 2 : 1);
        _halves.add(_Half(f.kind, f.pos, Offset(f.vel.dx - 90, f.vel.dy), f.r, true));
        _halves.add(_Half(f.kind, f.pos, Offset(f.vel.dx + 90, f.vel.dy), f.r, false));
        _burst(f.pos, _colors[f.kind], 16);
        _audio.play(f.kind == 7 ? 'golden' : 'slice');
      }
    }
    if (hit > 0) {
      _chain += hit;
      final bonus = comboBonus(_chain);
      if (bonus > 0 && hit >= 2) {
        _score += bonus; _toast('Combo x$_chain  +$bonus'); _audio.play('combo');
      }
      if (_sliced >= _cfg.target) { _endLevel(true); return; }
    }
    setState(() {});
  }
  void _burst(Offset at, Color c, int n) {
    for (var i = 0; i < n; i++) {
      final a = _rng.nextDouble() * pi * 2;
      final sp = 80 + _rng.nextDouble() * 260;
      _dots.add(_Dot(at, Offset(cos(a) * sp, sin(a) * sp - 60), c,
          0.45 + _rng.nextDouble() * 0.4));
    }
  }
  void _endLevel(bool won) {
    _tick?.cancel();
    setState(() {
      _coins += won ? 20 + _level * 2 : _sliced;
      if (_score > _best) _best = _score;
      if (won && _level >= _unlocked) _unlocked = _level + 1;
      _screen = won ? _Screen.win : _Screen.lose;
    });
    _prefs?.setInt('coins', _coins);
    _prefs?.setInt('best', _best);
    _prefs?.setInt('unlocked', _unlocked);
    Backend.instance.log('game_end', {'level': _level, 'score': _score,
        'sliced': _sliced, 'result': won ? 'win' : 'lose'});
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Fruit Slice Stand'});
    _audio.play(won ? 'win' : 'lose');
    if (won && _level % 10 == 0) Ads.instance.showInterstitial(() {});
  }
  Future<void> _rewarded(VoidCallback reward) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () { if (mounted) setState(() => _adBusy = false); reward(); },
      onUnavailable: () {
        if (mounted) setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun');
      });
  }
  void _powerUp(String kind) {
    _audio.play('click');
    _rewarded(() {
      setState(() {
        switch (kind) {
          case 'slow': _slowLeft = 8; _toast('Slow Motion 8s!');
          case 'life': _hearts = min(_hearts + 1, 5); _toast('+1 Heart!');
          case 'double': _doubleLeft = 15; _toast('Double Score 15s!');
          case 'time': _seconds += 15; _toast('+15 seconds!');
        }
      });
      _audio.play('golden');
    });
  }
  void _secondChance() {
    if (_secondUsed) return;
    _rewarded(() {
      _secondUsed = true;
      setState(() {
        _screen = _Screen.game; _hearts = 2;
        _seconds = max(_seconds, 20); _fruits.clear(); _paused = false;
      });
      _runTick();
    });
  }

  // ---------- UI ----------
  BoxDecoration _bg() => const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Color(0xFF19B8E6), Color(0xFF7ED957), Color(0xFFFFF3C4)]));
  Widget _pill(IconData icon, String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [c, c.withOpacity(0.75)]),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [BoxShadow(color: c.withOpacity(0.45), blurRadius: 10)]),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(color: Colors.white,
              fontWeight: FontWeight.w900, fontSize: 15)),
        ]));
  Widget _bigButton(String label, IconData icon, List<Color> colors,
          VoidCallback onTap) =>
      AnimatedBuilder(
        animation: _pulse,
        builder: (_, child) => Transform.scale(
            scale: 1 + _pulse.value * 0.03, child: child),
        child: GestureDetector(
          onTap: () { _audio.play('click'); onTap(); },
          child: Container(
            width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 17),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: colors.first.withOpacity(0.55),
                  blurRadius: 18, offset: const Offset(0, 7))],
              border: Border.all(color: Colors.white.withOpacity(0.7), width: 2)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: Colors.white, size: 28),
              const SizedBox(width: 10),
              Text(label, style: const TextStyle(color: Colors.white,
                  fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 1)),
            ]))));
  Widget _toggle(String label, IconData icon, bool on, VoidCallback tap) =>
      GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: on ? _limeDeep : Colors.black38,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white, width: 2)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 19),
            const SizedBox(width: 6),
            Text('$label ${on ? "ON" : "OFF"}',
                style: const TextStyle(color: Colors.white,
                    fontWeight: FontWeight.w900)),
          ])));
  Widget _toggles() => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _toggle('Music', Icons.music_note, _audio.musicOn, () {
          setState(() => _audio.musicOn = !_audio.musicOn);
          _prefs?.setBool('music', _audio.musicOn);
          if (_audio.musicOn) { _audio.startMusic(); } else { _audio.music.pause(); }
        }),
        const SizedBox(width: 12),
        _toggle('Sound', Icons.volume_up, _audio.soundOn, () {
          setState(() => _audio.soundOn = !_audio.soundOn);
          _prefs?.setBool('sound', _audio.soundOn);
        }),
      ]);

  Widget _splash() => Container(
        decoration: _bg(),
        child: Center(child: AnimatedBuilder(
          animation: _bob,
          builder: (_, child) => Transform.translate(
              offset: Offset(0, sin(_bob.value * pi) * -14), child: child),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(borderRadius: BorderRadius.circular(36),
                child: Image.asset('assets/logo.png', width: 190, height: 190)),
            const SizedBox(height: 18),
            const Text('FRUIT SLICE', style: TextStyle(fontSize: 42,
                fontWeight: FontWeight.w900, color: Colors.white,
                shadows: [Shadow(color: _limeDeep, blurRadius: 12,
                    offset: Offset(0, 4))])),
            const Text('STAND', style: TextStyle(fontSize: 42,
                fontWeight: FontWeight.w900, color: _magenta,
                shadows: [Shadow(color: Colors.white, blurRadius: 10)])),
          ]))));

  Widget _home() => Container(
        decoration: _bg(),
        child: SafeArea(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _pill(Icons.monetization_on, '$_coins', _mango),
              _pill(Icons.emoji_events, 'Best $_best', _magenta),
            ]),
            const SizedBox(height: 10),
            AnimatedBuilder(
              animation: _bob,
              builder: (_, child) => Transform.translate(
                  offset: Offset(0, sin(_bob.value * pi) * -10), child: child),
              child: ClipRRect(borderRadius: BorderRadius.circular(34),
                  child: Image.asset('assets/logo.png', width: 168, height: 168))),
            const SizedBox(height: 8),
            const Text('FRUIT SLICE STAND', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900,
                    color: Colors.white,
                    shadows: [Shadow(color: _limeDeep, blurRadius: 12,
                        offset: Offset(0, 4))])),
            const Text('Swipe kore fol katun, bomb theke banchun!',
                style: TextStyle(color: _cream, fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            _bigButton('PLAY  LEVEL $_level', Icons.play_arrow,
                const [_magenta, Color(0xFFFF7A00)],
                () => _startLevel(_level)),
            const SizedBox(height: 12),
            _bigButton('MORE GAMES', Icons.sports_esports,
                const [Color(0xFF7C4DFF), Color(0xFF19B8E6)],
                () => setState(() => _screen = _Screen.moreGames)),
            const SizedBox(height: 12),
            _bigButton('HOW TO PLAY', Icons.help,
                const [_limeDeep, _lime],
                () => setState(() => _screen = _Screen.howTo)),
            const SizedBox(height: 16),
            _toggles(),
            const SizedBox(height: 16),
            Align(alignment: Alignment.centerLeft,
                child: Text('Level select (unlocked $_unlocked)',
                    style: const TextStyle(color: Colors.white,
                        fontWeight: FontWeight.w900))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 1; i <= max(_unlocked, 10); i++)
                GestureDetector(
                  onTap: i <= _unlocked
                      ? () => setState(() => _level = i) : null,
                  child: Container(
                    width: 46, height: 46, alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: i == _level
                          ? const [_magenta, _mango]
                          : (i <= _unlocked
                              ? const [Colors.white, _cream]
                              : const [Colors.black26, Colors.black26])),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 2)),
                    child: Text(i <= _unlocked ? '$i' : '🔒',
                        style: TextStyle(fontWeight: FontWeight.w900,
                            color: i == _level ? Colors.white : _limeDeep)))),
            ]),
          ]))));

  Widget _howTo() => Container(
        decoration: _bg(),
        child: SafeArea(child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(children: [
            const Text('HOW TO PLAY', style: TextStyle(fontSize: 32,
                fontWeight: FontWeight.w900, color: Colors.white)),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.92),
                  borderRadius: BorderRadius.circular(24)),
              child: const Text(
                '🍎 Fol upore uthle angul swipe kore katun.\n\n'
                '💣 Bomb katle heart jabe — bomb chere din.\n\n'
                '🍓 Fol pore gele-o heart jabe.\n\n'
                '⭐ Ek swipe-e onek fol katle combo bonus.\n\n'
                '🏆 Target puron korlei level win. Level barle fol druto asbe, bomb-o barbe.',
                style: TextStyle(fontSize: 17, height: 1.35,
                    fontWeight: FontWeight.w600))),
            const SizedBox(height: 18),
            _bigButton('PLAY', Icons.play_arrow,
                const [_magenta, Color(0xFFFF7A00)],
                () => _startLevel(_level)),
            const SizedBox(height: 12),
            _bigButton('HOME', Icons.home, const [_limeDeep, _lime],
                () => setState(() => _screen = _Screen.home)),
          ]))));

  Widget _powerBtn(String label, IconData icon, Color c, VoidCallback tap) =>
      Expanded(child: GestureDetector(
        onTap: tap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [c, c.withOpacity(0.7)]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white, width: 1.6),
            boxShadow: [BoxShadow(color: c.withOpacity(0.5), blurRadius: 8)]),
          child: Column(children: [
            Icon(icon, color: Colors.white, size: 22),
            Text(label, style: const TextStyle(color: Colors.white,
                fontWeight: FontWeight.w900, fontSize: 12)),
            const Text('TEST AD', style: TextStyle(color: _cream,
                fontWeight: FontWeight.w700, fontSize: 9)),
          ]))));

  Widget _game() {
    final progress = (_sliced / _cfg.target).clamp(0.0, 1.0);
    return Container(
      decoration: _bg(),
      child: SafeArea(child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(children: [
            IconButton(
              icon: const Icon(Icons.home, color: Colors.white, size: 30),
              onPressed: () { _tick?.cancel();
                setState(() => _screen = _Screen.home); }),
            Text('LEVEL $_level', style: const TextStyle(color: Colors.white,
                fontSize: 21, fontWeight: FontWeight.w900)),
            const Spacer(),
            _pill(Icons.star, '$_score', _mango),
            const SizedBox(width: 8),
            _pill(Icons.favorite,
                List.filled(max(_hearts, 0), '♥').join(), _magenta),
          ])),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            _pill(Icons.timer, '${_seconds}s',
                _seconds <= 10 ? Colors.red : _limeDeep),
            const SizedBox(width: 10),
            Expanded(child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(value: progress, minHeight: 14,
                  backgroundColor: Colors.white38,
                  valueColor: const AlwaysStoppedAnimation(_magenta)))),
            const SizedBox(width: 10),
            _pill(Icons.content_cut, '$_sliced/${_cfg.target}', _limeDeep),
            IconButton(
              icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                  color: Colors.white, size: 30),
              onPressed: () => setState(() => _paused = !_paused)),
          ])),
        if (_slowLeft > 0 || _doubleLeft > 0)
          Padding(padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${_slowLeft > 0 ? "SLOW ${_slowLeft.ceil()}s  " : ""}'
              '${_doubleLeft > 0 ? "DOUBLE ${_doubleLeft.ceil()}s" : ""}',
              style: const TextStyle(color: Colors.white,
                  fontWeight: FontWeight.w900))),
        Expanded(child: LayoutBuilder(builder: (context, box) {
          _board = Size(box.maxWidth, box.maxHeight);
          final shakeX = _shake > 0 ? sin(_shake * 60) * 8 : 0.0;
          return GestureDetector(
            onPanStart: (d) => _bladeTo(d.localPosition),
            onPanUpdate: (d) => _bladeTo(d.localPosition),
            onPanEnd: (_) => setState(() => _blade.clear()),
            child: Transform.translate(
              offset: Offset(shakeX, 0),
              child: CustomPaint(
                size: Size.infinite,
                painter: _FruitPainter(_fruits, _halves, _dots, _blade),
                child: _paused
                    ? const Center(child: Text('PAUSED',
                        style: TextStyle(fontSize: 40, color: Colors.white,
                            fontWeight: FontWeight.w900)))
                    : null)));
        })),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          child: Row(children: [
            _powerBtn('Slow', Icons.slow_motion_video,
                const Color(0xFF19B8E6), () => _powerUp('slow')),
            _powerBtn('+Heart', Icons.favorite, _magenta,
                () => _powerUp('life')),
            _powerBtn('Double', Icons.star, _mango,
                () => _powerUp('double')),
            _powerBtn('+15s', Icons.timer, _limeDeep,
                () => _powerUp('time')),
          ])),
      ])));
  }

  Widget _end(bool won) => Container(
        decoration: _bg(),
        child: SafeArea(child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(won ? '🎉 LEVEL WIN!' : '💔 GAME OVER',
                style: const TextStyle(fontSize: 38,
                    fontWeight: FontWeight.w900, color: Colors.white,
                    shadows: [Shadow(color: _limeDeep, blurRadius: 12)])),
            const SizedBox(height: 14),
            if (won)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 3; i++)
                  Icon(Icons.star, size: 52,
                      color: i < (_hearts >= 3 ? 3 : _hearts + 1)
                          ? _mango : Colors.white38),
              ]),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.94),
                  borderRadius: BorderRadius.circular(24)),
              child: Text('Score: $_score\nSliced: $_sliced/${_cfg.target}\n'
                  'Best: $_best   Coins: $_coins',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 19,
                      fontWeight: FontWeight.w800))),
            const SizedBox(height: 20),
            if (won)
              _bigButton('NEXT LEVEL', Icons.skip_next,
                  const [_magenta, Color(0xFFFF7A00)],
                  () => _startLevel(_level + 1)),
            if (!won && !_secondUsed) ...[
              _bigButton('SECOND CHANCE (TEST AD)', Icons.favorite,
                  const [_magenta, Color(0xFFFF7A00)], _secondChance),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 12),
            _bigButton('REPLAY', Icons.replay, const [_limeDeep, _lime],
                () => _startLevel(_level)),
            const SizedBox(height: 12),
            _bigButton('HOME', Icons.home,
                const [Color(0xFF7C4DFF), Color(0xFF19B8E6)],
                () => setState(() => _screen = _Screen.home)),
          ]))));

  Widget _moreGamesPage() => Container(
        decoration: _bg(),
        child: SafeArea(child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 16, 6),
            child: Row(children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white, size: 30),
                onPressed: () => setState(() => _screen = _Screen.home)),
              const Text('MORE GAMES', style: TextStyle(color: Colors.white,
                  fontSize: 26, fontWeight: FontWeight.w900)),
              const Spacer(),
              _pill(Icons.sports_esports, '${_moreGames.length}', _magenta),
            ])),
          Expanded(child: GridView.builder(
            padding: const EdgeInsets.all(14),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3, mainAxisSpacing: 12,
                crossAxisSpacing: 12, childAspectRatio: 0.82),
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
                    gradient: LinearGradient(colors: g.colors),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [BoxShadow(
                        color: g.colors.first.withOpacity(0.5),
                        blurRadius: 10, offset: const Offset(0, 5))]),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                    ClipRRect(borderRadius: BorderRadius.circular(16),
                      child: Image.asset(g.logoAsset, width: 64, height: 64,
                          errorBuilder: (_, __, ___) => Icon(
                              moreGameSymbol(g), size: 52,
                              color: Colors.white))),
                    const SizedBox(height: 7),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Text(g.name, textAlign: TextAlign.center,
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white,
                              fontWeight: FontWeight.w900, fontSize: 12.5,
                              shadows: [Shadow(color: Colors.black45,
                                  blurRadius: 4)]))),
                  ])));
            })),
        ])));

  @override Widget build(BuildContext context) {
    final body = switch (_screen) {
      _Screen.splash => _splash(),
      _Screen.home => _home(),
      _Screen.howTo => _howTo(),
      _Screen.game => _game(),
      _Screen.win => _end(true),
      _Screen.lose => _end(false),
      _Screen.moreGames => _moreGamesPage(),
    };
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(child: body),
        if (_adBusy)
          Container(color: Colors.black54,
              child: const Center(child: Column(
                  mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: _lime),
                SizedBox(height: 14),
                Text('Test ad load hocche...',
                    style: TextStyle(color: Colors.white,
                        fontWeight: FontWeight.w800)),
              ]))),
      ]),
      bottomNavigationBar: const BannerAdBox(),
    );
  }
}

class _FruitPainter extends CustomPainter {
  _FruitPainter(this.fruits, this.halves, this.dots, this.blade);
  final List<_Fruit> fruits;
  final List<_Half> halves;
  final List<_Dot> dots;
  final List<Offset> blade;

  void _drawFruit(Canvas c, Offset p, double r, int kind, double angle,
      {bool half = false, bool left = true}) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(angle);
    if (half) {
      c.clipRect(Rect.fromLTWH(left ? -r - 4 : 0, -r - 4, r + 4, r * 2 + 8));
    }
    final color = _colors[kind];
    // shadow
    c.drawCircle(const Offset(3, 5), r,
        Paint()..color = Colors.black.withOpacity(0.22));
    // body gradient
    final rect = Rect.fromCircle(center: Offset.zero, radius: r);
    c.drawCircle(Offset.zero, r, Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.4, -0.5),
        colors: [Color.lerp(color, Colors.white, 0.55)!, color,
            Color.lerp(color, Colors.black, 0.35)!],
        stops: const [0, 0.55, 1]).createShader(rect));
    if (half) {
      // juicy cut face
      c.drawCircle(Offset.zero, r * 0.82,
          Paint()..color = Color.lerp(color, Colors.white, 0.72)!);
      c.drawCircle(Offset.zero, r * 0.55,
          Paint()..color = Color.lerp(color, Colors.white, 0.45)!);
    }
    // gloss
    c.drawOval(Rect.fromCenter(center: Offset(-r * 0.38, -r * 0.45),
        width: r * 0.62, height: r * 0.34),
        Paint()..color = Colors.white.withOpacity(0.75));
    if (kind == 6) {
      // bomb: fuse + spark + skull-ish X
      c.drawLine(Offset(0, -r), Offset(r * 0.35, -r * 1.35),
          Paint()..color = const Color(0xFF8D6E63)..strokeWidth = 4);
      c.drawCircle(Offset(r * 0.4, -r * 1.42), 6,
          Paint()..color = _mango);
      c.drawCircle(Offset(r * 0.4, -r * 1.42), 3,
          Paint()..color = Colors.white);
      final x = Paint()..color = Colors.redAccent..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      c.drawLine(Offset(-r * 0.35, -r * 0.35), Offset(r * 0.35, r * 0.35), x);
      c.drawLine(Offset(r * 0.35, -r * 0.35), Offset(-r * 0.35, r * 0.35), x);
    } else {
      // leaf + stem
      c.drawLine(Offset(0, -r * 0.92), Offset(r * 0.12, -r * 1.18),
          Paint()..color = const Color(0xFF5D4037)..strokeWidth = 4);
      final leaf = Path()
        ..moveTo(r * 0.1, -r * 1.12)
        ..quadraticBezierTo(r * 0.75, -r * 1.35, r * 0.85, -r * 0.85)
        ..quadraticBezierTo(r * 0.4, -r * 0.78, r * 0.1, -r * 1.12);
      c.drawPath(leaf, Paint()..color = const Color(0xFF2ECC40));
      if (kind == 7) {
        c.drawCircle(Offset.zero, r + 5, Paint()
          ..color = _mango.withOpacity(0.55)
          ..style = PaintingStyle.stroke..strokeWidth = 4);
      }
    }
    c.restore();
  }

  @override void paint(Canvas c, Size size) {
    // market awning stripes at top
    for (var i = 0; i < 12; i++) {
      final w = size.width / 12;
      c.drawRect(Rect.fromLTWH(i * w, 0, w, 26),
          Paint()..color = i.isEven ? _magenta : _cream);
      c.drawCircle(Offset(i * w + w / 2, 26), w / 2,
          Paint()..color = i.isEven ? _magenta : _cream);
    }
    for (final h in halves) {
      _drawFruit(c, h.pos, h.r, h.kind, h.angle, half: true, left: h.left);
    }
    for (final f in fruits) {
      _drawFruit(c, f.pos, f.r, f.kind, f.angle);
    }
    for (final d in dots) {
      c.drawCircle(d.pos, 4.5,
          Paint()..color = d.color.withOpacity(d.life.clamp(0.0, 1.0)));
    }
    // blade trail
    if (blade.length > 1) {
      for (var i = 1; i < blade.length; i++) {
        final t = i / blade.length;
        c.drawLine(blade[i - 1], blade[i], Paint()
          ..color = Colors.white.withOpacity(0.25 + t * 0.75)
          ..strokeWidth = 2 + t * 7
          ..strokeCap = StrokeCap.round);
        c.drawLine(blade[i - 1], blade[i], Paint()
          ..color = _lime.withOpacity(t * 0.8)
          ..strokeWidth = 1 + t * 3
          ..strokeCap = StrokeCap.round);
      }
    }
  }
  @override bool shouldRepaint(covariant CustomPainter old) => true;
}
