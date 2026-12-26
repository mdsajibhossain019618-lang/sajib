// Firefly Forest — premium deep-teal / firefly-yellow / violet twilight.
// Splash -> Home -> How to Play -> Game -> Win/Lose, level select,
// More Games (50 real logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Replay / Hint / Slow / +Life),
// fixed banner, interstitial every 10 levels, separate Music/Sound
// toggles, background-e gele music+sfx+timer pause. Dashboard nai app-e.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ads.dart';
import 'backend.dart';
import 'firefly.dart';
import 'more_games.dart';
import 'push.dart';

const _teal = Color(0xFF0E4D4E);
const _glow = Color(0xFFFFE066);
const _violet = Color(0xFF7B5EA7);
const _cream = Color(0xFFFFF6D8);
const _rose = Color(0xFFFF7B9C);
const _mint = Color(0xFF5EEAD4);
const _spots = [
  Offset(.16, .14), Offset(.50, .08), Offset(.84, .15),
  Offset(.28, .38), Offset(.70, .36), Offset(.12, .62),
  Offset(.46, .60), Offset(.86, .64), Offset(.52, .86),
];
const _levelColors = [_mint, _glow, _rose, _violet, Color(0xFF60A5FA), Color(0xFFF59E0B)];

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
      await music.setVolume(0.34);
      if (musicOn) await music.play();
    } catch (_) {}
  }
  Future<void> play(String n) async {
    if (!soundOn) return;
    try { await sfx.setAsset('assets/audio/$n.wav'); await sfx.play(); } catch (_) {}
  }
  Future<void> pauseAll() async { try { await music.pause(); await sfx.pause(); } catch (_) {} }
  Future<void> resume() async { if (musicOn && _started) { try { await music.play(); } catch (_) {} } }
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
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _level = 1, _unlocked = 1, _coins = 0, _best = 0;
  LevelSpec _spec = specForLevel(1);
  List<int> _sequence = [];
  int _score = 0, _combo = 1, _seconds = 0, _hearts = 3, _pos = 0;
  int? _lit, _hint, _shake;
  bool _watching = false, _paused = false, _adBusy = false, _secondUsed = false, _slow = false;
  String _floatText = '', _loseReason = '';
  int _floatSeq = 0, _playToken = 0;
  List<MoreGame> _moreGames = kMoreGames;
  Timer? _timer;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _drift = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 3400))..repeat();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    MoreGamesService.instance.refresh().then((g) { if (mounted) setState(() => _moreGames = g); });
    PushService.instance.foregroundMessage.addListener(_onPush);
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
      _playToken++;
      if (_screen == _Screen.game && !_adBusy) setState(() { _paused = true; _watching = false; _lit = null; });
    } else if (s == AppLifecycleState.resumed) {
      _audio.resume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _pulse.dispose(); _burst.dispose(); _drift.dispose();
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

  void _float(String t) { _floatText = t; _floatSeq++; _burst.forward(from: 0); }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy || _watching) return;
      setState(() => _seconds--);
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh! Jonaki sequence baki chilo.');
    });
  }

  void _startLevel(int level) {
    _spec = specForLevel(level);
    setState(() {
      _level = level; _screen = _Screen.game;
      _sequence = makeSequence(level, _spec.fireflies, _spec.sequence);
      _score = 0; _combo = 1; _hearts = 3; _pos = 0;
      _seconds = _spec.seconds;
      _lit = _hint = _shake = null;
      _paused = false; _secondUsed = false; _slow = false;
    });
    _audio.play('click');
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
    _playSequence();
  }

  Future<void> _playSequence() async {
    final token = ++_playToken;
    setState(() { _watching = true; _pos = 0; _hint = null; });
    await Future.delayed(const Duration(milliseconds: 650));
    final step = _slow ? (_spec.stepMs * 1.7).round() : _spec.stepMs;
    for (final idx in _sequence) {
      if (!mounted || token != _playToken || _screen != _Screen.game) return;
      setState(() => _lit = idx);
      _audio.play('select');
      await Future.delayed(Duration(milliseconds: (step * .62).round()));
      if (!mounted || token != _playToken) return;
      setState(() => _lit = null);
      await Future.delayed(Duration(milliseconds: (step * .38).round()));
    }
    if (!mounted || token != _playToken) return;
    setState(() => _watching = false);
    _toast('Ekhon apnar pala — eki order-e tap korun!');
  }

  void _tapFly(int i) {
    if (_paused || _adBusy || _watching || _screen != _Screen.game) return;
    if (i == _sequence[_pos]) {
      setState(() { _lit = i; _hint = null; });
      _audio.play(_combo >= 3 ? 'combo' : 'pour');
      final pts = tapScore(_combo);
      Future.delayed(const Duration(milliseconds: 260), () {
        if (!mounted || _screen != _Screen.game) return;
        setState(() { _lit = null; _score += pts; _pos++; _combo = nextCombo(_combo, true); });
        _float('+$pts ✨');
        if (_pos >= _sequence.length) _win();
      });
    } else {
      setState(() { _shake = i; _hearts--; _combo = 1; _pos = 0; });
      _audio.play('wrong');
      _toast('Bhul jonaki! Sequence abar dekhe nin.');
      Future.delayed(const Duration(milliseconds: 450), () {
        if (!mounted) return;
        setState(() => _shake = null);
        if (_hearts <= 0) { _lose('Heart sesh! Jonaki gulo ude gelo.'); }
        else if (_screen == _Screen.game) { _playSequence(); }
      });
    }
  }

  void _win() {
    if (_screen != _Screen.game) return;
    _timer?.cancel(); _playToken++;
    _score += _seconds * 3 + _hearts * 50;
    _coins += 20 + _level;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _save(); _audio.play('win');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Firefly Forest'});
    setState(() => _screen = _Screen.win);
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _timer?.cancel(); _playToken++; _loseReason = why;
    if (_score > _best) _best = _score;
    _save(); _audio.play('lose');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Firefly Forest'});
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
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun.');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Stack(children: [
      const Positioned.fill(child: _ForestBackdrop()),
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
                  boxShadow: [BoxShadow(color: _glow.withOpacity(.65), blurRadius: 34, spreadRadius: 3)]),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(size * .24),
                  child: Image.asset('assets/logo.png', fit: BoxFit.cover)))));

  Widget _title() => const Column(children: [
        Text('FIREFLY', style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: _cream, letterSpacing: 3, shadows: [Shadow(color: _glow, blurRadius: 22)])),
        Text('FOREST', style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: _glow, letterSpacing: 10, shadows: [Shadow(color: _glow, blurRadius: 22)])),
      ]);

  Widget _splash() => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _logo(150), const SizedBox(height: 22), _title(),
        const SizedBox(height: 26), const CircularProgressIndicator(color: _glow),
      ]));

  Widget _pill(String t, IconData icon, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
          gradient: LinearGradient(colors: [c.withOpacity(.92), c.withOpacity(.55)]),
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
                  color: on ? _teal.withOpacity(.55) : Colors.white10,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: on ? _mint : Colors.white38)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: on ? _cream : Colors.white54),
                const SizedBox(width: 6),
                Text('$label ${on ? "ON" : "OFF"}',
                    style: TextStyle(color: on ? Colors.white : Colors.white54, fontWeight: FontWeight.w700)),
              ])));

  Widget _home() => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _pill('$_coins', Icons.monetization_on, const Color(0xFFF59E0B)),
          _pill('Best $_best', Icons.emoji_events, _violet),
        ]),
        const SizedBox(height: 16), _logo(128), const SizedBox(height: 14), _title(),
        const SizedBox(height: 8),
        const Text('Jonaki sequence dekhun • Eki order-e tap korun!',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 15)),
        const SizedBox(height: 22),
        _bigButton('PLAY', _teal, () => _startLevel(_level)),
        const SizedBox(height: 14),
        Text('Level $_level', style: const TextStyle(color: _glow, fontSize: 18, fontWeight: FontWeight.w800)),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton.icon(
              onPressed: () => setState(() => _screen = _Screen.howTo),
              icon: const Icon(Icons.help_outline, color: _glow),
              label: const Text('How to Play', style: TextStyle(color: Colors.white))),
          TextButton.icon(
              onPressed: () => setState(() => _screen = _Screen.moreGames),
              icon: const Icon(Icons.grid_view_rounded, color: _mint),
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
              final c = _levelColors[i % _levelColors.length];
              return GestureDetector(
                  onTap: open ? () => _startLevel(lv) : null,
                  child: Container(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(colors: open
                              ? [c, c.withOpacity(.55)] : [Colors.white12, Colors.white10]),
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
          '✨ Jonaki gulo ek ek kore jolbe — order-ta mone rakhun.',
          '👆 Tarpor eki order-e jonaki tap korun.',
          '💔 Bhul tap-e heart kombe, sequence abar dekhabe.',
          '🔥 Porpor thik tap-e combo x5 porjonto score barbe.',
          '⏱️ Time sesh howar age puro sequence sesh korun.',
          '🎁 Power-up: Replay, Hint, Slow, +Life — rewarded TEST ad dekhe nin.',
        ])
          Padding(padding: const EdgeInsets.only(bottom: 14),
              child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.35))),
        const Spacer(),
        Center(child: _bigButton('PLAY', _teal, () => _startLevel(_level))),
      ]));

  Widget _game() {
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _pill('Lv $_level', Icons.flag, _violet),
            _pill('$_score', Icons.star, const Color(0xFFF59E0B)),
            _pill('x$_combo', Icons.local_fire_department, _rose),
            _pill('${_seconds}s', Icons.timer, _seconds <= 10 ? Colors.red : _teal),
          ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            Text('❤️' * _hearts, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 10),
            Expanded(child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                    value: _sequence.isEmpty ? 0 : _pos / _sequence.length, minHeight: 10,
                    backgroundColor: Colors.white12,
                    valueColor: const AlwaysStoppedAnimation(_glow)))),
            const SizedBox(width: 10),
            Text('$_pos/${_sequence.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            IconButton(onPressed: () {
              setState(() => _paused = !_paused);
              if (_paused) { _playToken++; setState(() { _watching = false; _lit = null; }); }
            }, icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: Colors.white)),
          ])),
      Text(_watching ? '👀 DEKHUN...' : '👆 APNAR PALA!',
          style: TextStyle(color: _watching ? _mint : _glow, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: 2)),
      Expanded(child: Stack(children: [
        LayoutBuilder(builder: (_, box) => Stack(children: [
              for (var i = 0; i < _spec.fireflies; i++)
                Positioned(
                  left: _spots[i].dx * box.maxWidth - 42,
                  top: _spots[i].dy * box.maxHeight - 42,
                  child: _flyWidget(i),
                ),
            ])),
        AnimatedBuilder(
            animation: _burst,
            builder: (_, __) => _floatText.isEmpty
                ? const SizedBox.shrink()
                : Positioned(left: 0, right: 0, top: 6 + (1 - _burst.value) * 10,
                    child: Opacity(opacity: 1 - _burst.value,
                        child: Text(_floatText, key: ValueKey(_floatSeq),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _glow, fontSize: 24, fontWeight: FontWeight.w900,
                                shadows: [Shadow(color: _violet, blurRadius: 12)]))))),
        if (_paused)
          Positioned.fill(child: ColoredBox(
              color: const Color(0x99000000),
              child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                _pill('Paused', Icons.pause_circle, _violet),
                const SizedBox(height: 14),
                _bigButton('RESUME', _teal, () { setState(() => _paused = false); _playSequence(); },
                    icon: Icons.play_arrow_rounded),
                TextButton(onPressed: () { _timer?.cancel(); _playToken++; setState(() => _screen = _Screen.home); },
                    child: const Text('Home', style: TextStyle(color: Colors.white, fontSize: 17))),
              ])))),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _power('Replay', Icons.replay, _teal, () => _playSequence()),
            _power('Hint', Icons.lightbulb, const Color(0xFFF59E0B), () {
              if (_pos < _sequence.length) _hint = _sequence[_pos];
            }),
            _power('Slow', Icons.slow_motion_video, _violet, () { _slow = true; _playSequence(); }),
            _power('+Life', Icons.favorite, _rose, () => _hearts = min(5, _hearts + 1)),
          ])),
    ]);
  }

  Widget _flyWidget(int i) {
    final lit = _lit == i;
    final hinted = _hint == i;
    return GestureDetector(
        onTap: () => _tapFly(i),
        child: AnimatedBuilder(
            animation: _drift,
            builder: (_, __) {
              final bob = sin(_drift.value * pi * 2 + i * 1.7) * 7;
              final sway = cos(_drift.value * pi * 2 + i * 2.3) * 5;
              final shake = _shake == i ? sin(_drift.value * pi * 24) * 6 : 0.0;
              return Transform.translate(
                  offset: Offset(sway + shake, bob),
                  child: CustomPaint(
                      size: const Size(84, 84),
                      painter: _FlyPainter(lit: lit, hinted: hinted, phase: _drift.value + i * .13)));
            }));
  }

  Widget _power(String label, IconData icon, Color c, VoidCallback apply) =>
      GestureDetector(
          onTap: () => _rewarded(label, () => setState(apply)),
          child: Container(
              width: 80, padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [c.withOpacity(.95), c.withOpacity(.55)]),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white54),
                  boxShadow: [BoxShadow(color: c.withOpacity(.5), blurRadius: 12)]),
              child: Column(children: [
                Icon(icon, color: Colors.white, size: 22),
                Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                const Text('▶ TEST AD', style: TextStyle(color: Colors.white70, fontSize: 9)),
              ])));

  Widget _end(bool win) => Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(win ? '✨' : '💔', style: const TextStyle(fontSize: 64)),
            Text(win ? 'FOREST GLOW!' : 'GAME OVER',
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900,
                    color: win ? _glow : _rose,
                    shadows: [Shadow(color: win ? _glow : _rose, blurRadius: 20)])),
            if (win) Text('⭐' * (1 + (_hearts >= 2 ? 1 : 0) + (_seconds > 20 ? 1 : 0)),
                style: const TextStyle(fontSize: 34)),
            if (!win) Text(_loseReason, style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 14),
            _pill('Score $_score', Icons.star, const Color(0xFFF59E0B)),
            const SizedBox(height: 8),
            _pill('Best $_best  •  Coins $_coins', Icons.emoji_events, _violet),
            const SizedBox(height: 24),
            if (win) _bigButton('NEXT', _teal, _nextLevel, icon: Icons.skip_next_rounded),
            if (!win && !_secondUsed)
              _bigButton('2ND CHANCE', _rose, () => _rewarded('Second Chance', () {
                    _secondUsed = true; _hearts += 2; _seconds += 30;
                    _screen = _Screen.game; _startTimer(); _playSequence();
                  }), icon: Icons.replay_circle_filled),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton.icon(onPressed: () => _startLevel(_level),
                  icon: const Icon(Icons.replay, color: _glow),
                  label: const Text('Replay', style: TextStyle(color: Colors.white, fontSize: 17))),
              TextButton.icon(onPressed: () => setState(() => _screen = _Screen.home),
                  icon: const Icon(Icons.home, color: _mint),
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
              _pill('${_moreGames.length} games', Icons.grid_view, _teal),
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

class _ForestBackdrop extends StatelessWidget {
  const _ForestBackdrop();
  @override
  Widget build(BuildContext context) => Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0xFF141033), Color(0xFF1D2B53), Color(0xFF0E4D4E), Color(0xFF071F24)])),
      child: CustomPaint(painter: _ForestPainter(), size: Size.infinite));
}

class _ForestPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Moon + halo
    canvas.drawCircle(Offset(size.width * .82, size.height * .09), 64,
        Paint()..color = _cream.withOpacity(.16));
    canvas.drawCircle(Offset(size.width * .82, size.height * .09), 30,
        Paint()..color = _cream.withOpacity(.92));
    canvas.drawCircle(Offset(size.width * .82 - 12, size.height * .09 - 6), 26,
        Paint()..color = const Color(0xFF1D2B53).withOpacity(.85));
    final rng = Random(24);
    for (var i = 0; i < 70; i++) {
      canvas.drawCircle(
          Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height * .7),
          .8 + rng.nextDouble() * 1.6,
          Paint()..color = Colors.white.withOpacity(.25 + rng.nextDouble() * .55));
    }
    // Pine silhouettes
    for (final (x, h, c) in [
      (0.02, .42, const Color(0xFF0A2E33)), (0.14, .30, const Color(0xFF0D3B3B)),
      (0.90, .46, const Color(0xFF0A2E33)), (0.78, .28, const Color(0xFF0D3B3B)),
      (0.30, .20, const Color(0xFF123F42)), (0.62, .18, const Color(0xFF123F42)),
    ]) {
      final bx = size.width * x, bh = size.height * h, by = size.height;
      final p = Path()..moveTo(bx, by - bh);
      for (var s = 0; s < 3; s++) {
        final w = 16.0 + s * 14, y = by - bh + bh * (.3 + s * .24);
        p.lineTo(bx + w, y); p.lineTo(bx + w * .45, y);
      }
      p.lineTo(bx + 6, by); p.lineTo(bx - 6, by);
      for (var s = 2; s >= 0; s--) {
        final w = 16.0 + s * 14, y = by - bh + bh * (.3 + s * .24);
        p.lineTo(bx - w * .45, y); p.lineTo(bx - w, y);
      }
      p.close();
      canvas.drawPath(p, Paint()..color = c.withOpacity(.9));
    }
    // Ambient fireflies
    for (var i = 0; i < 36; i++) {
      final o = Offset(rng.nextDouble() * size.width, size.height * .25 + rng.nextDouble() * size.height * .7);
      canvas.drawCircle(o, 5, Paint()..color = _glow.withOpacity(.12));
      canvas.drawCircle(o, 1.8, Paint()..color = _glow.withOpacity(.75));
    }
    // Mist
    for (final y in [.72, .86]) {
      canvas.drawOval(Rect.fromLTWH(-40, size.height * y, size.width + 80, 54),
          Paint()..color = _mint.withOpacity(.07));
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _FlyPainter extends CustomPainter {
  _FlyPainter({required this.lit, required this.hinted, required this.phase});
  final bool lit, hinted;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final flutter = sin(phase * pi * 8) * .25;
    if (lit || hinted) {
      canvas.drawCircle(Offset(cx, cy + 8), lit ? 36 : 30,
          Paint()..color = (lit ? _glow : _rose).withOpacity(lit ? .55 : .4)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16));
    }
    // Wings
    for (final dir in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(cx, cy - 8);
      canvas.rotate(dir * (.65 + flutter));
      canvas.drawOval(Rect.fromLTWH(dir > 0 ? 2 : -30, -9, 28, 15),
          Paint()..color = Colors.white.withOpacity(.45));
      canvas.drawOval(Rect.fromLTWH(dir > 0 ? 2 : -30, -9, 28, 15),
          Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2
            ..color = Colors.white.withOpacity(.7));
      canvas.restore();
    }
    // Abdomen (glowing)
    final glowRect = Rect.fromCenter(center: Offset(cx, cy + 13), width: 30, height: 36);
    canvas.drawOval(glowRect, Paint()
      ..shader = RadialGradient(colors: lit
          ? [Colors.white, _glow, const Color(0xFFF59E0B)]
          : [_glow.withOpacity(.85), const Color(0xFFB7791F), const Color(0xFF6B4E12)])
          .createShader(glowRect));
    // Thorax + head
    canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy - 8), width: 26, height: 24),
        Paint()..color = const Color(0xFF2B2118));
    canvas.drawCircle(Offset(cx, cy - 24), 11, Paint()..color = const Color(0xFF3A2C1E));
    // Eyes (happy when lit)
    for (final dir in [-1.0, 1.0]) {
      canvas.drawCircle(Offset(cx + dir * 5, cy - 26), 3.4, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(cx + dir * 5, cy - 26), 1.9, Paint()..color = Colors.black);
      canvas.drawCircle(Offset(cx + dir * 5 + 1, cy - 27.5), .8, Paint()..color = Colors.white);
    }
    // Antennae
    final ant = Paint()..style = PaintingStyle.stroke..strokeWidth = 2
      ..strokeCap = StrokeCap.round..color = const Color(0xFF3A2C1E);
    for (final dir in [-1.0, 1.0]) {
      canvas.drawPath(Path()
        ..moveTo(cx + dir * 4, cy - 33)
        ..quadraticBezierTo(cx + dir * 12, cy - 44, cx + dir * 17, cy - 40), ant);
      canvas.drawCircle(Offset(cx + dir * 17, cy - 40), 2.6, Paint()..color = _glow);
    }
    // Smile
    canvas.drawArc(Rect.fromCenter(center: Offset(cx, cy - 20), width: 11, height: 8),
        .15 * pi, .7 * pi, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round..color = _cream);
    // Legs
    final leg = Paint()..style = PaintingStyle.stroke..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round..color = const Color(0xFF2B2118);
    for (final dir in [-1.0, 1.0]) {
      for (var s = 0; s < 3; s++) {
        canvas.drawLine(Offset(cx + dir * 11, cy - 12 + s * 9),
            Offset(cx + dir * 21, cy - 6 + s * 10), leg);
      }
    }
    if (lit) {
      final rng = Random(7);
      for (var i = 0; i < 8; i++) {
        final a = rng.nextDouble() * pi * 2, r = 26 + rng.nextDouble() * 12;
        canvas.drawCircle(Offset(cx + cos(a) * r, cy + sin(a) * r), 2,
            Paint()..color = _glow.withOpacity(.9));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FlyPainter old) => true;
}
