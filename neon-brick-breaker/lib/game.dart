// Neon Brick Breaker — premium black/hot-pink/lime arcade.
// Splash -> Home -> How to Play -> Game -> Win/Lose, level select,
// More Games (50 real logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Wide Paddle / Multi Ball / Laser /
// Extra Life), fixed banner, interstitial every 10 levels, separate
// Music/Sound toggles, background-e gele music+sfx+timer pause.
// App-er vitore dashboard nai.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ads.dart';
import 'backend.dart';
import 'breaker.dart';
import 'more_games.dart';
import 'push.dart';

const _pink = Color(0xFFFF2E88);
const _lime = Color(0xFFB6FF2E);
const _cyan = Color(0xFF21E6FF);
const _violet = Color(0xFF7C4DFF);
const _gold = Color(0xFFFFC400);
const _brickColors = [_pink, _lime, _cyan, _violet, _gold, Color(0xFFFF6D00)];

class _Audio {
  final music = AudioPlayer();
  final sfx = AudioPlayer();
  bool musicOn = true, soundOn = true, _started = false;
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
  Future<void> play(String n) async {
    if (!soundOn) return;
    try {
      await sfx.setAsset('assets/audio/$n.wav');
      await sfx.play();
    } catch (_) {}
  }
  Future<void> pauseAll() async {
    try { await music.pause(); await sfx.pause(); } catch (_) {}
  }
  Future<void> resume() async {
    if (musicOn && _started) {
      try { await music.play(); } catch (_) {}
    }
  }
}

enum _Screen { splash, home, howTo, game, win, lose, moreGames }

class _Ball {
  _Ball(this.x, this.y, this.vx, this.vy);
  double x, y, vx, vy;
}

class _Laser {
  _Laser(this.x, this.y);
  double x, y;
  bool done = false;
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
  int _level = 1, _unlocked = 1, _coins = 0, _best = 0;
  LevelSpec _spec = specForLevel(1);
  List<List<int>> _hp = [];
  final List<_Ball> _balls = [];
  final List<_Laser> _lasers = [];
  int _score = 0, _combo = 1, _hearts = 3, _seconds = 0, _broken = 0;
  double _areaW = 380, _areaH = 520, _paddleX = 190, _phase = 0, _shake = 0;
  double _wideLeft = 0, _laserLeft = 0, _laserAcc = 0, _timeAcc = 0;
  bool _paused = false, _adBusy = false, _secondUsed = false, _launched = false;
  String _floatText = '', _loseReason = '';
  double _burstX = 190, _burstY = 200;
  int _floatSeq = 0;
  List<MoreGame> _moreGames = kMoreGames;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _ticker = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 16));
  DateTime _lastTick = DateTime.now();

  double get _paddleW => _wideLeft > 0 ? 132 : 88;
  double get _paddleY => _areaH - 42;
  int get _remaining => _hp.fold(0, (a, row) => a + row.where((h) => h > 0).length);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    MoreGamesService.instance.refresh().then((g) {
      if (mounted) setState(() => _moreGames = g);
    });
    PushService.instance.foregroundMessage.addListener(_onPush);
    _ticker.addListener(_tick);
    Future.delayed(const Duration(milliseconds: 2300), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
        _audio.startMusic();
      }
    });
  }

  void _onPush() {
    final m = PushService.instance.foregroundMessage.value;
    if (m == null || !mounted) return;
    _toast(pushToastText(title: m.notification?.title, body: m.notification?.body, data: m.data));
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
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive || s == AppLifecycleState.hidden) {
      _audio.pauseAll();
      if (_screen == _Screen.game && !_adBusy) setState(() => _paused = true);
    } else if (s == AppLifecycleState.resumed) {
      _audio.resume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _pulse.dispose(); _burst.dispose(); _ticker.dispose();
    super.dispose();
  }

  void _save() {
    _prefs?.setInt('unlocked', _unlocked);
    _prefs?.setInt('coins', _coins);
    _prefs?.setInt('best', _best);
    _prefs?.setBool('music', _audio.musicOn);
    _prefs?.setBool('sound', _audio.soundOn);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg), behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        duration: const Duration(seconds: 2)));
  }

  void _float(String t, double x, double y) {
    _floatText = t; _burstX = x; _burstY = y; _floatSeq++;
    _burst.forward(from: 0);
  }

  void _resetBall() {
    _balls..clear()..add(_Ball(_paddleX, _paddleY - 16, 0, 0));
    _launched = false;
  }

  void _startLevel(int level) {
    _spec = specForLevel(level);
    _hp = List.generate(_spec.rows, (r) => List.generate(_spec.cols, (c) => brickHp(level, r, c)));
    setState(() {
      _level = level; _screen = _Screen.game;
      _score = 0; _combo = 1; _hearts = 3; _broken = 0;
      _seconds = _spec.seconds; _paused = false; _secondUsed = false;
      _wideLeft = 0; _laserLeft = 0; _lasers.clear();
      _timeAcc = 0; _shake = 0; _paddleX = _areaW / 2;
      _resetBall();
    });
    _audio.play('click');
    Backend.instance.log('game_start', {'level': level});
    _lastTick = DateTime.now();
    _ticker.repeat();
  }

  void _launch() {
    if (_launched || _balls.isEmpty) return;
    final a = (_rng.nextDouble() - .5) * .7;
    _balls.first.vx = sin(a) * _spec.speed;
    _balls.first.vy = -cos(a) * _spec.speed;
    _launched = true;
    _audio.play('bounce');
  }

  void _hitBrick(int r, int c, double x, double y) {
    if (_hp[r][c] <= 0) return;
    _hp[r][c]--;
    if (_hp[r][c] > 0) { _audio.play('bounce'); return; }
    _broken++;
    final pts = brickScore(_combo);
    _float('+$pts', x, y - 18);
    _audio.play(_combo >= 3 ? 'combo' : 'brick');
    _combo = nextCombo(_combo, true);
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted && _screen == _Screen.game) setState(() => _score += pts);
    });
    if (_remaining == 0) _win();
  }

  void _tick() {
    if (_screen != _Screen.game || _paused || _adBusy) { _lastTick = DateTime.now(); return; }
    final now = DateTime.now();
    var dt = now.difference(_lastTick).inMilliseconds / 1000.0;
    _lastTick = now;
    if (dt <= 0 || dt > 0.1) dt = 0.016;
    setState(() {
      _phase += dt;
      if (_shake > 0) _shake = max(0, _shake - dt * 3);
      if (_wideLeft > 0) _wideLeft -= dt;
      if (_laserLeft > 0) {
        _laserLeft -= dt; _laserAcc += dt;
        if (_laserAcc > .38) {
          _laserAcc = 0;
          _lasers.add(_Laser(_paddleX - _paddleW / 2 + 8, _paddleY - 8));
          _lasers.add(_Laser(_paddleX + _paddleW / 2 - 8, _paddleY - 8));
          _audio.play('laser');
        }
      }
      _timeAcc += dt;
      if (_timeAcc >= 1) {
        _timeAcc -= 1; _seconds--;
        if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
        if (_seconds <= 0) { _lose('Time sesh! Brick baki chilo.'); return; }
      }
      if (!_launched && _balls.isNotEmpty) {
        _balls.first.x = _paddleX; _balls.first.y = _paddleY - 16; return;
      }
      const top = 54.0, bh = 24.0, gap = 5.0;
      final bw = (_areaW - 24 - gap * (_spec.cols - 1)) / _spec.cols;
      for (final l in _lasers) {
        l.y -= 520 * dt;
        final c = ((l.x - 12) / (bw + gap)).floor();
        final r = ((l.y - top) / (bh + gap)).floor();
        if (r >= 0 && r < _spec.rows && c >= 0 && c < _spec.cols && _hp[r][c] > 0) {
          l.done = true; _hitBrick(r, c, l.x, l.y);
          if (_screen != _Screen.game) return;
        }
        if (l.y < 30) l.done = true;
      }
      _lasers.removeWhere((l) => l.done);
      for (final b in List.of(_balls)) {
        for (var s = 0; s < 3; s++) {
          b.x += b.vx * dt / 3; b.y += b.vy * dt / 3;
          if (b.x < 14) { b.x = 14; b.vx = b.vx.abs(); }
          if (b.x > _areaW - 14) { b.x = _areaW - 14; b.vx = -b.vx.abs(); }
          if (b.y < 40) { b.y = 40; b.vy = b.vy.abs(); }
          if (b.vy > 0 && b.y > _paddleY - 14 && b.y < _paddleY + 16 &&
              (b.x - _paddleX).abs() < _paddleW / 2 + 8) {
            final off = (b.x - _paddleX) / (_paddleW / 2);
            b.vx = bounceVx(off, _spec.speed);
            b.vy = -sqrt(max(1, _spec.speed * _spec.speed - b.vx * b.vx));
            b.y = _paddleY - 15;
            _combo = nextCombo(_combo, false);
            _audio.play('bounce');
          }
          final c = ((b.x - 12) / (bw + gap)).floor();
          final r = ((b.y - top) / (bh + gap)).floor();
          if (r >= 0 && r < _spec.rows && c >= 0 && c < _spec.cols && _hp[r][c] > 0) {
            final bx = 12 + c * (bw + gap), by = top + r * (bh + gap);
            if (b.x > bx - 8 && b.x < bx + bw + 8 && b.y > by - 8 && b.y < by + bh + 8) {
              final dx = min((b.x - (bx - 8)).abs(), (b.x - (bx + bw + 8)).abs());
              final dy = min((b.y - (by - 8)).abs(), (b.y - (by + bh + 8)).abs());
              if (dx < dy) { b.vx = -b.vx; } else { b.vy = -b.vy; }
              _hitBrick(r, c, bx + bw / 2, by);
              if (_screen != _Screen.game) return;
              break;
            }
          }
        }
      }
      final before = _balls.length;
      _balls.removeWhere((b) => b.y > _areaH + 20);
      if (_balls.isEmpty && before > 0) {
        _hearts--; _shake = 1; _combo = 1;
        _audio.play(_hearts <= 0 ? 'lose' : 'wrong');
        _float('-1 ♥', _areaW / 2, _areaH - 90);
        if (_hearts <= 0) { _lose('Ball pore gelo!'); }
        else { _resetBall(); _toast('Ball gelo! Tap kore abar launch korun.'); }
      }
    });
  }

  void _win() {
    if (_screen != _Screen.game) return;
    _ticker.stop();
    _score += _seconds * 5 + _hearts * 100;
    _coins += 20 + _level;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _save(); _audio.play('win');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Neon Brick Breaker'});
    setState(() => _screen = _Screen.win);
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _ticker.stop(); _loseReason = why;
    if (_score > _best) _best = _score;
    _save(); _audio.play('lose');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Neon Brick Breaker'});
    setState(() => _screen = _Screen.lose);
  }

  void _nextLevel() {
    final next = _level + 1;
    if (_level % 10 == 0) { Ads.instance.showInterstitial(() => _startLevel(next)); }
    else { _startLevel(next); }
  }

  Future<void> _rewarded(String label, VoidCallback apply) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        apply(); _audio.play('power');
        _toast('$label peyechen!');
        _lastTick = DateTime.now();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun.');
        _lastTick = DateTime.now();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Stack(children: [
      const Positioned.fill(child: _NeonBackdrop()),
      SafeArea(child: Column(children: [
        Expanded(child: _body()),
        const BannerAdBox(),
      ])),
      if (_adBusy)
        const Positioned.fill(child: ColoredBox(
          color: Color(0x88000000),
          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 12),
            Text('TEST AD load hocche...', style: TextStyle(color: Colors.white, fontSize: 16)),
          ])),
        )),
    ]));
  }

  Widget _body() {
    switch (_screen) {
      case _Screen.splash: return _splash();
      case _Screen.home: return _home();
      case _Screen.howTo: return _howTo();
      case _Screen.game: return _game();
      case _Screen.win: return _end(true);
      case _Screen.lose: return _end(false);
      case _Screen.moreGames: return _moreGamesPage();
    }
  }

  Widget _logo(double size) => AnimatedBuilder(
      animation: _pulse,
      builder: (_, __) => Transform.scale(
          scale: 1 + _pulse.value * .04,
          child: Container(
              width: size, height: size,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size * .24),
                  boxShadow: [BoxShadow(color: _pink.withOpacity(.65), blurRadius: 34, spreadRadius: 3)]),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(size * .24),
                  child: Image.asset('assets/logo.png', fit: BoxFit.cover)))));

  Widget _title() => const Column(children: [
        Text('NEON BRICK', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: _pink, letterSpacing: 2, shadows: [Shadow(color: _pink, blurRadius: 22)])),
        Text('BREAKER', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: _lime, letterSpacing: 8, shadows: [Shadow(color: _lime, blurRadius: 22)])),
      ]);

  Widget _splash() => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _logo(150), const SizedBox(height: 22), _title(),
        const SizedBox(height: 26), const CircularProgressIndicator(color: _cyan),
      ]));

  Widget _pill(String t, IconData icon, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
          gradient: LinearGradient(colors: [c.withOpacity(.9), c.withOpacity(.55)]),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Colors.white.withOpacity(.5))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: Colors.white), const SizedBox(width: 6),
        Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      ]));

  Widget _bigButton(String t, Color c, VoidCallback onTap, {IconData? icon}) =>
      AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) => Transform.scale(
              scale: 1 + _pulse.value * .025,
              child: SizedBox(width: 252, height: 62,
                  child: ElevatedButton.icon(
                      onPressed: onTap,
                      icon: Icon(icon ?? Icons.play_arrow_rounded, size: 30),
                      label: Text(t, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 2)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: c, foregroundColor: Colors.white,
                          shadowColor: c, elevation: 14,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)))))));

  Widget _toggle(String label, IconData icon, bool on, VoidCallback tap) =>
      GestureDetector(
          onTap: tap,
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                  color: on ? _cyan.withOpacity(.28) : Colors.white10,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: on ? _cyan : Colors.white38)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: on ? _cyan : Colors.white54),
                const SizedBox(width: 6),
                Text('$label ${on ? "ON" : "OFF"}',
                    style: TextStyle(color: on ? Colors.white : Colors.white54, fontWeight: FontWeight.w700)),
              ])));

  Widget _home() => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill('$_coins', Icons.monetization_on, _gold),
          _pill('Best $_best', Icons.emoji_events, _violet),
        ]),
        const SizedBox(height: 16), _logo(128), const SizedBox(height: 14), _title(),
        const SizedBox(height: 8),
        const Text('Paddle drag korun • Ball diye sob brick bhangun!',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 15)),
        const SizedBox(height: 22),
        _bigButton('PLAY', _pink, () => _startLevel(_level)),
        const SizedBox(height: 14),
        Text('Level $_level', style: const TextStyle(color: _lime, fontSize: 18, fontWeight: FontWeight.w800)),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton.icon(
              onPressed: () => setState(() => _screen = _Screen.howTo),
              icon: const Icon(Icons.help_outline, color: _cyan),
              label: const Text('How to Play', style: TextStyle(color: Colors.white))),
          TextButton.icon(
              onPressed: () => setState(() => _screen = _Screen.moreGames),
              icon: const Icon(Icons.grid_view_rounded, color: _lime),
              label: const Text('More Games', style: TextStyle(color: Colors.white))),
        ]),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _toggle('Music', Icons.music_note, _audio.musicOn, () {
            setState(() => _audio.musicOn = !_audio.musicOn); _save();
            if (_audio.musicOn) { _audio.startMusic(); } else { _audio.music.pause(); }
          }),
          const SizedBox(width: 10),
          _toggle('Sound', Icons.volume_up, _audio.soundOn, () {
            setState(() => _audio.soundOn = !_audio.soundOn); _save();
          }),
        ]),
        const SizedBox(height: 18),
        const Align(alignment: Alignment.centerLeft,
            child: Text('Level Select', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
        const SizedBox(height: 8),
        GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8),
            itemCount: max(_unlocked, 12),
            itemBuilder: (_, i) {
              final lv = i + 1, open = lv <= _unlocked;
              return GestureDetector(
                  onTap: open ? () => _startLevel(lv) : null,
                  child: Container(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(colors: open
                              ? [_brickColors[i % 6], _brickColors[i % 6].withOpacity(.55)]
                              : [Colors.white12, Colors.white10]),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: open ? Colors.white54 : Colors.white24)),
                      alignment: Alignment.center,
                      child: Text(open ? '$lv' : '🔒',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))));
            }),
      ]));

  Widget _howTo() => Padding(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconButton(onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: Colors.white)),
          const Text('How to Play', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 14),
        for (final t in const [
          '👆 Screen-e drag kore paddle soran, tap kore ball launch korun.',
          '🧱 Ball brick-e lagle brick bhangbe. Kichu brick 2-4 hit lage.',
          '🔥 Porpor brick bhangale combo x5 porjonto score barbe.',
          '💔 Ball niche pore gele 1 heart jabe. 3 heart sesh = game over.',
          '⏱️ Time sesh howar age sob brick bhangun.',
          '🎁 Power-up: Wide Paddle, Multi Ball, Laser, Extra Life — rewarded TEST ad dekhe nin.',
        ])
          Padding(padding: const EdgeInsets.only(bottom: 14),
              child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.35))),
        const Spacer(),
        Center(child: _bigButton('PLAY', _pink, () => _startLevel(_level))),
      ]));

  Widget _game() => LayoutBuilder(builder: (context, box) {
        _areaW = box.maxWidth;
        _areaH = box.maxHeight - 150;
        _paddleX = _paddleX.clamp(_paddleW / 2, _areaW - _paddleW / 2);
        final total = _spec.bricks;
        return Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _pill('Lv $_level', Icons.flag, _violet),
                _pill('$_score', Icons.star, _gold),
                _pill('x$_combo', Icons.local_fire_department, _pink),
                _pill('${_seconds}s', Icons.timer, _seconds <= 10 ? Colors.red : _cyan),
              ])),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Text('♥' * _hearts.clamp(0, 5), style: const TextStyle(color: _pink, fontSize: 20)),
                const SizedBox(width: 10),
                Expanded(child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                        value: total == 0 ? 0 : _broken / total, minHeight: 10,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation(_lime)))),
                const SizedBox(width: 10),
                Text('$_broken/$total', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                IconButton(onPressed: () => setState(() => _paused = !_paused),
                    icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: Colors.white)),
              ])),
          Expanded(child: Stack(children: [
            GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  setState(() => _paddleX = d.localPosition.dx.clamp(_paddleW / 2, _areaW - _paddleW / 2));
                  _launch();
                },
                onHorizontalDragUpdate: (d) => setState(() =>
                    _paddleX = d.localPosition.dx.clamp(_paddleW / 2, _areaW - _paddleW / 2)),
                child: Transform.translate(
                    offset: Offset(sin(_phase * 70) * _shake * 7, 0),
                    child: CustomPaint(
                        size: Size(_areaW, _areaH),
                        painter: _BoardPainter(
                            hp: _hp, spec: _spec, balls: _balls, lasers: _lasers,
                            paddleX: _paddleX, paddleW: _paddleW, paddleY: _paddleY,
                            phase: _phase, launched: _launched)))),
            AnimatedBuilder(
                animation: _burst,
                builder: (_, __) => _floatText.isEmpty
                    ? const SizedBox.shrink()
                    : Positioned(
                        left: (_burstX - 40).clamp(0, _areaW - 80),
                        top: max(0, _burstY - _burst.value * 36),
                        child: Opacity(
                            opacity: 1 - _burst.value,
                            child: Text(_floatText, key: ValueKey(_floatSeq),
                                style: const TextStyle(color: _gold, fontSize: 24, fontWeight: FontWeight.w900,
                                    shadows: [Shadow(color: _pink, blurRadius: 12)]))))),
          ])),
          if (!_launched && !_paused)
            const Padding(padding: EdgeInsets.only(bottom: 2),
                child: Text('Tap kore ball launch korun!',
                    style: TextStyle(color: _lime, fontWeight: FontWeight.w800))),
          Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                _power('Wide', Icons.swap_horiz, _cyan, () => _wideLeft = 20),
                _power('Multi', Icons.bubble_chart, _lime, () {
                  if (_balls.isEmpty) return;
                  final b = _balls.first;
                  for (final a in [-0.6, 0.6]) {
                    _balls.add(_Ball(b.x, b.y, sin(a) * _spec.speed, -cos(a) * _spec.speed));
                  }
                  _launched = true;
                }),
                _power('Laser', Icons.flash_on, _pink, () => _laserLeft = 12),
                _power('+Life', Icons.favorite, _gold, () => _hearts = min(_hearts + 1, 5)),
              ])),
          if (_paused)
            Padding(padding: const EdgeInsets.only(bottom: 10),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _pill('Paused', Icons.pause_circle, _violet),
                  TextButton(onPressed: () => setState(() => _paused = false),
                      child: const Text('Resume', style: TextStyle(color: _lime))),
                  TextButton(onPressed: () { _ticker.stop(); setState(() => _screen = _Screen.home); },
                      child: const Text('Home', style: TextStyle(color: Colors.white))),
                ])),
        ]);
      });

  Widget _power(String label, IconData icon, Color c, VoidCallback apply) =>
      GestureDetector(
          onTap: () => _rewarded(label, () => setState(apply)),
          child: Container(
              width: 76, padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [c.withOpacity(.95), c.withOpacity(.5)]),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white54),
                  boxShadow: [BoxShadow(color: c.withOpacity(.55), blurRadius: 12)]),
              child: Column(children: [
                Icon(icon, color: Colors.white, size: 22),
                Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                const Text('▶ TEST AD', style: TextStyle(color: Colors.white70, fontSize: 9)),
              ])));

  Widget _end(bool win) => Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(win ? '🏆' : '💔', style: const TextStyle(fontSize: 64)),
            Text(win ? 'LEVEL CLEAR!' : 'GAME OVER',
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900,
                    color: win ? _lime : _pink,
                    shadows: [Shadow(color: win ? _lime : _pink, blurRadius: 20)])),
            if (win) Text('⭐' * (1 + (_hearts > 1 ? 1 : 0) + (_seconds > 20 ? 1 : 0)),
                style: const TextStyle(fontSize: 34)),
            if (!win) Text(_loseReason, style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 14),
            _pill('Score $_score', Icons.star, _gold),
            const SizedBox(height: 8),
            _pill('Best $_best  •  Coins $_coins', Icons.emoji_events, _violet),
            const SizedBox(height: 24),
            if (win) _bigButton('NEXT', _lime, _nextLevel, icon: Icons.skip_next_rounded),
            if (!win && !_secondUsed)
              _bigButton('2ND CHANCE', _pink, () => _rewarded('Second Chance', () {
                    _secondUsed = true; _hearts = 2; _seconds += 30;
                    _screen = _Screen.game; _resetBall();
                    _lastTick = DateTime.now(); _ticker.repeat();
                  }), icon: Icons.replay_circle_filled),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton.icon(onPressed: () => _startLevel(_level),
                  icon: const Icon(Icons.replay, color: _cyan),
                  label: const Text('Replay', style: TextStyle(color: Colors.white, fontSize: 17))),
              TextButton.icon(onPressed: () => setState(() => _screen = _Screen.home),
                  icon: const Icon(Icons.home, color: _lime),
                  label: const Text('Home', style: TextStyle(color: Colors.white, fontSize: 17))),
            ]),
          ])));

  Widget _moreGamesPage() => Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 10, 16, 6),
            child: Row(children: [
              IconButton(onPressed: () => setState(() => _screen = _Screen.home),
                  icon: const Icon(Icons.arrow_back, color: Colors.white)),
              const Text('More Games', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
              const Spacer(),
              _pill('${_moreGames.length} games', Icons.grid_view, _pink),
            ])),
        Expanded(child: GridView.builder(
            padding: const EdgeInsets.all(14),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .82),
            itemCount: _moreGames.length,
            itemBuilder: (_, i) {
              final g = _moreGames[i];
              return GestureDetector(
                  onTap: () async {
                    _audio.play('click');
                    if (!await launchUrl(Uri.parse(g.storeUrl), mode: LaunchMode.externalApplication)) {
                      _toast('Play Store khula jayni.');
                    }
                  },
                  child: Container(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [g.colors.first.withOpacity(.35), Colors.white10]),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: g.colors.first.withOpacity(.7))),
                      padding: const EdgeInsets.all(8),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.asset(g.logoAsset, width: 62, height: 62, fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Text(g.emoji, style: const TextStyle(fontSize: 40)))),
                        const SizedBox(height: 7),
                        Text(g.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                      ])));
            })),
      ]);
}

class _NeonBackdrop extends StatelessWidget {
  const _NeonBackdrop();
  @override
  Widget build(BuildContext context) => Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0xFF05010F), Color(0xFF160A33), Color(0xFF2A0A3D), Color(0xFF05010F)])),
      child: CustomPaint(painter: _GridPainter(), size: Size.infinite));
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = _violet.withOpacity(.16)..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 42) { canvas.drawLine(Offset(x, 0), Offset(x, size.height), p); }
    for (double y = 0; y < size.height; y += 42) { canvas.drawLine(Offset(0, y), Offset(size.width, y), p); }
    canvas.drawCircle(Offset(size.width * .85, size.height * .12), 130, Paint()..color = _pink.withOpacity(.10));
    canvas.drawCircle(Offset(size.width * .1, size.height * .8), 150, Paint()..color = _lime.withOpacity(.07));
  }
  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({required this.hp, required this.spec, required this.balls,
      required this.lasers, required this.paddleX, required this.paddleW,
      required this.paddleY, required this.phase, required this.launched});
  final List<List<int>> hp;
  final LevelSpec spec;
  final List<_Ball> balls;
  final List<_Laser> lasers;
  final double paddleX, paddleW, paddleY, phase;
  final bool launched;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 54.0, bh = 24.0, gap = 5.0;
    final bw = (size.width - 24 - gap * (spec.cols - 1)) / spec.cols;
    for (var r = 0; r < hp.length; r++) {
      for (var c = 0; c < hp[r].length; c++) {
        final h = hp[r][c];
        if (h <= 0) continue;
        final rect = Rect.fromLTWH(12 + c * (bw + gap), top + r * (bh + gap), bw, bh);
        final color = _brickColors[(r + c) % _brickColors.length];
        final rr = RRect.fromRectAndRadius(rect, const Radius.circular(7));
        canvas.drawRRect(rr, Paint()..color = color.withOpacity(.45)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
        canvas.drawRRect(rr, Paint()
          ..shader = LinearGradient(colors: [Colors.white.withOpacity(.85), color, color.withOpacity(.65)],
              begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(rect));
        canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = Colors.white.withOpacity(.75));
        if (h > 1) {
          final tp = TextPainter(
              text: TextSpan(text: '$h', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w900, fontSize: 13)),
              textDirection: TextDirection.ltr)..layout();
          tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));
        }
      }
    }
    for (final l in lasers) {
      canvas.drawLine(Offset(l.x, l.y), Offset(l.x, l.y + 20),
          Paint()..color = _pink..strokeWidth = 4..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
      canvas.drawLine(Offset(l.x, l.y), Offset(l.x, l.y + 20),
          Paint()..color = Colors.white..strokeWidth = 1.6..strokeCap = StrokeCap.round);
    }
    final pr = Rect.fromCenter(center: Offset(paddleX, paddleY), width: paddleW, height: 16);
    final prr = RRect.fromRectAndRadius(pr, const Radius.circular(99));
    canvas.drawRRect(prr, Paint()..color = _cyan.withOpacity(.55)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawRRect(prr, Paint()..shader = const LinearGradient(colors: [_lime, _cyan, _pink]).createShader(pr));
    canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(pr.left + 8, pr.top + 2.5, pr.width - 16, 5), const Radius.circular(99)),
        Paint()..color = Colors.white.withOpacity(.75));
    for (final b in balls) {
      for (var i = 1; i <= 4; i++) {
        canvas.drawCircle(Offset(b.x - b.vx * .012 * i, b.y - b.vy * .012 * i),
            9 - i * 1.6, Paint()..color = _pink.withOpacity(.28 - i * .05));
      }
      canvas.drawCircle(Offset(b.x, b.y), 13,
          Paint()..color = _pink.withOpacity(.55)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
      canvas.drawCircle(Offset(b.x, b.y), 9.5,
          Paint()..shader = const RadialGradient(colors: [Colors.white, _gold, _pink],
              center: Alignment(-.4, -.4)).createShader(Rect.fromCircle(center: Offset(b.x, b.y), radius: 10)));
    }
    if (!launched) {
      final tp = TextPainter(
          text: const TextSpan(text: '▲', style: TextStyle(color: _lime, fontSize: 18)),
          textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(paddleX - tp.width / 2, paddleY - 52 + sin(phase * 5) * 4));
    }
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => true;
}
