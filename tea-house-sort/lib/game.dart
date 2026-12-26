// Tea House Sort — premium matcha/cream/earth tea house.
// Splash -> Home -> How to Play -> Game -> Win/Lose, level select,
// More Games (50 real logo+name boxes, remote Firestore list + bundled
// fallback), rewarded TEST power-ups (Extra Cup / Undo / Hint / +30s),
// fixed banner, interstitial every 10 levels, separate Music/Sound
// toggles, background-e gele music+sfx+timer pause.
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
import 'push.dart';
import 'tea.dart';

const _matcha = Color(0xFF7FB069);
const _deep = Color(0xFF2D4A2B);
const _cream = Color(0xFFFFF3D6);
const _earth = Color(0xFF8A5A33);
const _gold = Color(0xFFFFC857);
const _rose = Color(0xFFE56B8C);
const _teaColors = [
  Color(0xFF7FB069), Color(0xFFE56B8C), Color(0xFFF2A93B),
  Color(0xFF8E6BC8), Color(0xFF3FBFB2), Color(0xFF9C6644),
  Color(0xFF4A7FD4), Color(0xFFFF8C69), Color(0xFFD64550),
];
const _teaNames = [
  'Matcha', 'Rose', 'Turmeric', 'Berry', 'Mint',
  'Cocoa', 'Blue Pea', 'Peach', 'Hibiscus',
];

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
      await music.setVolume(0.36);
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
  List<List<int>> _cups = [];
  final List<List<List<int>>> _history = [];
  int _score = 0, _combo = 1, _seconds = 0, _movesLeft = 0;
  int? _selected, _hintFrom, _hintTo, _pourFrom, _pourTo, _shakeCup;
  bool _paused = false, _adBusy = false, _secondUsed = false, _pouring = false;
  String _floatText = '', _loseReason = '';
  int _floatSeq = 0, _extraCups = 0;
  List<MoreGame> _moreGames = kMoreGames;
  Timer? _timer;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _pourAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520));
  late final AnimationController _steam = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  int get _sortedCups => _cups.where((c) => c.length == kCapacity && isCupDone(c)).length;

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
    _timer?.cancel();
    _pulse.dispose(); _burst.dispose(); _pourAnim.dispose(); _steam.dispose();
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
      if (!mounted || _screen != _Screen.game || _paused || _adBusy) return;
      setState(() => _seconds--);
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh! Cha sajano baki chilo.');
    });
  }

  void _startLevel(int level) {
    _spec = specForLevel(level);
    setState(() {
      _level = level; _screen = _Screen.game;
      _cups = generateBoard(level);
      _history.clear();
      _score = 0; _combo = 1;
      _seconds = _spec.seconds; _movesLeft = _spec.moves;
      _selected = null;
      _hintFrom = _hintTo = _pourFrom = _pourTo = _shakeCup = null;
      _paused = false; _secondUsed = false; _pouring = false; _extraCups = 0;
    });
    _audio.play('click');
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
  }

  void _tapCup(int i) {
    if (_paused || _adBusy || _pouring || _screen != _Screen.game) return;
    if (_selected == null) {
      if (_cups[i].isEmpty) { _toast('Khali cup — age cha-wala cup tap korun.'); return; }
      if (isCupDone(_cups[i])) { _toast('Ei cup sajano hoye geche! ✨'); return; }
      setState(() { _selected = i; _hintFrom = _hintTo = null; });
      _audio.play('select');
      return;
    }
    if (_selected == i) { setState(() => _selected = null); _audio.play('click'); return; }
    final from = _selected!;
    final amount = pourAmount(_cups[from], _cups[i]);
    if (amount == 0) {
      setState(() {
        _shakeCup = i;
        _selected = _cups[i].isNotEmpty && !isCupDone(_cups[i]) ? i : null;
        _combo = 1;
      });
      _audio.play('wrong');
      _toast(_cups[i].length >= kCapacity ? 'Cup bhora! Onno cup-e dhalun.' : 'Uporer rong milte hobe!');
      Future.delayed(const Duration(milliseconds: 420), () {
        if (mounted) setState(() => _shakeCup = null);
      });
      return;
    }
    _doPour(from, i, amount);
  }

  void _doPour(int from, int to, int amount) {
    _history.add(_cups.map((c) => List<int>.of(c)).toList());
    setState(() { _pouring = true; _pourFrom = from; _pourTo = to; _selected = null; });
    _audio.play('pour');
    _pourAnim.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 540), () {
      if (!mounted || _screen != _Screen.game) return;
      final color = _cups[from].last;
      setState(() {
        _cups[from].removeRange(_cups[from].length - amount, _cups[from].length);
        _cups[to].addAll(List.filled(amount, color));
        _pouring = false; _pourFrom = _pourTo = null;
        _movesLeft--;
      });
      final completes = _cups[to].length == kCapacity && isCupDone(_cups[to]);
      final pts = pourScore(amount, _combo, completes);
      _float(completes ? '+$pts ✨ ${_teaNames[color]} ready!' : '+$pts');
      _audio.play(completes ? 'complete' : (_combo >= 3 ? 'combo' : 'pour'));
      setState(() { _score += pts; _combo = nextCombo(_combo, true); });
      if (isSolved(_cups)) {
        _win();
      } else if (_movesLeft <= 0) {
        _lose('Move sesh! Cha sajano baki chilo.');
      } else if (hintMove(_cups) == null) {
        _toast('Atke gechen! Extra Cup ba Undo nin.');
      }
    });
  }

  void _win() {
    if (_screen != _Screen.game) return;
    _timer?.cancel();
    _score += _seconds * 3 + _movesLeft * 10;
    _coins += 20 + _level;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _save(); _audio.play('win');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Tea House Sort'});
    setState(() => _screen = _Screen.win);
  }

  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _timer?.cancel(); _loseReason = why;
    if (_score > _best) _best = _score;
    _save(); _audio.play('lose');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Tea House Sort'});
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
      const Positioned.fill(child: _TeaBackdrop()),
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
                  boxShadow: [BoxShadow(color: _matcha.withOpacity(.65), blurRadius: 34, spreadRadius: 3)]),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(size * .24),
                  child: Image.asset('assets/logo.png', fit: BoxFit.cover)))));

  Widget _title() => const Column(children: [
        Text('TEA HOUSE', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: _cream, letterSpacing: 2, shadows: [Shadow(color: _matcha, blurRadius: 22)])),
        Text('SORT', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: _gold, letterSpacing: 14, shadows: [Shadow(color: _gold, blurRadius: 22)])),
      ]);

  Widget _splash() => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _logo(150), const SizedBox(height: 22), _title(),
        const SizedBox(height: 26), const CircularProgressIndicator(color: _gold),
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
                  color: on ? _matcha.withOpacity(.35) : Colors.white10,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: on ? _matcha : Colors.white38)),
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
          _pill('$_coins', Icons.monetization_on, _gold),
          _pill('Best $_best', Icons.emoji_events, _earth),
        ]),
        const SizedBox(height: 16), _logo(128), const SizedBox(height: 14), _title(),
        const SizedBox(height: 8),
        const Text('Cup tap kore cha dhalun • Ek rong ek cup-e sajan!',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 15)),
        const SizedBox(height: 22),
        _bigButton('PLAY', _matcha, () => _startLevel(_level)),
        const SizedBox(height: 14),
        Text('Level $_level', style: const TextStyle(color: _gold, fontSize: 18, fontWeight: FontWeight.w800)),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton.icon(
              onPressed: () => setState(() => _screen = _Screen.howTo),
              icon: const Icon(Icons.help_outline, color: _gold),
              label: const Text('How to Play', style: TextStyle(color: Colors.white))),
          TextButton.icon(
              onPressed: () => setState(() => _screen = _Screen.moreGames),
              icon: const Icon(Icons.grid_view_rounded, color: _matcha),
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
                              ? [_teaColors[i % 9], _teaColors[i % 9].withOpacity(.55)]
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
          '🍵 Cup tap korun — cup uthbe. Tarpor onno cup tap korle cha dhalbe.',
          '🎨 Shudhu khali cup ba ek-i ronger upore dhala jabe.',
          '✨ Ek cup-e 4 layer ek rong hole cup ready, bonus score!',
          '🔥 Porpor thik dhalale combo x5 porjonto score barbe.',
          '⏱️ Time ar move sesh howar age sob cup sajan.',
          '🎁 Power-up: Extra Cup, Undo, Hint, +30s — rewarded TEST ad dekhe nin.',
        ])
          Padding(padding: const EdgeInsets.only(bottom: 14),
              child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.35))),
        const Spacer(),
        Center(child: _bigButton('PLAY', _matcha, () => _startLevel(_level))),
      ]));

  Widget _game() {
    final cols = _cups.length <= 6 ? 3 : 4;
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _pill('Lv $_level', Icons.flag, _earth),
            _pill('$_score', Icons.star, _gold),
            _pill('x$_combo', Icons.local_fire_department, _rose),
            _pill('${_seconds}s', Icons.timer, _seconds <= 10 ? Colors.red : _matcha),
          ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            Text('🍵 $_sortedCups/${_spec.colors}',
                style: const TextStyle(color: _cream, fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(width: 10),
            Expanded(child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                    value: _spec.colors == 0 ? 0 : _sortedCups / _spec.colors, minHeight: 10,
                    backgroundColor: Colors.white12,
                    valueColor: const AlwaysStoppedAnimation(_matcha)))),
            const SizedBox(width: 10),
            Text('Move $_movesLeft', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            IconButton(onPressed: () => setState(() => _paused = !_paused),
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: Colors.white)),
          ])),
      Expanded(child: Stack(children: [
        Center(child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 8),
            child: Wrap(
              alignment: WrapAlignment.center, spacing: 14, runSpacing: 20,
              children: [
                for (var i = 0; i < _cups.length; i++)
                  SizedBox(width: cols == 3 ? 96 : 76, child: _cupWidget(i)),
              ],
            ))),
        AnimatedBuilder(
            animation: _burst,
            builder: (_, __) => _floatText.isEmpty
                ? const SizedBox.shrink()
                : Positioned(left: 0, right: 0, top: 6 + (1 - _burst.value) * 10,
                    child: Opacity(opacity: 1 - _burst.value,
                        child: Text(_floatText, key: ValueKey(_floatSeq),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _gold, fontSize: 24, fontWeight: FontWeight.w900,
                                shadows: [Shadow(color: _earth, blurRadius: 12)]))))),
        if (_paused)
          Positioned.fill(child: ColoredBox(
              color: const Color(0x99000000),
              child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                _pill('Paused', Icons.pause_circle, _earth),
                const SizedBox(height: 14),
                _bigButton('RESUME', _matcha, () => setState(() => _paused = false), icon: Icons.play_arrow_rounded),
                TextButton(onPressed: () { _timer?.cancel(); setState(() => _screen = _Screen.home); },
                    child: const Text('Home', style: TextStyle(color: Colors.white, fontSize: 17))),
              ])))),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _power('Extra Cup', Icons.local_cafe, _matcha, () {
              if (_extraCups >= 2) { _toast('Extra cup ar neya jabe na.'); return; }
              _extraCups++; _cups.add(<int>[]);
            }),
            _power('Undo', Icons.undo, _gold, () {
              if (_history.isEmpty) { _toast('Undo korar kichu nai.'); return; }
              _cups = _history.removeLast(); _movesLeft++; _selected = null;
            }),
            _power('Hint', Icons.lightbulb, _rose, () {
              final h = hintMove(_cups);
              if (h == null) { _toast('Hint nai — Extra Cup nin.'); return; }
              _hintFrom = h[0]; _hintTo = h[1];
              _toast('Ujjol cup theke onno ujjol cup-e dhalun!');
            }),
            _power('+30s', Icons.timer, _earth, () => _seconds += 30),
          ])),
    ]);
  }

  Widget _cupWidget(int i) {
    final cup = _cups[i];
    final selected = _selected == i;
    final hinted = _hintFrom == i || _hintTo == i;
    final done = cup.length == kCapacity && isCupDone(cup);
    final pouringThis = _pourFrom == i;
    return GestureDetector(
        onTap: () => _tapCup(i),
        child: AnimatedBuilder(
            animation: Listenable.merge([_steam, _pourAnim]),
            builder: (_, __) {
              final shake = _shakeCup == i ? sin(_steam.value * pi * 10) * 5 : 0.0;
              final lift = selected ? -14.0 : 0.0;
              final tilt = pouringThis
                  ? sin(_pourAnim.value * pi) * 0.55 * ((_pourTo ?? i) >= i ? 1 : -1)
                  : (selected ? -0.06 : 0.0);
              return Transform.translate(
                  offset: Offset(shake, lift),
                  child: Transform.rotate(
                      angle: tilt,
                      child: CustomPaint(
                          size: const Size(76, 118),
                          painter: _CupPainter(
                            cup: cup, colors: _teaColors,
                            selected: selected, hinted: hinted, done: done,
                            steamPhase: _steam.value,
                            pouring: pouringThis, pourProgress: _pourAnim.value,
                          ))));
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
            Text(win ? '🍵' : '💔', style: const TextStyle(fontSize: 64)),
            Text(win ? 'CHA READY!' : 'GAME OVER',
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900,
                    color: win ? _gold : _rose,
                    shadows: [Shadow(color: win ? _gold : _rose, blurRadius: 20)])),
            if (win) Text('⭐' * (1 + (_movesLeft > 5 ? 1 : 0) + (_seconds > 30 ? 1 : 0)),
                style: const TextStyle(fontSize: 34)),
            if (!win) Text(_loseReason, style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 14),
            _pill('Score $_score', Icons.star, _gold),
            const SizedBox(height: 8),
            _pill('Best $_best  •  Coins $_coins', Icons.emoji_events, _earth),
            const SizedBox(height: 24),
            if (win) _bigButton('NEXT', _matcha, _nextLevel, icon: Icons.skip_next_rounded),
            if (!win && !_secondUsed)
              _bigButton('2ND CHANCE', _rose, () => _rewarded('Second Chance', () {
                    _secondUsed = true; _seconds += 45; _movesLeft += 8;
                    _screen = _Screen.game; _startTimer();
                  }), icon: Icons.replay_circle_filled),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton.icon(onPressed: () => _startLevel(_level),
                  icon: const Icon(Icons.replay, color: _gold),
                  label: const Text('Replay', style: TextStyle(color: Colors.white, fontSize: 17))),
              TextButton.icon(onPressed: () => setState(() => _screen = _Screen.home),
                  icon: const Icon(Icons.home, color: _matcha),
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
              _pill('${_moreGames.length} games', Icons.grid_view, _matcha),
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

class _TeaBackdrop extends StatelessWidget {
  const _TeaBackdrop();
  @override
  Widget build(BuildContext context) => Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0xFF1E3320), Color(0xFF2D4A2B), Color(0xFF4A3520), Color(0xFF241708)])),
      child: CustomPaint(painter: _TeaHousePainter(), size: Size.infinite));
}

class _TeaHousePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (final (x, y, r, c) in [(.14, .10, 90.0, _gold), (.86, .16, 110.0, _rose), (.5, .88, 150.0, _matcha)]) {
      canvas.drawCircle(Offset(size.width * x, size.height * y), r, Paint()..color = c.withOpacity(.10));
    }
    final bamboo = Paint()..color = _matcha.withOpacity(.20)..strokeWidth = 7;
    for (final x in [14.0, size.width - 14]) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), bamboo);
      for (double y = 60; y < size.height; y += 110) {
        canvas.drawLine(Offset(x - 7, y), Offset(x + 7, y),
            Paint()..color = _cream.withOpacity(.25)..strokeWidth = 3);
      }
    }
    for (double y = size.height * .34; y < size.height; y += size.height * .30) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 8), Paint()..color = _earth.withOpacity(.28));
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 2), Paint()..color = _gold.withOpacity(.22));
    }
    final rng = Random(23);
    for (var i = 0; i < 42; i++) {
      canvas.drawCircle(
          Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
          1.4 + rng.nextDouble() * 2.2,
          Paint()..color = _cream.withOpacity(.16 + rng.nextDouble() * .2));
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _CupPainter extends CustomPainter {
  _CupPainter({
    required this.cup, required this.colors, required this.selected,
    required this.hinted, required this.done, required this.steamPhase,
    required this.pouring, required this.pourProgress,
  });
  final List<int> cup;
  final List<Color> colors;
  final bool selected, hinted, done, pouring;
  final double steamPhase, pourProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    const topY = 26.0;
    final botY = h - 14;
    final topHalf = w * .40, botHalf = w * .30;
    final cx = w / 2;
    Path cupPath() => Path()
      ..moveTo(cx - topHalf, topY)
      ..lineTo(cx - botHalf, botY - 8)
      ..quadraticBezierTo(cx - botHalf, botY, cx - botHalf + 8, botY)
      ..lineTo(cx + botHalf - 8, botY)
      ..quadraticBezierTo(cx + botHalf, botY, cx + botHalf, botY - 8)
      ..lineTo(cx + topHalf, topY);
    if (selected || hinted || done) {
      canvas.drawPath(cupPath(), Paint()
        ..color = (done ? _gold : (selected ? _gold : _rose)).withOpacity(.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    }
    canvas.save();
    canvas.clipPath(cupPath());
    final layerH = (botY - topY - 6) / kCapacity;
    for (var i = 0; i < cup.length; i++) {
      final c = colors[cup[i] % colors.length];
      final y = botY - (i + 1) * layerH;
      final rect = Rect.fromLTWH(cx - topHalf, y, topHalf * 2, layerH + 1);
      canvas.drawRect(rect, Paint()
        ..shader = LinearGradient(
            colors: [c.withOpacity(.75), c, Colors.white.withOpacity(.35), c],
            stops: const [0, .35, .55, 1]).createShader(rect));
      if (i == cup.length - 1) {
        canvas.drawOval(Rect.fromLTWH(cx - topHalf * .8, y - 3, topHalf * 1.6, 7),
            Paint()..color = Colors.white.withOpacity(.38));
      }
    }
    canvas.drawRect(Rect.fromLTWH(cx - topHalf * .62, topY, 9, botY - topY),
        Paint()..color = Colors.white.withOpacity(.20));
    canvas.restore();
    canvas.drawPath(cupPath(), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected || hinted ? 3.2 : 2.2
      ..color = (selected || hinted ? _gold : _cream).withOpacity(.92));
    canvas.drawOval(Rect.fromLTWH(cx - topHalf, topY - 5, topHalf * 2, 10), Paint()
      ..style = PaintingStyle.stroke..strokeWidth = 2.4..color = _cream.withOpacity(.9));
    canvas.drawOval(Rect.fromLTWH(cx - w * .44, botY + 2, w * .88, 10),
        Paint()..color = _earth.withOpacity(.85));
    canvas.drawOval(Rect.fromLTWH(cx - w * .44, botY + 2, w * .88, 5),
        Paint()..color = _gold.withOpacity(.55));
    if (cup.isNotEmpty) {
      final steam = Paint()
        ..style = PaintingStyle.stroke..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round..color = Colors.white.withOpacity(.5);
      for (var s = -1; s <= 1; s++) {
        final x = cx + s * 13.0;
        final sway = sin(steamPhase * pi * 2 + s) * 4;
        canvas.drawPath(Path()
          ..moveTo(x, topY - 8)
          ..quadraticBezierTo(x + sway, topY - 16, x - sway, topY - 24), steam);
      }
    }
    if (pouring && cup.isNotEmpty) {
      final c = colors[cup.last % colors.length];
      final len = 34 * sin(pourProgress * pi);
      canvas.drawLine(Offset(cx + topHalf - 2, topY + 4),
          Offset(cx + topHalf + 16, topY + 4 + len),
          Paint()..color = c.withOpacity(.9)..strokeWidth = 5..strokeCap = StrokeCap.round);
    }
    if (done) {
      canvas.drawCircle(Offset(cx + topHalf - 2, topY - 2), 11, Paint()..color = _gold);
      final tp = TextPainter(
          text: const TextSpan(text: '✓',
              style: TextStyle(color: _deep, fontWeight: FontWeight.w900, fontSize: 15)),
          textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(cx + topHalf - 2 - tp.width / 2, topY - 2 - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _CupPainter old) => true;
}
