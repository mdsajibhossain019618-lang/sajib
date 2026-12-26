// Kite Festival — saffron/turquoise/fuchsia festival sky.
// Splash->Home->HowTo->Game->Win/Lose, level select, More Games 50
// logo+name (remote Firestore + bundled fallback), rewarded TEST
// power-ups Hint/Untangle/Wind Gust/+30s, banner, interstitial every
// 10 levels, separate Music/Sound, background pause. No dashboard.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ads.dart';
import 'backend.dart';
import 'kite.dart';
import 'more_games.dart';
import 'push.dart';

const _kites = <(String, Color, Color, Color)>[
  ('Saffron', Color(0xFFFFE3B3), Color(0xFFFF8A00), Color(0xFFB34A00)),
  ('Turquoise', Color(0xFFB8FFF4), Color(0xFF00C2B8), Color(0xFF006B73)),
  ('Fuchsia', Color(0xFFFFC7EC), Color(0xFFE91E9C), Color(0xFF8E0E5E)),
  ('Leaf', Color(0xFFD8FFB8), Color(0xFF58C927), Color(0xFF2E7D12)),
  ('Sky', Color(0xFFC4E8FF), Color(0xFF2E9BFF), Color(0xFF0B4F9E)),
  ('Royal', Color(0xFFE3D4FF), Color(0xFF7B4DFF), Color(0xFF3E1A9E)),
];

class _Audio {
  final music = AudioPlayer(), sfx = AudioPlayer();
  bool musicOn = true, soundOn = true, _started = false;
  Future<void> startMusic() async {
    if (_started) { if (musicOn) await music.play(); return; }
    _started = true;
    try {
      await music.setAsset('assets/audio/music.wav');
      await music.setLoopMode(LoopMode.one);
      await music.setVolume(0.42);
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

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _audio = _Audio(), _rng = Random();
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _level = 1, _unlocked = 1, _coins = 0, _best = 0;
  KiteBoard? _board;
  LevelSpec _spec = specForLevel(1);
  int _score = 0, _combo = 0, _hearts = 3, _seconds = 0;
  final Set<int> _flying = {};
  int? _hintId, _shakeId;
  bool _busy = false, _paused = false, _adBusy = false, _secondUsed = false;
  String _loseReason = '', _floatText = '';
  int _floatSeq = 0, _entranceKey = 0;
  Timer? _timer;
  List<MoreGame> _moreGames = kMoreGames;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);

  @override void initState() {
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
    if (m != null && mounted) {
      _toast(pushToastText(title: m.notification?.title,
          body: m.notification?.body, data: m.data));
    }
  }

  @override void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) {
      _audio.pauseAll(); _timer?.cancel();
    } else if (s == AppLifecycleState.resumed) {
      _audio.resume();
      if (_screen == _Screen.game && !_paused) _startTimer();
    }
  }

  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel(); _pulse.dispose(); super.dispose();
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

  Future<void> _save() async {
    await _prefs?.setInt('unlocked', _unlocked);
    await _prefs?.setInt('coins', _coins);
    await _prefs?.setInt('best', _best);
    await _prefs?.setBool('music', _audio.musicOn);
    await _prefs?.setBool('sound', _audio.soundOn);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg), duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 70)));
  }

  void _float(String t) => setState(() { _floatText = t; _floatSeq++; });

  void _startLevel(int level) {
    _spec = specForLevel(level);
    setState(() {
      _level = level; _board = generateBoard(_spec, _rng);
      _score = 0; _combo = 0; _hearts = 3; _seconds = _spec.seconds;
      _flying.clear(); _hintId = null; _busy = false; _paused = false;
      _secondUsed = false; _entranceKey++; _screen = _Screen.game;
    });
    Backend.instance.log('game_start', {'level': level});
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _screen != _Screen.game || _paused || _busy) return;
      setState(() => _seconds--);
      if (_seconds <= 5 && _seconds > 0) _audio.play('tick');
      if (_seconds <= 0) _lose('Somoy sesh!');
    });
  }

  Future<void> _tapKite(Kite k) async {
    final b = _board!;
    if (_busy || _paused || k.gone) return;
    if (!b.isCorrect(k)) {
      _audio.play('wrong');
      setState(() { _shakeId = k.id; _hearts--; _combo = 0; });
      _toast(b.isFree(k)
          ? 'FREE rong ${_kites[b.freeColor].$1} — oi rong-er ghuri katun!'
          : 'Ei ghuri pechano (knot) — age badha ghuri katun!');
      await Future.delayed(const Duration(milliseconds: 350));
      if (mounted) setState(() => _shakeId = null);
      if (_hearts <= 0) _lose('Heart sesh!');
      return;
    }
    _busy = true; _audio.play('pop');
    setState(() => _flying.add(k.id));
    await Future.delayed(const Duration(milliseconds: 520));
    if (!mounted) return;
    final gained = cutScore(_combo); // banks after fly animation
    setState(() {
      k.gone = true; _flying.remove(k.id); _combo++;
      _score += gained; _hintId = null; _busy = false;
    });
    _float('+$gained');
    if (_combo % 3 == 0) _audio.play('cascade');
    if (b.cleared) _win();
  }

  void _win() {
    _timer?.cancel(); _audio.play('win');
    _score += _seconds * 5 + _hearts * 50;
    _coins += 20 + _level;
    if (_score > _best) _best = _score;
    if (_level >= _unlocked) _unlocked = _level + 1;
    _save();
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    Backend.instance.log('level_up', {'level': _level + 1});
    PushService.instance.updateProfile({'score': _score, 'level': _level, 'game': 'Kite Festival'});
    setState(() => _screen = _Screen.win);
  }

  void _lose(String reason) {
    if (_screen != _Screen.game) return;
    _timer?.cancel(); _audio.play('lose'); _loseReason = reason;
    if (_score > _best) _best = _score;
    _save();
    Backend.instance.log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
    setState(() => _screen = _Screen.lose);
  }

  void _next() {
    final n = _level + 1;
    if (_level % 10 == 0) {
      Ads.instance.showInterstitial(() => _startLevel(n));
    } else { _startLevel(n); }
  }

  Future<void> _rewarded(VoidCallback apply) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () { if (mounted) { setState(() => _adBusy = false); apply(); } },
      onUnavailable: () {
        if (mounted) {
          setState(() => _adBusy = false);
          _toast('Ad load hoyni — internet on kore abar tap korun.');
        }
      },
    );
  }

  void _power(String kind) {
    final b = _board!;
    _audio.play('click');
    _rewarded(() {
      setState(() {
        switch (kind) {
          case 'hint':
            final c = b.remaining.where(b.isCorrect).toList();
            if (c.isNotEmpty) _hintId = c.first.id;
            _audio.play('hint');
          case 'untangle':
            final k = b.untangleOne();
            _toast(k == null ? 'Pechano ghuri nai!' : 'Ekta ghuri khule gelo!');
            _audio.play('shuffle');
          case 'gust':
            final cut = b.gust(3);
            _score += cut.length * 100;
            _float('Wind Gust +${cut.length * 100}');
            _audio.play('rainbow');
            if (b.cleared) { _win(); return; }
          case 'time':
            _seconds += 30; _float('+30s');
        }
      });
    });
  }

  void _secondChance() => _rewarded(() {
        setState(() {
          _secondUsed = true; _hearts = 2;
          _seconds = max(_seconds, 30); _screen = _Screen.game;
        });
        _startTimer();
      });

  @override Widget build(BuildContext context) => Scaffold(
        body: Stack(children: [
          const Positioned.fill(child: _Sky()),
          SafeArea(child: Column(children: [
            Expanded(child: _body()), const BannerAdBox(),
          ])),
          if (_adBusy)
            const Positioned.fill(child: ColoredBox(
                color: Color(0x88000000),
                child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: Colors.white),
                  SizedBox(height: 12),
                  Text('TEST AD load hocche…',
                      style: TextStyle(color: Colors.white, fontSize: 16)),
                ])))),
        ]),
      );

  Widget _body() => switch (_screen) {
        _Screen.splash => _splash(),
        _Screen.home => _home(),
        _Screen.howTo => _howTo(),
        _Screen.game => _game(),
        _Screen.win => _end(true),
        _Screen.lose => _end(false),
        _Screen.moreGames => _more(),
      };

  Widget _splash() => Center(child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) => Transform.scale(
          scale: 0.94 + _pulse.value * 0.08,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(borderRadius: BorderRadius.circular(32),
                child: Image.asset('assets/logo.png', width: 170, height: 170)),
            const SizedBox(height: 18),
            const Text('KITE FESTIVAL', style: TextStyle(fontSize: 34,
                fontWeight: FontWeight.w900, color: Colors.white,
                letterSpacing: 1.5,
                shadows: [Shadow(color: Colors.black38, blurRadius: 8)])),
            const SizedBox(height: 10),
            const CircularProgressIndicator(color: Colors.white),
          ]),
        ),
      ));

  Widget _pill(String t, IconData i) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.88),
            borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 18, color: const Color(0xFFE91E9C)),
          const SizedBox(width: 6),
          Text(t, style: const TextStyle(fontWeight: FontWeight.w800,
              color: Color(0xFF123A5E))),
        ]),
      );

  Widget _bigButton(String t, Color c, VoidCallback onTap, {IconData? icon}) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 6),
        child: SizedBox(width: 270, height: 58,
          child: ElevatedButton.icon(
            onPressed: () { _audio.play('click'); onTap(); },
            icon: Icon(icon ?? Icons.play_arrow, color: Colors.white),
            label: Text(t, style: const TextStyle(fontSize: 19,
                fontWeight: FontWeight.w900, color: Colors.white)),
            style: ElevatedButton.styleFrom(backgroundColor: c, elevation: 8,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20))),
          )));

  Widget _home() => SingleChildScrollView(child: Column(children: [
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _pill('$_coins', Icons.monetization_on),
          _pill('Best $_best', Icons.emoji_events),
          _pill('Level $_unlocked', Icons.flag),
        ]),
        const SizedBox(height: 16),
        AnimatedBuilder(animation: _pulse, builder: (_, __) =>
            Transform.translate(offset: Offset(0, sin(_pulse.value * pi) * -8),
              child: ClipRRect(borderRadius: BorderRadius.circular(36),
                  child: Image.asset('assets/logo.png', width: 190, height: 190)))),
        const Text('KITE FESTIVAL', style: TextStyle(fontSize: 32,
            fontWeight: FontWeight.w900, color: Colors.white,
            shadows: [Shadow(color: Colors.black38, blurRadius: 8)])),
        const Text('FREE rong-er ghuri kete uriye din!',
            style: TextStyle(color: Colors.white, fontSize: 16)),
        const SizedBox(height: 14),
        _bigButton('PLAY  •  Level $_unlocked', const Color(0xFFE91E9C),
            () => _startLevel(_unlocked)),
        _bigButton('Level Select', const Color(0xFF00A8A0), _levelSelect,
            icon: Icons.grid_view),
        _bigButton('How to Play', const Color(0xFFFF8A00),
            () => setState(() => _screen = _Screen.howTo), icon: Icons.help),
        _bigButton('More Games', const Color(0xFF7B4DFF),
            () => setState(() => _screen = _Screen.moreGames), icon: Icons.apps),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _toggle('Music', _audio.musicOn, (v) async {
            setState(() => _audio.musicOn = v); _save();
            if (v) { await _audio.startMusic(); } else { await _audio.music.pause(); }
          }),
          const SizedBox(width: 12),
          _toggle('Sound', _audio.soundOn, (v) {
            setState(() => _audio.soundOn = v); _save();
          }),
        ]),
        const SizedBox(height: 16),
      ]));

  Widget _toggle(String t, bool v, ValueChanged<bool> on) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.88),
            borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
          Switch(value: v, onChanged: on),
        ]),
      );

  void _levelSelect() => showModalBottomSheet(
        context: context,
        builder: (_) => GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5, mainAxisSpacing: 10, crossAxisSpacing: 10),
          itemCount: max(_unlocked + 9, 20),
          itemBuilder: (_, i) {
            final lv = i + 1, open = lv <= _unlocked;
            return ElevatedButton(
              onPressed: open ? () { Navigator.pop(context); _startLevel(lv); } : null,
              style: ElevatedButton.styleFrom(
                  backgroundColor: open ? const Color(0xFFFF8A00) : Colors.grey.shade300,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(open ? '$lv' : '🔒',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            );
          },
        ),
      );

  Widget _howTo() => Padding(padding: const EdgeInsets.all(22),
        child: Column(children: [
          const Text('How to Play', style: TextStyle(fontSize: 28,
              fontWeight: FontWeight.w900, color: Colors.white)),
          const SizedBox(height: 16),
          Container(padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.92),
                borderRadius: BorderRadius.circular(20)),
            child: const Text(
              '🪁 Upor-e FREE rong dekhabe.\n\n'
              '✂️ Sei rong-er ujjol (pechano na) ghuri tap korle kete ure jabe.\n\n'
              '🪢 Dim + knot ghuri pechano — age badha ghuri katun.\n\n'
              '❤️ Bhul tap-e heart kombe. Combo-te score barbe!\n\n'
              '🎁 Hint / Untangle / Wind Gust / +30s — rewarded TEST ad dekhe paben.',
              style: TextStyle(fontSize: 17, height: 1.35))),
          const SizedBox(height: 16),
          _bigButton('PLAY', const Color(0xFFE91E9C), () => _startLevel(_unlocked)),
          _bigButton('Home', const Color(0xFF00A8A0),
              () => setState(() => _screen = _Screen.home), icon: Icons.home),
        ]));

  Widget _game() {
    final b = _board!, free = _kites[b.freeColor];
    final cols = b.kites.length <= 12 ? 4 : 5;
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          IconButton(onPressed: () => setState(() => _paused = !_paused),
              icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                  color: Colors.white, size: 30)),
          Expanded(child: Text('Level $_level   ⭐ $_score',
              style: const TextStyle(color: Colors.white, fontSize: 19,
                  fontWeight: FontWeight.w900))),
          Text('❤️' * _hearts + '🤍' * (3 - _hearts),
              style: const TextStyle(fontSize: 16)),
          const SizedBox(width: 8),
          Text('⏰ $_seconds', style: TextStyle(
              color: _seconds <= 10 ? Colors.red.shade100 : Colors.white,
              fontSize: 18, fontWeight: FontWeight.w900)),
        ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
        child: LinearProgressIndicator(
          value: (_spec.kites - b.remaining.length) / _spec.kites,
          minHeight: 10, borderRadius: BorderRadius.circular(8),
          backgroundColor: Colors.white30, color: const Color(0xFFFFD54F))),
      const SizedBox(height: 8),
      AnimatedBuilder(animation: _pulse, builder: (_, __) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
                gradient: LinearGradient(colors: [free.$2, free.$3]),
                borderRadius: BorderRadius.circular(22),
                boxShadow: [BoxShadow(
                    color: free.$3.withOpacity(0.5 + _pulse.value * 0.4),
                    blurRadius: 16)]),
            child: Text('FREE: ${free.$1}  •  Combo x${comboMultiplier(_combo)}',
                style: const TextStyle(color: Colors.white, fontSize: 18,
                    fontWeight: FontWeight.w900)))),
      if (_floatText.isNotEmpty)
        TweenAnimationBuilder<double>(key: ValueKey(_floatSeq),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 700),
          builder: (_, v, __) => Opacity(opacity: 1 - v,
              child: Transform.translate(offset: Offset(0, -18 * v),
                  child: Text(_floatText, style: const TextStyle(
                      color: Colors.yellow, fontSize: 22,
                      fontWeight: FontWeight.w900))))),
      Expanded(child: _paused
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Paused', style: TextStyle(color: Colors.white,
                  fontSize: 30, fontWeight: FontWeight.w900)),
              _bigButton('Resume', const Color(0xFF00A8A0),
                  () => setState(() => _paused = false)),
              _bigButton('Home', const Color(0xFFFF8A00), () {
                _timer?.cancel();
                setState(() { _paused = false; _screen = _Screen.home; });
              }, icon: Icons.home),
            ]))
          : GridView.builder(
              key: ValueKey(_entranceKey),
              padding: const EdgeInsets.all(14),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6),
              itemCount: b.kites.length,
              itemBuilder: (_, i) {
                final k = b.kites[i];
                if (k.gone) return const SizedBox.shrink();
                final isFree = b.isFree(k), flying = _flying.contains(k.id);
                return TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 300 + i * 35),
                  builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1),
                      child: Transform.scale(scale: 0.6 + 0.4 * v, child: child)),
                  child: AnimatedBuilder(animation: _pulse, builder: (_, __) {
                    final bob = sin((_pulse.value + i * 0.13) * pi * 2) * 3;
                    return Transform.translate(
                      offset: Offset(
                          _shakeId == k.id ? sin(_pulse.value * pi * 8) * 5 : 0,
                          flying ? -90 : bob),
                      child: AnimatedOpacity(opacity: flying ? 0 : 1,
                        duration: const Duration(milliseconds: 480),
                        child: GestureDetector(onTap: () => _tapKite(k),
                          child: CustomPaint(
                            painter: _KitePainter(palette: _kites[k.color],
                                tangled: !isFree, hinted: _hintId == k.id,
                                glow: isFree && k.color == b.freeColor),
                            child: const SizedBox.expand()))));
                  }),
                );
              })),
      Padding(padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _powerBtn('💡 Hint', () => _power('hint')),
          _powerBtn('🪢 Untangle', () => _power('untangle')),
          _powerBtn('🌬 Gust', () => _power('gust')),
          _powerBtn('⏰ +30s', () => _power('time')),
        ])),
    ]);
  }

  Widget _powerBtn(String t, VoidCallback on) => ElevatedButton(
        onPressed: on,
        style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.92),
            foregroundColor: const Color(0xFF8E0E5E),
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
      );

  Widget _end(bool win) => Center(child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(win ? '🎉' : '🪁', style: const TextStyle(fontSize: 72)),
          Text(win ? 'Level $_level Complete!' : _loseReason,
              style: const TextStyle(color: Colors.white, fontSize: 28,
                  fontWeight: FontWeight.w900)),
          if (win) Text('⭐⭐⭐\nScore $_score   🪙 $_coins',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 20)),
          const SizedBox(height: 16),
          if (win) _bigButton('Next Level', const Color(0xFFE91E9C), _next),
          if (!win && !_secondUsed)
            _bigButton('Second Chance (TEST ad)', const Color(0xFFE91E9C),
                _secondChance, icon: Icons.favorite),
          _bigButton('Replay', const Color(0xFFFF8A00),
              () => _startLevel(_level), icon: Icons.replay),
          _bigButton('Home', const Color(0xFF00A8A0),
              () => setState(() => _screen = _Screen.home), icon: Icons.home),
        ])));

  Widget _more() => Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          IconButton(onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: Colors.white)),
          const Text('More Games', style: TextStyle(color: Colors.white,
              fontSize: 24, fontWeight: FontWeight.w900)),
        ])),
        Expanded(child: GridView.builder(
          padding: const EdgeInsets.all(14),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 12,
              childAspectRatio: 0.78),
          itemCount: _moreGames.length,
          itemBuilder: (_, i) {
            final g = _moreGames[i];
            return GestureDetector(
              onTap: () async {
                final uri = Uri.parse(g.storeUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: Container(
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.92),
                    borderRadius: BorderRadius.circular(18)),
                padding: const EdgeInsets.all(8),
                child: Column(children: [
                  Expanded(child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(g.logoAsset, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Center(child: Text(g.emoji,
                              style: const TextStyle(fontSize: 40)))))),
                  const SizedBox(height: 6),
                  Text(g.name, maxLines: 2, textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                ])),
            );
          })),
      ]);
}

class _Sky extends StatelessWidget {
  const _Sky();
  @override Widget build(BuildContext context) =>
      CustomPaint(painter: _SkyPainter());
}

class _SkyPainter extends CustomPainter {
  @override void paint(Canvas c, Size s) {
    final rect = Offset.zero & s;
    c.drawRect(rect, Paint()..shader = const LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [Color(0xFF19B8D6), Color(0xFF7FE3E0), Color(0xFFFFE8C2)],
    ).createShader(rect));
    final sun = Offset(s.width * 0.84, s.height * 0.10);
    c.drawCircle(sun, 46, Paint()..color = const Color(0xFFFFD54F).withOpacity(0.35));
    c.drawCircle(sun, 30, Paint()..color = const Color(0xFFFFC107));
    final cloud = Paint()..color = Colors.white.withOpacity(0.85);
    for (final (x, y, r) in [(0.16, 0.14, 26.0), (0.62, 0.22, 20.0), (0.30, 0.34, 16.0)]) {
      final o = Offset(s.width * x, s.height * y);
      c.drawCircle(o, r, cloud);
      c.drawCircle(o + Offset(r, 4), r * 0.75, cloud);
      c.drawCircle(o - Offset(r, 2), r * 0.7, cloud);
    }
    const cols = [Color(0xFFFF8A00), Color(0xFFE91E9C), Color(0xFF00C2B8),
      Color(0xFF58C927), Color(0xFF7B4DFF)];
    final path = Path()..moveTo(0, 26);
    path.quadraticBezierTo(s.width / 2, 74, s.width, 26);
    c.drawPath(path, Paint()..color = Colors.white70..strokeWidth = 2
      ..style = PaintingStyle.stroke);
    for (var i = 0; i < 12; i++) {
      final t = (i + 0.5) / 12, x = s.width * t, y = 26 + 96 * t * (1 - t);
      c.drawPath(Path()..moveTo(x - 13, y)..lineTo(x + 13, y)
        ..lineTo(x, y + 24)..close(), Paint()..color = cols[i % cols.length]);
    }
    for (final (x, y, col) in [
      (0.10, 0.48, const Color(0xFFE91E9C)),
      (0.90, 0.42, const Color(0xFFFF8A00)),
      (0.78, 0.62, const Color(0xFF7B4DFF)),
    ]) {
      final o = Offset(s.width * x, s.height * y);
      c.drawPath(Path()..moveTo(o.dx, o.dy - 16)..lineTo(o.dx + 12, o.dy)
        ..lineTo(o.dx, o.dy + 20)..lineTo(o.dx - 12, o.dy)..close(),
        Paint()..color = col.withOpacity(0.55));
    }
  }
  @override bool shouldRepaint(_) => false;
}

class _KitePainter extends CustomPainter {
  final (String, Color, Color, Color) palette;
  final bool tangled, hinted, glow;
  _KitePainter({required this.palette, required this.tangled,
      required this.hinted, required this.glow});
  @override void paint(Canvas c, Size s) {
    final cx = s.width / 2;
    final top = Offset(cx, s.height * 0.04);
    final right = Offset(s.width * 0.94, s.height * 0.40);
    final bottom = Offset(cx, s.height * 0.78);
    final left = Offset(s.width * 0.06, s.height * 0.40);
    final body = Path()..moveTo(top.dx, top.dy)..lineTo(right.dx, right.dy)
      ..lineTo(bottom.dx, bottom.dy)..lineTo(left.dx, left.dy)..close();
    if (glow || hinted) {
      c.drawPath(body, Paint()
        ..color = (hinted ? Colors.yellow : palette.$3).withOpacity(0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    }
    final dim = tangled ? 0.45 : 1.0;
    c.drawPath(body, Paint()..shader = LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [palette.$2.withOpacity(dim), palette.$3.withOpacity(dim),
        palette.$4.withOpacity(dim)],
    ).createShader(Offset.zero & s));
    final spine = Paint()..color = Colors.white.withOpacity(0.75 * dim)
      ..strokeWidth = 2.4;
    c.drawLine(top, bottom, spine);
    c.drawLine(left, right, spine);
    c.drawPath(Path()..moveTo(top.dx, top.dy)..lineTo(right.dx, right.dy)
      ..lineTo(cx, s.height * 0.40)..close(),
      Paint()..color = Colors.white.withOpacity(0.28 * dim));
    c.drawPath(body, Paint()..color = palette.$4.withOpacity(dim)
      ..style = PaintingStyle.stroke..strokeWidth = 2.6);
    final tp = Path()..moveTo(bottom.dx, bottom.dy);
    tp.quadraticBezierTo(cx - 12, s.height * 0.90, cx + 8, s.height * 0.99);
    c.drawPath(tp, Paint()..color = palette.$4.withOpacity(dim)
      ..strokeWidth = 2..style = PaintingStyle.stroke);
    for (var i = 0; i < 3; i++) {
      c.drawCircle(Offset(cx + (i.isEven ? -7 : 7), s.height * (0.84 + i * 0.06)),
          4.2, Paint()..color = palette.$3.withOpacity(dim));
    }
    if (tangled) {
      final o = Offset(cx, s.height * 0.40);
      c.drawCircle(o, 11, Paint()..color = const Color(0xFF5D4037));
      c.drawCircle(o, 11, Paint()..color = Colors.white
        ..style = PaintingStyle.stroke..strokeWidth = 2);
      final tp2 = TextPainter(
          text: const TextSpan(text: '🪢', style: TextStyle(fontSize: 12)),
          textDirection: TextDirection.ltr)..layout();
      tp2.paint(c, o - Offset(tp2.width / 2, tp2.height / 2));
    }
  }
  @override bool shouldRepaint(_KitePainter o) =>
      o.tangled != tangled || o.hinted != hinted || o.glow != glow ||
      o.palette != palette;
}
