// Treasure Map Tiles — premium parchment/navy/gold pirate memory match.
// Splash->Home->HowTo->Game->Win/Lose, More Games 50 logo+name remote
// Firestore+fallback, rewarded TEST Peek/Hint/Shuffle/+30s, banner,
// interstitial every 10, separate Music/Sound, background pause.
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
import 'treasure.dart';

const _navy = Color(0xFF0B2A4A);
const _navy2 = Color(0xFF14507E);
const _parch = Color(0xFFF6E3B8);
const _parch2 = Color(0xFFE8C98A);
const _gold = Color(0xFFFFB703);
const _red = Color(0xFFD64541);
const _ink = Color(0xFF4A2E14);
const _icons = <IconData>[
  Icons.diamond, Icons.key, Icons.anchor, Icons.sailing, Icons.explore,
  Icons.star, Icons.favorite, Icons.local_fire_department, Icons.waves,
  Icons.brightness_7, Icons.nightlight_round, Icons.pets, Icons.eco,
  Icons.castle, Icons.emoji_events, Icons.music_note, Icons.rocket_launch,
  Icons.bolt, Icons.spa,
];
const _iconColors = <Color>[
  Color(0xFF00B4D8), Color(0xFFFFB703), Color(0xFF4361EE), Color(0xFF2A9D8F),
  Color(0xFFD64541), Color(0xFFF77F00), Color(0xFFEF476F), Color(0xFFFF6B35),
  Color(0xFF118AB2), Color(0xFFFFC300), Color(0xFF7209B7), Color(0xFF9C6644),
  Color(0xFF38B000), Color(0xFF6D597A), Color(0xFFE09F3E), Color(0xFFB5179E),
  Color(0xFFE63946), Color(0xFFFFD60A), Color(0xFFFF70A6),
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

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver, TickerProviderStateMixin {
  final _audio = _Audio();
  final _rng = Random();
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _level = 1, _unlocked = 1, _coins = 0, _best = 0;
  LevelSpec _spec = specForLevel(1);
  List<int> _deck = [];
  final Set<int> _matched = {};
  final Set<int> _hint = {};
  int? _first, _second;
  bool _preview = false, _peek = false, _busy = false;
  int _score = 0, _combo = 1, _hearts = 3, _seconds = 0, _moves = 0;
  bool _paused = false, _adBusy = false, _secondUsed = false;
  String _floatText = '', _loseReason = '';
  int _floatSeq = 0;
  List<MoreGame> _moreGames = kMoreGames;
  Timer? _timer;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    MoreGamesService.instance.refresh().then((g) { if (mounted) setState(() => _moreGames = g); });
    PushService.instance.foregroundMessage.addListener(_onPush);
    Future.delayed(const Duration(milliseconds: 2300), () {
      if (mounted && _screen == _Screen.splash) { setState(() => _screen = _Screen.home); _audio.startMusic(); }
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
  @override void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive || s == AppLifecycleState.hidden) {
      _audio.pauseAll();
      if (_screen == _Screen.game && !_adBusy) setState(() => _paused = true);
    } else if (s == AppLifecycleState.resumed) { _audio.resume(); }
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel(); _pulse.dispose(); _burst.dispose(); super.dispose();
  }
  void _save() {
    _prefs?.setInt('unlocked', _unlocked); _prefs?.setInt('coins', _coins);
    _prefs?.setInt('best', _best); _prefs?.setBool('music', _audio.musicOn);
    _prefs?.setBool('sound', _audio.soundOn);
  }
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        duration: const Duration(seconds: 2)));
  }
  void _float(String t) { setState(() { _floatText = t; _floatSeq++; }); _burst.forward(from: 0); }
  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _adBusy || _preview) return;
      setState(() => _seconds--);
      if (_seconds <= 10 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Time sesh! Treasure baki chilo.');
    });
  }
  void _startLevel(int level) {
    _spec = specForLevel(level);
    setState(() {
      _level = level; _screen = _Screen.game;
      _deck = buildDeck(_spec.pairs, _rng);
      _matched.clear(); _hint.clear(); _first = null; _second = null;
      _preview = true; _peek = false; _busy = false;
      _score = 0; _combo = 1; _hearts = 3;
      _seconds = _spec.seconds; _moves = _spec.moves;
      _paused = false; _secondUsed = false;
    });
    _audio.play('shuffle');
    Backend.instance.log('game_start', {'level': level});
    Future.delayed(Duration(milliseconds: (_spec.previewSeconds * 1000).round()), () {
      if (mounted && _screen == _Screen.game && _preview) {
        setState(() => _preview = false); _toast('Mone rekhe pair milan!');
      }
    });
    _startTimer();
  }
  void _tapTile(int i) {
    if (_screen != _Screen.game || _paused || _adBusy || _preview || _peek || _busy) return;
    if (_matched.contains(i) || i == _first) return;
    _audio.play('flip');
    if (_first == null) { setState(() => _first = i); return; }
    final a = _first!, b = i;
    setState(() { _second = i; _busy = true; _moves--; });
    if (isPair(_deck, a, b)) {
      final pts = matchScore(_combo);
      _audio.play(_combo >= 3 ? 'combo' : 'match'); _float('+$pts');
      Future.delayed(const Duration(milliseconds: 380), () {
        if (!mounted || _screen != _Screen.game) return;
        setState(() {
          _matched.addAll([a, b]); _score += pts;
          _combo = nextCombo(_combo, true);
          _first = null; _second = null; _busy = false; _hint.clear();
        });
        if (_matched.length >= _deck.length) { _win(); }
        else if (_moves <= 0) { _lose('Move sesh! Pair baki chilo.'); }
      });
    } else {
      _combo = nextCombo(_combo, false);
      Future.delayed(const Duration(milliseconds: 750), () {
        if (!mounted || _screen != _Screen.game) return;
        setState(() { _first = null; _second = null; _busy = false; _hearts--; });
        _audio.play('wrong'); _float('-1 ♥');
        if (_hearts <= 0) { _lose('Heart sesh! Bhul pair beshi hoyeche.'); }
        else if (_moves <= 0) { _lose('Move sesh! Pair baki chilo.'); }
      });
    }
  }
  void _win() {
    _timer?.cancel();
    _score += _seconds * 5 + _hearts * 100 + _moves * 10;
    _coins += 20 + _level;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _save(); _audio.play('win');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Treasure Map Tiles'});
    setState(() => _screen = _Screen.win);
  }
  void _lose(String why) {
    if (_screen != _Screen.game) return;
    _timer?.cancel(); _loseReason = why;
    if (_score > _best) _best = _score;
    _save(); _audio.play('lose');
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    PushService.instance.updateProfile({'score': _best, 'level': _level, 'game': 'Treasure Map Tiles'});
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
      onReward: () { if (!mounted) return; setState(() => _adBusy = false); apply(); _toast('$label peyechen!'); },
      onUnavailable: () { if (!mounted) return; setState(() => _adBusy = false); _toast('Ad load hoyni — internet on kore abar tap korun.'); },
    );
  }
  @override Widget build(BuildContext context) {
    return Scaffold(body: Stack(children: [
      const Positioned.fill(child: _MapBackdrop()),
      SafeArea(child: Column(children: [Expanded(child: _body()), const BannerAdBox()])),
      if (_adBusy) Positioned.fill(child: Container(color: Colors.black54,
        child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: _gold), SizedBox(height: 14),
          Text('TEST AD load hocche...', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
        ])))),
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
  Widget _logo(double size) => AnimatedBuilder(animation: _pulse,
    builder: (_, child) => Transform.translate(offset: Offset(0, -6 * _pulse.value), child: child),
    child: Container(width: size, height: size,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 18, offset: Offset(0, 8))]),
      child: ClipRRect(borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset('assets/logo.png', fit: BoxFit.cover))));
  Widget _title() => const Column(children: [
    Text('TREASURE MAP', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w900, color: _parch, letterSpacing: 1,
        shadows: [Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3))])),
    Text('T I L E S', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: _gold, letterSpacing: 8,
        shadows: [Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3))])),
  ]);
  Widget _splash() => Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    _logo(170), const SizedBox(height: 22), _title(), const SizedBox(height: 18),
    const CircularProgressIndicator(color: _gold)]));
  Widget _chip(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(gradient: const LinearGradient(colors: [_navy2, _navy]),
        borderRadius: BorderRadius.circular(20), border: Border.all(color: _gold.withOpacity(0.7))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: _gold, size: 18), const SizedBox(width: 6),
      Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))]));
  Widget _bigButton(String label, IconData icon, VoidCallback onTap) => AnimatedBuilder(
    animation: _pulse,
    builder: (_, child) => Transform.scale(scale: 1 + 0.03 * _pulse.value, child: child),
    child: ElevatedButton.icon(
      onPressed: () { _audio.play('click'); onTap(); },
      icon: Icon(icon, size: 30),
      label: Text(label, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2)),
      style: ElevatedButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)), elevation: 10)));
  Widget _toggle(String label, bool on, VoidCallback onTap) => GestureDetector(onTap: onTap,
    child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(color: on ? _gold : Colors.white24, borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white54)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(label == 'Music' ? Icons.music_note : Icons.volume_up, color: on ? _ink : Colors.white, size: 19),
        const SizedBox(width: 5),
        Text('$label ${on ? "ON" : "OFF"}', style: TextStyle(color: on ? _ink : Colors.white, fontWeight: FontWeight.bold))])));
  Widget _home() => SingleChildScrollView(padding: const EdgeInsets.all(18), child: Column(children: [
    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      _chip(Icons.monetization_on, '$_coins'), _chip(Icons.emoji_events, 'Best $_best')]),
    const SizedBox(height: 14), _logo(150), const SizedBox(height: 14), _title(),
    const SizedBox(height: 8),
    const Text('Map mone rekhe treasure pair milan!',
        style: TextStyle(color: _parch, fontSize: 16, fontWeight: FontWeight.w600)),
    const SizedBox(height: 20),
    _bigButton('PLAY', Icons.play_arrow, () => _startLevel(_level)),
    const SizedBox(height: 12),
    Text('Level $_level', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
    const SizedBox(height: 14),
    Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
      _toggle('Music', _audio.musicOn, () {
        setState(() => _audio.musicOn = !_audio.musicOn); _save();
        if (_audio.musicOn) { _audio.startMusic(); } else { _audio.music.pause(); }
      }),
      _toggle('Sound', _audio.soundOn, () { setState(() => _audio.soundOn = !_audio.soundOn); _save(); }),
    ]),
    const SizedBox(height: 16),
    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      OutlinedButton.icon(onPressed: () => setState(() => _screen = _Screen.howTo),
          icon: const Icon(Icons.help_outline, color: _parch),
          label: const Text('How to Play', style: TextStyle(color: _parch))),
      const SizedBox(width: 12),
      OutlinedButton.icon(onPressed: () => setState(() => _screen = _Screen.moreGames),
          icon: const Icon(Icons.grid_view, color: _gold),
          label: const Text('More Games', style: TextStyle(color: _gold))),
    ]),
    const SizedBox(height: 18),
    const Align(alignment: Alignment.centerLeft,
        child: Text('Level Select', style: TextStyle(color: _parch, fontSize: 18, fontWeight: FontWeight.bold))),
    const SizedBox(height: 8),
    GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8),
      itemCount: max(30, _unlocked + 6),
      itemBuilder: (_, i) {
        final lv = i + 1; final open = lv <= _unlocked;
        return GestureDetector(onTap: open ? () => _startLevel(lv) : null,
          child: Container(decoration: BoxDecoration(
              gradient: LinearGradient(colors: open ? const [_parch, _parch2] : const [Colors.white24, Colors.white10]),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: lv == _level ? _gold : Colors.white38, width: lv == _level ? 2.5 : 1)),
            child: Center(child: open
                ? Text('$lv', style: const TextStyle(color: _ink, fontWeight: FontWeight.w900))
                : const Icon(Icons.lock, color: Colors.white54, size: 18))));
      }),
  ]));
  Widget _howTo() => Padding(padding: const EdgeInsets.all(22), child: Column(children: [
    const Text('How to Play', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: _parch)),
    const SizedBox(height: 18),
    Container(padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: _parch, borderRadius: BorderRadius.circular(20)),
      child: const Text(
          '1. Prothome sob tile kichukhon dekha jabe — mone rakhun.\n\n'
          '2. Tile tap kore ultan, ek-i treasure-er pair milan.\n\n'
          '3. Bhul pair-e 1 heart jabe. 3 heart sesh hole game over.\n\n'
          '4. Por por match korle combo score barbe.\n\n'
          '5. Peek / Hint / Shuffle / +30s power-up TEST ad dekhe paben.',
          style: TextStyle(color: _ink, fontSize: 17, height: 1.35, fontWeight: FontWeight.w600))),
    const Spacer(),
    _bigButton('BACK', Icons.arrow_back, () => setState(() => _screen = _Screen.home)),
    const SizedBox(height: 20),
  ]));
  Widget _power(String label, IconData icon, VoidCallback apply) => Expanded(child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: ElevatedButton(onPressed: () => _rewarded(label, apply),
      style: ElevatedButton.styleFrom(backgroundColor: _navy2, foregroundColor: _parch,
          padding: const EdgeInsets.symmetric(vertical: 9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _gold))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: _gold, size: 21),
        Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
        const Text('TEST AD', style: TextStyle(fontSize: 8.5, color: Colors.white70))]))));
  Widget _game() {
    final donePairs = _matched.length ~/ 2;
    return Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 6), child: Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        IconButton(onPressed: () { _timer?.cancel(); setState(() => _screen = _Screen.home); },
            icon: const Icon(Icons.home, color: _parch, size: 28)),
        Text('Level $_level', style: const TextStyle(color: _parch, fontSize: 21, fontWeight: FontWeight.w900)),
        IconButton(onPressed: () => setState(() => _paused = !_paused),
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: _gold, size: 30)),
      ]),
      Wrap(spacing: 7, runSpacing: 6, alignment: WrapAlignment.center, children: [
        _chip(Icons.star, '$_score'), _chip(Icons.favorite, '$_hearts'),
        _chip(Icons.timer, '${_seconds}s'), _chip(Icons.touch_app, 'Move $_moves'),
        _chip(Icons.diamond, '$donePairs/${_spec.pairs}'),
        if (_combo > 1) _chip(Icons.local_fire_department, 'x$_combo'),
      ]),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: _spec.pairs == 0 ? 0 : donePairs / _spec.pairs, minHeight: 9,
          backgroundColor: Colors.white24, valueColor: const AlwaysStoppedAnimation(_gold),
          borderRadius: BorderRadius.circular(8)),
      const SizedBox(height: 6),
      Text(_preview ? '👀 Mone rakhun...' : _peek ? '👀 Peek!' : _paused ? 'Paused' : 'Pair milan!',
          style: const TextStyle(color: _parch, fontWeight: FontWeight.bold, fontSize: 16)),
      Expanded(child: Stack(alignment: Alignment.center, children: [
        Center(child: GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _spec.cols, mainAxisSpacing: 8, crossAxisSpacing: 8),
          itemCount: _deck.length, itemBuilder: (_, i) => _tile(i))),
        if (_floatText.isNotEmpty) AnimatedBuilder(animation: _burst,
          builder: (_, __) => Opacity(opacity: (1 - _burst.value).clamp(0, 1),
            child: Transform.translate(offset: Offset(0, -46 * _burst.value),
              child: Text(_floatText, key: ValueKey(_floatSeq),
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: _gold,
                      shadows: [Shadow(color: Colors.black, blurRadius: 8)]))))),
        if (_paused) Container(padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: _navy.withOpacity(0.94), borderRadius: BorderRadius.circular(22)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Paused', style: TextStyle(color: _parch, fontSize: 28, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            _bigButton('RESUME', Icons.play_arrow, () => setState(() => _paused = false)),
          ])),
      ])),
      Row(children: [
        _power('Peek', Icons.visibility, () {
          _audio.play('peek'); setState(() => _peek = true);
          Future.delayed(const Duration(seconds: 2), () { if (mounted) setState(() => _peek = false); });
        }),
        _power('Hint', Icons.lightbulb, () {
          final p = hintPair(_deck, _matched); _audio.play('hint');
          if (p != null) {
            setState(() => _hint.addAll(p));
            Future.delayed(const Duration(seconds: 2), () { if (mounted) setState(() => _hint.clear()); });
          }
        }),
        _power('Shuffle', Icons.shuffle, () {
          _audio.play('shuffle');
          setState(() {
            final open = [for (var i = 0; i < _deck.length; i++) if (!_matched.contains(i)) i];
            final vals = [for (final i in open) _deck[i]]..shuffle(_rng);
            for (var k = 0; k < open.length; k++) { _deck[open[k]] = vals[k]; }
            _first = null; _second = null;
          });
        }),
        _power('+30s', Icons.more_time, () => setState(() => _seconds += 30)),
      ]),
    ]));
  }
  Widget _tile(int i) {
    final matched = _matched.contains(i);
    final faceUp = _preview || _peek || matched || i == _first || i == _second || _hint.contains(i);
    final sym = _deck[i];
    return GestureDetector(onTap: () => _tapTile(i),
      child: AnimatedContainer(duration: const Duration(milliseconds: 260), curve: Curves.easeOutBack,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: matched
              ? const [Color(0xFFFFE29A), _gold]
              : faceUp ? const [_parch, _parch2] : const [_navy2, _navy]),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _hint.contains(i) ? _red : _gold.withOpacity(0.85),
              width: _hint.contains(i) || matched ? 3 : 1.6),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 3))]),
        child: Center(child: faceUp
            ? Icon(_icons[sym], color: _iconColors[sym], size: _spec.cols >= 6 ? 30 : 38)
            : const Stack(alignment: Alignment.center, children: [
                Icon(Icons.explore, color: _gold, size: 34),
                Text('✕', style: TextStyle(color: _red, fontSize: 20, fontWeight: FontWeight.w900))]))));
  }
  Widget _end(bool won) => Padding(padding: const EdgeInsets.all(22),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      _logo(120), const SizedBox(height: 16),
      Text(won ? '🏆 Treasure Found!' : '💀 Game Over',
          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: _parch)),
      const SizedBox(height: 10),
      if (won) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 3; i++)
          Icon(Icons.star, color: i < (_hearts >= 3 ? 3 : _hearts >= 2 ? 2 : 1) ? _gold : Colors.white38, size: 46)])
      else Text(_loseReason, textAlign: TextAlign.center,
          style: const TextStyle(color: _parch, fontSize: 17, fontWeight: FontWeight.w600)),
      const SizedBox(height: 14), _chip(Icons.star, 'Score $_score'),
      const SizedBox(height: 8), _chip(Icons.emoji_events, 'Best $_best'),
      const SizedBox(height: 24),
      if (won) _bigButton('NEXT', Icons.arrow_forward, _nextLevel)
      else if (!_secondUsed) ...[
        _bigButton('SECOND CHANCE', Icons.favorite, () {
          _rewarded('Second Chance', () {
            _secondUsed = true; _hearts = 2; _seconds += 30; _moves += 6;
            _first = null; _second = null; _busy = false;
            setState(() => _screen = _Screen.game); _startTimer();
          });
        }),
        const SizedBox(height: 8),
        const Text('TEST AD dekhe +2 heart, +30s, +6 move', style: TextStyle(color: Colors.white70)),
      ],
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        OutlinedButton.icon(onPressed: () => _startLevel(_level),
            icon: const Icon(Icons.replay, color: _parch),
            label: const Text('Replay', style: TextStyle(color: _parch))),
        const SizedBox(width: 12),
        OutlinedButton.icon(onPressed: () => setState(() => _screen = _Screen.home),
            icon: const Icon(Icons.home, color: _gold),
            label: const Text('Home', style: TextStyle(color: _gold))),
      ]),
    ]));
  Widget _moreGamesPage() => Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
    child: Column(children: [
      Row(children: [
        IconButton(onPressed: () => setState(() => _screen = _Screen.home),
            icon: const Icon(Icons.arrow_back, color: _parch, size: 28)),
        const Text('More Games', style: TextStyle(color: _parch, fontSize: 26, fontWeight: FontWeight.w900)),
        const Spacer(), _chip(Icons.grid_view, '${_moreGames.length}'),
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
              if (await canLaunchUrl(uri)) { await launchUrl(uri, mode: LaunchMode.externalApplication); }
            },
            child: Container(
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [_parch, _parch2]),
                  borderRadius: BorderRadius.circular(18), border: Border.all(color: _gold)),
              padding: const EdgeInsets.all(8),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                ClipRRect(borderRadius: BorderRadius.circular(14),
                    child: Image.asset(g.logoAsset, width: 62, height: 62, fit: BoxFit.cover)),
                const SizedBox(height: 7),
                Text(g.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 12.5)),
              ])));
        })),
    ]));
}

class _MapBackdrop extends StatelessWidget {
  const _MapBackdrop();
  @override Widget build(BuildContext context) => CustomPaint(painter: _MapPainter(), size: Size.infinite);
}
class _MapPainter extends CustomPainter {
  @override void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Color(0xFF0B2A4A), Color(0xFF14507E), Color(0xFF0B2A4A)]).createShader(rect));
    final route = Paint()..color = _gold.withOpacity(0.55)..style = PaintingStyle.stroke
      ..strokeWidth = 3..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.9)
      ..cubicTo(size.width * 0.35, size.height * 0.72, size.width * 0.2, size.height * 0.45,
          size.width * 0.55, size.height * 0.38)
      ..cubicTo(size.width * 0.85, size.height * 0.32, size.width * 0.75, size.height * 0.14,
          size.width * 0.9, size.height * 0.08);
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) { canvas.drawPath(m.extractPath(d, min(d + 10, m.length)), route); d += 24; }
    }
    final wave = Paint()..color = Colors.white.withOpacity(0.14)..style = PaintingStyle.stroke..strokeWidth = 2.4;
    final rng = Random(21);
    for (var i = 0; i < 26; i++) {
      final x = rng.nextDouble() * size.width, y = rng.nextDouble() * size.height;
      canvas.drawPath(Path()..moveTo(x - 16, y)..quadraticBezierTo(x - 8, y - 7, x, y)
        ..quadraticBezierTo(x + 8, y + 7, x + 16, y), wave);
    }
    for (var i = 0; i < 40; i++) {
      canvas.drawCircle(Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
          rng.nextDouble() * 2 + 0.6, Paint()..color = _gold.withOpacity(0.5));
    }
    final xPaint = Paint()..color = _red.withOpacity(0.8)..strokeWidth = 5..strokeCap = StrokeCap.round;
    final c = Offset(size.width * 0.9, size.height * 0.08);
    canvas.drawLine(c + const Offset(-13, -13), c + const Offset(13, 13), xPaint);
    canvas.drawLine(c + const Offset(13, -13), c + const Offset(-13, 13), xPaint);
  }
  @override bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
