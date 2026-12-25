// Paper Plane Post — premium sky/white/coral one-tap flight.
// Splash -> Home -> How to Play -> Game -> Win/Lose, level select,
// More Games (50 logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Shield / Magnet / Slow Wind /
// +Life), fixed banner, interstitial every 10 levels, separate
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
import 'more_games.dart';
import 'plane.dart';
import 'push.dart';

const _skyTop = Color(0xFF2FA8FF);
const _skyMid = Color(0xFF7ED6FF);
const _skyLow = Color(0xFFE8F9FF);
const _coral = Color(0xFFFF5A6E);
const _ink = Color(0xFF123A5C);
const _gold = Color(0xFFFFB703);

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
      await music.setVolume(0.4);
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

enum _Kind { ring, cloud, letter, golden }

class _Ent {
  _Ent(this.kind, this.x, this.y);
  final _Kind kind;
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
  int _score = 0, _combo = 1, _hearts = 3, _ringsDone = 0, _seconds = 0;
  double _planeY = 220, _vy = 0, _areaH = 440, _areaW = 380;
  bool _holding = false, _paused = false, _adBusy = false;
  bool _shield = false, _magnet = false, _secondUsed = false;
  double _slowLeft = 0, _spawnIn = 0, _timeAcc = 0, _phase = 0, _shake = 0;
  double _burstX = 0, _burstY = 0;
  String _floatText = '', _loseReason = '';
  int _floatSeq = 0;
  final List<_Ent> _ents = [];
  List<MoreGame> _moreGames = kMoreGames;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _ticker = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 16));
  DateTime _lastTick = DateTime.now();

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
    _toast(pushToastText(
        title: m.notification?.title,
        body: m.notification?.body,
        data: m.data));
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
    if (s == AppLifecycleState.paused ||
        s == AppLifecycleState.inactive ||
        s == AppLifecycleState.hidden) {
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
    _pulse.dispose();
    _burst.dispose();
    _ticker.dispose();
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
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        duration: const Duration(seconds: 2)));
  }

  void _float(String t, double x, double y) {
    setState(() {
      _floatText = t;
      _burstX = x;
      _burstY = y;
      _floatSeq++;
    });
    _burst.forward(from: 0);
  }

  void _startLevel(int level) {
    _spec = specForLevel(level);
    setState(() {
      _level = level;
      _screen = _Screen.game;
      _score = 0;
      _combo = 1;
      _hearts = 3;
      _ringsDone = 0;
      _seconds = _spec.seconds;
      _planeY = _areaH / 2;
      _vy = 0;
      _holding = false;
      _paused = false;
      _shield = false;
      _magnet = false;
      _slowLeft = 0;
      _secondUsed = false;
      _ents.clear();
      _spawnIn = 0.4;
      _timeAcc = 0;
      _shake = 0;
    });
    _audio.play('whoosh');
    Backend.instance.log('game_start', {'level': level});
    _lastTick = DateTime.now();
    _ticker.repeat();
  }

  void _spawn() {
    final w = _areaW + 80;
    final ringY = 70 + _rng.nextDouble() * max(60, _areaH - 150);
    _ents.add(_Ent(_Kind.ring, w, ringY));
    if (_rng.nextDouble() < _spec.cloudChance) {
      var cy = 60 + _rng.nextDouble() * max(60, _areaH - 130);
      if ((cy - ringY).abs() < 115) cy = ringY > _areaH / 2 ? 70 : _areaH - 80;
      _ents.add(_Ent(_Kind.cloud, w + 135, cy));
    }
    if (_rng.nextDouble() < 0.55) {
      final golden = _rng.nextDouble() < 0.15;
      _ents.add(_Ent(golden ? _Kind.golden : _Kind.letter, w + 65,
          (ringY + (_rng.nextDouble() - .5) * 90).clamp(50, _areaH - 50)));
    }
  }

  void _tick() {
    if (_screen != _Screen.game || _paused || _adBusy) {
      _lastTick = DateTime.now();
      return;
    }
    final now = DateTime.now();
    var dt = now.difference(_lastTick).inMilliseconds / 1000.0;
    _lastTick = now;
    if (dt <= 0 || dt > 0.1) dt = 0.016;
    setState(() {
      _phase += dt;
      _timeAcc += dt;
      if (_timeAcc >= 1) {
        _timeAcc -= 1;
        _seconds--;
        if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
        if (_seconds <= 0) {
          _lose('Time sesh! Ring baki chilo.');
          return;
        }
      }
      if (_slowLeft > 0) _slowLeft -= dt;
      final wind = sin(_phase * 1.7) * _spec.wind;
      _vy += ((_holding ? -980 : 760) + wind) * dt;
      _vy = _vy.clamp(-340, 380);
      _planeY += _vy * dt;
      if (_shake > 0) _shake = max(0, _shake - dt * 3);
      if (_planeY < 34 || _planeY > _areaH - 30) {
        _planeY = _planeY.clamp(34, _areaH - 30);
        _vy = 0;
        _hurt('Matite / akashe dhakka!');
        if (_screen != _Screen.game) return;
      }
      final speed = _spec.speed * (_slowLeft > 0 ? 0.45 : 1);
      _spawnIn -= dt;
      if (_spawnIn <= 0) {
        _spawn();
        _spawnIn = 240 / speed;
      }
      const planeX = 92.0;
      for (final e in _ents) {
        e.x -= speed * dt;
        if (e.done) continue;
        if (e.kind == _Kind.ring &&
            e.x < planeX &&
            e.x > planeX - speed * dt - 4) {
          e.done = true;
          final radius = _spec.ringRadius * (_magnet ? 1.25 : 1);
          if (throughRing(_planeY, e.y, radius)) {
            _ringsDone++;
            final pts = ringScore(_combo);
            _float('+$pts', planeX + 30, e.y - 30);
            _audio.play(_combo >= 3 ? 'combo' : 'ring');
            Future.delayed(const Duration(milliseconds: 180), () {
              if (mounted && _screen == _Screen.game) {
                setState(() => _score += pts);
              }
            });
            _combo = nextCombo(_combo, true);
            if (_ringsDone >= _spec.rings) {
              _win();
              return;
            }
          } else {
            _combo = nextCombo(_combo, false);
            _hurt('Ring miss!');
            if (_screen != _Screen.game) return;
          }
        } else if (e.kind == _Kind.cloud &&
            (e.x - planeX).abs() < 44 &&
            (e.y - _planeY).abs() < 40) {
          e.done = true;
          _combo = nextCombo(_combo, false);
          _hurt('Jhorer megh-e dhakka!');
          if (_screen != _Screen.game) return;
        } else if ((e.kind == _Kind.letter || e.kind == _Kind.golden) &&
            (e.x - planeX).abs() < (_magnet ? 110 : 46) &&
            (e.y - _planeY).abs() < (_magnet ? 110 : 46)) {
          e.done = true;
          final pts = letterScore(e.kind == _Kind.golden);
          _score += pts;
          _float('+$pts', e.x, e.y - 24);
          _audio.play('letter');
        }
      }
      _ents.removeWhere((e) => e.x < -90);
    });
  }

  void _hurt(String why) {
    if (_shield) {
      _shield = false;
      _audio.play('shield');
      _float('SHIELD!', 120, _planeY - 44);
      _toast('Shield banchiye dilo!');
      return;
    }
    _hearts--;
    _shake = 1;
    _audio.play(_hearts <= 0 ? 'crash' : 'wrong');
    _float('-1 ♥', 120, _planeY - 44);
    if (_hearts <= 0) _lose(why);
  }

  void _win() {
    _ticker.stop();
    _score += _seconds * 5 + _hearts * 100;
    _coins += 20 + _level;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _save();
    _audio.play('win');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Paper Plane Post'});
    setState(() => _screen = _Screen.win);
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _ticker.stop();
    _loseReason = why;
    if (_score > _best) _best = _score;
    _save();
    _audio.play('lose');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    PushService.instance.updateProfile(
        {'score': _best, 'level': _level, 'game': 'Paper Plane Post'});
    setState(() => _screen = _Screen.lose);
  }

  void _nextLevel() {
    final next = _level + 1;
    if (_level % 10 == 0) {
      Ads.instance.showInterstitial(() => _startLevel(next));
    } else {
      _startLevel(next);
    }
  }

  Future<void> _rewarded(String label, VoidCallback apply) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        apply();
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
    return Scaffold(
        body: Stack(children: [
      const Positioned.fill(child: _SkyBackdrop()),
      SafeArea(
          child: Column(children: [
        Expanded(child: _body()),
        const BannerAdBox(),
      ])),
      if (_adBusy)
        const Positioned.fill(
            child: ColoredBox(
          color: Color(0x88000000),
          child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 12),
            Text('TEST AD load hocche...',
                style: TextStyle(color: Colors.white, fontSize: 16)),
          ])),
        )),
    ]));
  }

  Widget _body() {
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
        return _end(true);
      case _Screen.lose:
        return _end(false);
      case _Screen.moreGames:
        return _moreGamesPage();
    }
  }

  Widget _logo(double size) => AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Transform.translate(
          offset: Offset(0, -6 * _pulse.value), child: child),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * .24),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x550B4F7A),
                  blurRadius: 24,
                  offset: Offset(0, 10))
            ]),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(size * .24),
            child: Image.asset('assets/logo.png', fit: BoxFit.cover)),
      ));
  Widget _title() => const Column(children: [
        Text('PAPER PLANE',
            style: TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                shadows: [
                  Shadow(
                      color: Color(0x660B4F7A),
                      blurRadius: 8,
                      offset: Offset(0, 3))
                ])),
        Text('POST ✉',
            style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w900,
                color: _gold,
                letterSpacing: 6,
                shadows: [
                  Shadow(
                      color: Color(0x660B4F7A),
                      blurRadius: 8,
                      offset: Offset(0, 3))
                ])),
      ]);
  Widget _splash() => Center(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        _logo(170),
        const SizedBox(height: 22),
        _title(),
        const SizedBox(height: 18),
        const CircularProgressIndicator(color: Colors.white),
      ]));
  Widget _pill(IconData icon, String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xEEFFFFFF), Color(0xCCFFFFFF)]),
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
                color: Color(0x330B4F7A), blurRadius: 8, offset: Offset(0, 3))
          ]),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: _coral),
        const SizedBox(width: 5),
        Text(text,
            style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
      ]));
  Widget _bigButton(String label, IconData icon, VoidCallback onTap) =>
      AnimatedBuilder(
          animation: _pulse,
          builder: (_, child) =>
              Transform.scale(scale: 1 + _pulse.value * .03, child: child),
          child: GestureDetector(
              onTap: () {
                _audio.play('click');
                onTap();
              },
              child: Container(
                  width: 270,
                  padding: const EdgeInsets.symmetric(vertical: 17),
                  decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [_coral, Color(0xFFFF8A3D)]),
                      borderRadius: BorderRadius.circular(32),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x66B63A4A),
                            blurRadius: 18,
                            offset: Offset(0, 8))
                      ],
                      border: Border.all(color: Colors.white, width: 2.5)),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, color: Colors.white, size: 30),
                        const SizedBox(width: 10),
                        Text(label,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 25,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2)),
                      ]))));
  Widget _smallButton(String label, IconData icon, VoidCallback onTap) =>
      GestureDetector(
          onTap: () {
            _audio.play('click');
            onTap();
          },
          child: Container(
              width: 260,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                  color: const Color(0xE6FFFFFF),
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x330B4F7A),
                        blurRadius: 10,
                        offset: Offset(0, 4))
                  ]),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: _ink),
                const SizedBox(width: 8),
                Text(label,
                    style: const TextStyle(
                        color: _ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
              ])));
  Widget _toggle(String label, IconData icon, bool on, VoidCallback tap) =>
      GestureDetector(
          onTap: tap,
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                  color: on ? const Color(0xFF1DB954) : const Color(0x99FFFFFF),
                  borderRadius: BorderRadius.circular(22)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: on ? Colors.white : _ink),
                const SizedBox(width: 6),
                Text('$label ${on ? "ON" : "OFF"}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: on ? Colors.white : _ink)),
              ])));
  Widget _home() => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill(Icons.monetization_on, '$_coins'),
          _pill(Icons.emoji_events, 'Best $_best'),
        ]),
        const SizedBox(height: 16),
        _logo(150),
        const SizedBox(height: 14),
        _title(),
        const SizedBox(height: 8),
        Text('Level $_level  •  ${_spec.rings} ring par korun!',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                shadows: [Shadow(color: Color(0x660B4F7A), blurRadius: 6)])),
        const SizedBox(height: 18),
        _bigButton('PLAY', Icons.flight, () => _startLevel(_level)),
        const SizedBox(height: 12),
        _smallButton('Level Select', Icons.grid_view, _levelSelect),
        const SizedBox(height: 10),
        _smallButton('How to Play', Icons.help_outline,
            () => setState(() => _screen = _Screen.howTo)),
        const SizedBox(height: 10),
        _smallButton('More Games', Icons.apps,
            () => setState(() => _screen = _Screen.moreGames)),
        const SizedBox(height: 16),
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
      ]));
  void _levelSelect() {
    showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (_) => Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Level Select ∞',
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w900, color: _ink)),
              const SizedBox(height: 12),
              SizedBox(
                  height: 300,
                  child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 5,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10),
                      itemCount: max(_unlocked + 10, 30),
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
                                            ? const [_skyTop, Color(0xFF1466D6)]
                                            : const [
                                                Color(0xFFD7E6F2),
                                                Color(0xFFB9CFE2)
                                              ]),
                                    borderRadius: BorderRadius.circular(16)),
                                child: Center(
                                    child: Text(open ? '$lv' : '🔒',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 17)))));
                      })),
            ])));
  }

  Widget _howTo() => SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(children: [
        _logo(96),
        const SizedBox(height: 14),
        const Text('How to Play',
            style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w900,
                color: Colors.white)),
        const SizedBox(height: 16),
        Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
                color: const Color(0xF2FFFFFF),
                borderRadius: BorderRadius.circular(24)),
            child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      '✈ Screen chepe dhorle plane upore uthbe, chere dile niche nambe.',
                      style:
                          TextStyle(fontSize: 16, height: 1.45, color: _ink)),
                  SizedBox(height: 10),
                  Text(
                      '⭕ Sonali ring-er majh diye par hon — combo score barbe x5 porjonto!',
                      style:
                          TextStyle(fontSize: 16, height: 1.45, color: _ink)),
                  SizedBox(height: 10),
                  Text(
                      '✉ Chithi collect korun bonus point-er jonno. Sonali chithi = 150!',
                      style:
                          TextStyle(fontSize: 16, height: 1.45, color: _ink)),
                  SizedBox(height: 10),
                  Text(
                      '⛈ Jhorer megh, ring miss ba matite dhakka = 1 heart sesh. 3 heart ache.',
                      style:
                          TextStyle(fontSize: 16, height: 1.45, color: _ink)),
                  SizedBox(height: 10),
                  Text(
                      '🎁 Shield / Magnet / Slow Wind / +Life — rewarded TEST ad dekhe nin.',
                      style:
                          TextStyle(fontSize: 16, height: 1.45, color: _ink)),
                ])),
        const SizedBox(height: 18),
        _bigButton('PLAY', Icons.flight, () => _startLevel(_level)),
        const SizedBox(height: 10),
        _smallButton(
            'Home', Icons.home, () => setState(() => _screen = _Screen.home)),
      ]));
  Widget _hudChip(IconData icon, String text, {Color color = _ink}) =>
      Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: const Color(0xE6FFFFFF),
              borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 4),
            Text(text,
                style: TextStyle(fontWeight: FontWeight.w900, color: color)),
          ]));
  Widget _power(String label, IconData icon, VoidCallback tap,
          {bool active = false}) =>
      Expanded(
          child: GestureDetector(
              onTap: tap,
              child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: active
                              ? const [Color(0xFF1DB954), Color(0xFF0E7A38)]
                              : const [Color(0xFF7C4DFF), Color(0xFF4527A0)]),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white, width: 1.6),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x440B4F7A),
                            blurRadius: 8,
                            offset: Offset(0, 4))
                      ]),
                  child: Column(children: [
                    Icon(icon, color: Colors.white, size: 21),
                    Text(label,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800)),
                    const Text('▶ TEST AD',
                        style: TextStyle(
                            color: Color(0xFFFFE082),
                            fontSize: 9,
                            fontWeight: FontWeight.w800)),
                  ]))));
  Widget _game() => Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _hudChip(Icons.star, '$_score',
                      color: const Color(0xFFB77900)),
                  _hudChip(
                      Icons.favorite, List.filled(max(_hearts, 0), '♥').join(),
                      color: _coral),
                  _hudChip(Icons.timer, '${_seconds}s',
                      color: _seconds <= 10 ? _coral : _ink),
                  GestureDetector(
                      onTap: () => setState(() => _paused = !_paused),
                      child: _hudChip(
                          _paused ? Icons.play_arrow : Icons.pause, '')),
                ])),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Text(
                  'Level $_level  Ring $_ringsDone/${_spec.rings}  Combo x$_combo',
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      shadows: [
                        Shadow(color: Color(0x660B4F7A), blurRadius: 5)
                      ])),
              const SizedBox(width: 10),
              Expanded(
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                          value: _ringsDone / _spec.rings,
                          minHeight: 10,
                          backgroundColor: const Color(0x66FFFFFF),
                          color: _gold))),
            ])),
        const SizedBox(height: 6),
        Expanded(child: LayoutBuilder(builder: (_, c) {
          _areaW = c.maxWidth;
          _areaH = c.maxHeight;
          return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => _holding = true,
              onTapUp: (_) => _holding = false,
              onTapCancel: () => _holding = false,
              onLongPressStart: (_) => _holding = true,
              onLongPressEnd: (_) => _holding = false,
              child: Stack(children: [
                Positioned.fill(
                    child: Transform.translate(
                        offset: Offset(sin(_phase * 60) * 5 * _shake, 0),
                        child: CustomPaint(
                            painter: _FlightPainter(
                                planeY: _planeY,
                                vy: _vy,
                                ents: _ents,
                                ringRadius: _spec.ringRadius,
                                phase: _phase,
                                shield: _shield,
                                holding: _holding)))),
                if (_floatText.isNotEmpty)
                  Positioned(
                      left: _burstX,
                      top: _burstY,
                      child: AnimatedBuilder(
                          key: ValueKey(_floatSeq),
                          animation: _burst,
                          builder: (_, __) => Opacity(
                              opacity: 1 - _burst.value,
                              child: Transform.translate(
                                  offset: Offset(0, -42 * _burst.value),
                                  child: Text(_floatText,
                                      style: const TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w900,
                                          color: _gold,
                                          shadows: [
                                            Shadow(
                                                color: Color(0x880B4F7A),
                                                blurRadius: 6)
                                          ])))))),
                if (_paused)
                  Positioned.fill(
                      child: ColoredBox(
                          color: const Color(0x660B2B45),
                          child: Center(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                const Text('PAUSED',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 34,
                                        fontWeight: FontWeight.w900)),
                                const SizedBox(height: 14),
                                _bigButton('RESUME', Icons.play_arrow, () {
                                  setState(() => _paused = false);
                                  _lastTick = DateTime.now();
                                }),
                                const SizedBox(height: 10),
                                _smallButton('Home', Icons.home, () {
                                  _ticker.stop();
                                  setState(() => _screen = _Screen.home);
                                }),
                              ])))),
              ]));
        })),
        Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            child: Row(children: [
              _power(
                  'Shield',
                  Icons.shield,
                  () =>
                      _rewarded('Shield', () => setState(() => _shield = true)),
                  active: _shield),
              _power(
                  'Magnet',
                  Icons.explore,
                  () =>
                      _rewarded('Magnet', () => setState(() => _magnet = true)),
                  active: _magnet),
              _power(
                  'Slow Wind',
                  Icons.air,
                  () => _rewarded('Slow Wind', () {
                        setState(() => _slowLeft = 10);
                        _audio.play('slow');
                      }),
                  active: _slowLeft > 0),
              _power('+Life', Icons.favorite,
                  () => _rewarded('+Life', () => setState(() => _hearts++))),
            ])),
      ]);
  Widget _end(bool won) {
    final stars = !won ? 0 : (_hearts >= 3 ? 3 : (_hearts == 2 ? 2 : 1));
    return SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(children: [
          const SizedBox(height: 18),
          _logo(120),
          const SizedBox(height: 16),
          Text(won ? 'DELIVERED! 🎉' : 'CRASHED!',
              style: const TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  shadows: [Shadow(color: Color(0x660B4F7A), blurRadius: 8)])),
          if (!won)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_loseReason,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700))),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              Icon(Icons.star,
                  size: i == 1 ? 58 : 44,
                  color: i < stars ? _gold : const Color(0x88FFFFFF)),
          ]),
          const SizedBox(height: 14),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              decoration: BoxDecoration(
                  color: const Color(0xF2FFFFFF),
                  borderRadius: BorderRadius.circular(22)),
              child: Text(
                  'Score $_score   •   Ring $_ringsDone/${_spec.rings}\nBest $_best   •   Coins $_coins',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                      height: 1.5))),
          const SizedBox(height: 20),
          if (won)
            _bigButton('NEXT', Icons.arrow_forward, _nextLevel)
          else if (!_secondUsed)
            _bigButton('2ND CHANCE', Icons.replay, () {
              _rewarded('Second Chance', () {
                setState(() {
                  _secondUsed = true;
                  _hearts = 2;
                  _seconds = max(_seconds, 30);
                  _screen = _Screen.game;
                  _paused = false;
                  _ents.clear();
                  _planeY = _areaH / 2;
                  _vy = 0;
                });
                _lastTick = DateTime.now();
                _ticker.repeat();
              });
            }),
          const SizedBox(height: 10),
          _smallButton('Replay', Icons.refresh, () => _startLevel(_level)),
          const SizedBox(height: 10),
          _smallButton(
              'Home', Icons.home, () => setState(() => _screen = _Screen.home)),
        ]));
  }

  Widget _moreGamesPage() => Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(children: [
              GestureDetector(
                  onTap: () => setState(() => _screen = _Screen.home),
                  child: _hudChip(Icons.arrow_back, 'Home')),
              const SizedBox(width: 12),
              const Text('More Games',
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Color(0x660B4F7A), blurRadius: 6)
                      ])),
            ])),
        Expanded(
            child: GridView.builder(
                padding: const EdgeInsets.all(14),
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
                          await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                        }
                      },
                      child: Container(
                          decoration: BoxDecoration(
                              color: const Color(0xF2FFFFFF),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: const [
                                BoxShadow(
                                    color: Color(0x330B4F7A),
                                    blurRadius: 10,
                                    offset: Offset(0, 5))
                              ]),
                          padding: const EdgeInsets.all(8),
                          child: Column(children: [
                            Expanded(
                                child: ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: Image.asset(g.logoAsset,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                            decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                    colors: g.colors)),
                                            child: Icon(
                                                kMoreGameSymbols[g.name] ??
                                                    Icons.sports_esports,
                                                color: Colors.white,
                                                size: 42))))),
                            const SizedBox(height: 6),
                            Text(g.name,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _ink)),
                          ])));
                })),
      ]);
}

class _SkyBackdrop extends StatelessWidget {
  const _SkyBackdrop();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
      decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_skyTop, _skyMid, _skyLow])),
      child:
          CustomPaint(painter: _BackdropPainter(), child: SizedBox.expand()));
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final sun = Offset(size.width - 62, 78);
    canvas.drawCircle(sun, 58, Paint()..color = const Color(0x44FFD54F));
    canvas.drawCircle(sun, 38, Paint()..color = const Color(0xFFFFD54F));
    canvas.drawCircle(
        sun.translate(-10, -10), 14, Paint()..color = const Color(0x88FFFFFF));
    final cloud = Paint()..color = const Color(0xB3FFFFFF);
    for (final (x, y, s) in [
      (60.0, 110.0, 1.0),
      (250.0, 70.0, .7),
      (150.0, 190.0, .55),
      (330.0, 210.0, .8),
      (40.0, 300.0, .6)
    ]) {
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 110 * s, height: 38 * s),
          cloud);
      canvas.drawCircle(Offset(x - 24 * s, y - 10 * s), 24 * s, cloud);
      canvas.drawCircle(Offset(x + 22 * s, y - 13 * s), 28 * s, cloud);
    }
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height - 70)
      ..quadraticBezierTo(size.width * .3, size.height - 130, size.width * .55,
          size.height - 74)
      ..quadraticBezierTo(
          size.width * .8, size.height - 30, size.width, size.height - 84)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF7ED491));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _FlightPainter extends CustomPainter {
  const _FlightPainter(
      {required this.planeY,
      required this.vy,
      required this.ents,
      required this.ringRadius,
      required this.phase,
      required this.shield,
      required this.holding});
  final double planeY, vy, ringRadius, phase;
  final List<_Ent> ents;
  final bool shield, holding;
  @override
  void paint(Canvas canvas, Size size) {
    final streak = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 9; i++) {
      final y = (i * 67.0 + 30) % size.height;
      final x = size.width - ((phase * 260 + i * 97) % (size.width + 120));
      canvas.drawLine(Offset(x, y), Offset(x + 42, y), streak);
    }
    for (final e in ents) {
      if (e.done && e.kind != _Kind.ring) continue;
      switch (e.kind) {
        case _Kind.ring:
          _ring(canvas, e);
        case _Kind.cloud:
          _storm(canvas, e);
        case _Kind.letter:
          _envelope(canvas, e, false);
        case _Kind.golden:
          _envelope(canvas, e, true);
      }
    }
    _plane(canvas, Offset(92, planeY));
  }

  void _ring(Canvas canvas, _Ent e) {
    canvas.drawCircle(
        Offset(e.x, e.y),
        ringRadius,
        Paint()
          ..color = Color(e.done ? 0xFF69F0AE : 0xFFFFD54F).withOpacity(.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 20);
    canvas.drawCircle(
        Offset(e.x, e.y),
        ringRadius,
        Paint()
          ..shader = const LinearGradient(
                  colors: [Color(0xFFFFE082), _gold, Color(0xFFFF8F00)])
              .createShader(
                  Rect.fromCircle(center: Offset(e.x, e.y), radius: ringRadius))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11);
    final spark = Paint()..color = Colors.white;
    for (var i = 0; i < 6; i++) {
      final a = phase * 2 + i * pi / 3;
      canvas.drawCircle(
          Offset(e.x + cos(a) * ringRadius, e.y + sin(a) * ringRadius),
          3.2,
          spark);
    }
  }

  void _storm(Canvas canvas, _Ent e) {
    final c = Offset(e.x, e.y + sin(phase * 3 + e.x * .02) * 4);
    final dark = Paint()..color = const Color(0xFF455A75);
    final mid = Paint()..color = const Color(0xFF607D9B);
    canvas.drawOval(Rect.fromCenter(center: c, width: 104, height: 52), dark);
    canvas.drawCircle(c.translate(-26, -14), 27, mid);
    canvas.drawCircle(c.translate(22, -18), 32, mid);
    canvas.drawCircle(c.translate(2, -8), 30, dark);
    final eye = Paint()..color = Colors.white;
    canvas.drawCircle(c.translate(-12, -4), 6, eye);
    canvas.drawCircle(c.translate(14, -4), 6, eye);
    final pupil = Paint()..color = _ink;
    canvas.drawCircle(c.translate(-12, -3), 3, pupil);
    canvas.drawCircle(c.translate(14, -3), 3, pupil);
    final bolt = Path()
      ..moveTo(c.dx + 4, c.dy + 22)
      ..lineTo(c.dx - 8, c.dy + 48)
      ..lineTo(c.dx + 2, c.dy + 48)
      ..lineTo(c.dx - 6, c.dy + 72)
      ..lineTo(c.dx + 16, c.dy + 42)
      ..lineTo(c.dx + 6, c.dy + 42)
      ..close();
    canvas.drawPath(bolt, Paint()..color = const Color(0xFFFFD54F));
  }

  void _envelope(Canvas canvas, _Ent e, bool golden) {
    canvas.save();
    canvas.translate(e.x, e.y + sin(phase * 4 + e.x * .03) * 5);
    canvas.rotate(sin(phase * 3 + e.x * .02) * .16);
    final rect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-26, -18, 52, 36), const Radius.circular(7));
    canvas.drawRRect(
        rect,
        Paint()
          ..shader = LinearGradient(
                  colors: golden
                      ? const [Color(0xFFFFE082), _gold]
                      : const [Colors.white, Color(0xFFFFE3E8)])
              .createShader(rect.outerRect));
    final flap = Path()
      ..moveTo(-26, -18)
      ..lineTo(0, 4)
      ..lineTo(26, -18)
      ..close();
    canvas.drawPath(
        flap, Paint()..color = golden ? const Color(0xFFFF8F00) : _coral);
    canvas.drawCircle(
        const Offset(0, 3), 7, Paint()..color = golden ? Colors.white : _gold);
    canvas.restore();
  }

  void _plane(Canvas canvas, Offset c) {
    if (shield) {
      canvas.drawCircle(c, 52, Paint()..color = const Color(0x5538E1FF));
      canvas.drawCircle(
          c,
          52,
          Paint()
            ..color = const Color(0xFF38E1FF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
    }
    final trail = Paint()
      ..color = const Color(0x99FFFFFF)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final x = c.dx - 42 - i * 24 - (phase * 90 % 24);
      canvas.drawLine(Offset(x, c.dy + 10 + i * 3),
          Offset(x + 16, c.dy + 10 + i * 3), trail);
    }
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate((vy / 900).clamp(-.42, .5));
    final body = Path()
      ..moveTo(48, 0)
      ..lineTo(-40, -26)
      ..lineTo(-18, 2)
      ..lineTo(-36, 28)
      ..close();
    canvas.drawPath(body.shift(const Offset(4, 8)),
        Paint()..color = const Color(0x330B4F7A));
    canvas.drawPath(
        body,
        Paint()
          ..shader = const LinearGradient(
                  colors: [Colors.white, Color(0xFFD9F2FF), Color(0xFF9AD6F5)])
              .createShader(const Rect.fromLTWH(-40, -26, 88, 54)));
    final fold = Path()
      ..moveTo(48, 0)
      ..lineTo(-18, 2)
      ..lineTo(-36, 28)
      ..close();
    canvas.drawPath(fold, Paint()..color = const Color(0xFFFF8A9A));
    final stripe = Path()
      ..moveTo(48, 0)
      ..lineTo(-40, -26)
      ..lineTo(-30, -14)
      ..close();
    canvas.drawPath(stripe, Paint()..color = _coral);
    canvas.drawCircle(const Offset(8, -4), 5, Paint()..color = _gold);
    canvas.drawCircle(const Offset(18, -6), 4.5, Paint()..color = _ink);
    canvas.drawCircle(
        const Offset(19.5, -7.5), 1.6, Paint()..color = Colors.white);
    canvas.restore();
    if (holding) {
      canvas.drawCircle(
          c.translate(-30, 30), 7, Paint()..color = const Color(0x88FFFFFF));
    }
  }

  @override
  bool shouldRepaint(covariant _FlightPainter old) => true;
}
