// Sushi Train: premium Japanese conveyor-belt restaurant.
// Splash -> home -> how-to -> level map -> game -> win/lose,
// More Games page, separate Music/Sound, backgrounding stops
// audio and belt. NO dashboard in app.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'more_games.dart';
import 'sushi.dart';

enum _Screen { splash, home, howTo, levels, playing, moreGames }

const _ink = Color(0xFF10222B);
const _deep = Color(0xFF0B2E3A);
const _teal = Color(0xFF0E7C7B);
const _cream = Color(0xFFFFF6E5);
const _red = Color(0xFFE63946);
const _gold = Color(0xFFFFC94D);
const _wood = Color(0xFF8A5A33);

class _Plate {
  _Plate(this.id, this.kind, this.x, this.row);
  final int id;
  final int kind;
  double x;
  final int row;
  bool served = false;
}

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  bool _musicOn = true;
  bool _soundOn = true;
  bool _inForeground = true;
  bool _musicReady = false;
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxAt = 0;

  int _unlocked = 1;
  int _coins = 0;
  Map<int, int> _stars = {};

  SushiLevel? _cfg;
  final Random _rng = Random();
  List<_Plate> _plates = [];
  List<int> _order = [];
  int _servedOrders = 0;
  int _hearts = 3;
  int _mistakes = 0;
  int _score = 0;
  int _combo = 0;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  bool _slowBelt = false;
  bool _hintGlow = false;
  int _plateId = 0;
  int _spawnAccMs = 0;
  int _idleMs = 0;
  Timer? _tick;
  String? _toastMsg;
  Timer? _toastTimer;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _unlocked = prefs.getInt('unlocked') ?? 1;
      _coins = prefs.getInt('coins') ?? 0;
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
      final raw = prefs.getString('stars');
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _stars = map.map((k, v) => MapEntry(int.parse(k), v as int));
      }
    } catch (_) {}
    unawaited(_startMusic());
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted && _screen == _Screen.splash) {
      setState(() => _screen = _Screen.home);
    }
  }

  Future<void> _startMusic() async {
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      _musicReady = true;
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _inForeground = true;
      if (_musicOn && _musicReady) _music.play().catchError((_) {});
    } else {
      _inForeground = false;
      _music.pause().catchError((_) {});
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _toastTimer?.cancel();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  void _playSfx(String name) {
    if (!_soundOn || !_inForeground) return;
    final player = _sfxPool[_sfxAt++ % _sfxPool.length];
    unawaited(() async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.setVolume(0.85);
        await player.play();
      } catch (_) {}
    }());
  }

  void _savePrefs() {
    final prefs = _prefs;
    if (prefs == null) return;
    prefs.setInt('unlocked', _unlocked);
    prefs.setInt('coins', _coins);
    prefs.setBool('music', _musicOn);
    prefs.setBool('sound', _soundOn);
    prefs.setString(
        'stars', jsonEncode(_stars.map((k, v) => MapEntry('$k', v))));
  }

  void _toggleMusic() {
    setState(() => _musicOn = !_musicOn);
    if (_musicOn && _inForeground && _musicReady) {
      _music.play().catchError((_) {});
    } else {
      _music.pause().catchError((_) {});
    }
    _savePrefs();
    _playSfx('click');
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
      }
    }
    _savePrefs();
    if (_soundOn) _playSfx('click');
  }

  void _toast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMsg = msg);
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toastMsg = null);
    });
  }

  void _startLevel(int level) {
    final cfg = levelConfig(level);
    _tick?.cancel();
    setState(() {
      _cfg = cfg;
      _plates = [];
      _order = generateOrder(_rng, cfg);
      _servedOrders = 0;
      _hearts = cfg.hearts;
      _mistakes = 0;
      _score = 0;
      _combo = 0;
      _ended = false;
      _won = false;
      _paused = false;
      _secondChanceUsed = false;
      _slowBelt = false;
      _hintGlow = false;
      _spawnAccMs = cfg.spawnMs;
      _idleMs = 0;
      _screen = _Screen.playing;
    });
    _playSfx('select');
    Backend.instance.log('game_start', {'level': level});
    _tick = Timer.periodic(const Duration(milliseconds: 50), (_) => _step());
  }

  void _step() {
    final cfg = _cfg;
    if (!mounted ||
        cfg == null ||
        _ended ||
        _paused ||
        !_inForeground ||
        _screen != _Screen.playing) {
      return;
    }
    const dtMs = 50;
    final speed = cfg.speed * (_slowBelt ? 0.45 : 1.0);
    _idleMs += dtMs;
    if (_idleMs > 5000 && !_hintGlow) _hintGlow = true;
    _spawnAccMs += dtMs;
    if (_spawnAccMs >= cfg.spawnMs) {
      _spawnAccMs = 0;
      final row = _plateId % 2;
      _plates.add(_Plate(_plateId++, spawnKind(_rng, cfg, _order),
          row == 0 ? -0.08 : 1.08, row));
    }
    for (final p in _plates) {
      p.x += (p.row == 0 ? 1 : -1) * speed * dtMs / 1000;
    }
    _plates.removeWhere((p) => p.served || p.x < -0.18 || p.x > 1.18);
    setState(() {});
  }

  void _tapPlate(_Plate plate) {
    final cfg = _cfg;
    if (cfg == null || _ended || _paused || plate.served) return;
    _idleMs = 0;
    _hintGlow = false;
    final remaining = serveItem(_order, plate.kind);
    if (remaining == null) {
      setState(() {
        _mistakes++;
        _combo = 0;
        _hearts--;
      });
      _playSfx('wrong');
      if (_hearts <= 0) {
        _finish(false);
      } else {
        _toast('Eta order-e nai! ❤️ $_hearts baki');
      }
      return;
    }
    plate.served = true;
    _combo++;
    setState(() {
      _order = remaining;
      _score += 20 + _combo * 5;
    });
    _playSfx(_combo >= 3 ? 'coin' : 'good');
    if (_order.isEmpty) {
      _servedOrders++;
      _score += 100;
      _playSfx('snap');
      if (_servedOrders >= cfg.ordersToServe) {
        _finish(true);
      } else {
        setState(() => _order = generateOrder(_rng, cfg));
        _toast('Order serve! 🍣 $_servedOrders/${cfg.ordersToServe}');
      }
    }
  }

  void _finish(bool won) {
    final cfg = _cfg!;
    setState(() {
      _ended = true;
      _won = won;
    });
    if (won) {
      _playSfx('win');
      final stars = starsFor(heartsLeft: _hearts, mistakes: _mistakes);
      if ((_stars[cfg.level] ?? 0) < stars) _stars[cfg.level] = stars;
      if (_unlocked < cfg.level + 1) _unlocked = cfg.level + 1;
      _coins += 30 + stars * 10;
      _savePrefs();
      Backend.instance.log('game_win', {'level': cfg.level, 'score': _score});
    } else {
      _playSfx('lose');
      Backend.instance.log('game_lose', {'level': cfg.level, 'score': _score});
    }
  }

  void _nextLevel() {
    final next = (_cfg?.level ?? 1) + 1;
    if ((_cfg?.level ?? 0) % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  Future<void> _rewarded(VoidCallback reward) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        if (mounted) reward();
      },
      onUnavailable: () {
        if (mounted) _toast('Ad ekhon ashe nai, abar try korun');
      },
    );
    if (mounted) setState(() => _adBusy = false);
  }

  Future<void> _openMoreGames() async {
    setState(() {
      _screen = _Screen.moreGames;
      _moreGamesLoading = true;
    });
    _playSfx('click');
    try {
      final cached = await MoreGamesService.instance.cached();
      if (mounted && cached.isNotEmpty) setState(() => _moreGames = cached);
      final fresh = await MoreGamesService.instance.refresh();
      if (mounted && fresh.isNotEmpty) setState(() => _moreGames = fresh);
    } catch (_) {}
    if (mounted) setState(() => _moreGamesLoading = false);
  }

  Future<void> _openStore(MoreGame g) async {
    _playSfx('click');
    Backend.instance.log('more_games_tap', {'game': g.packageId});
    try {
      await launchUrl(Uri.parse(g.storeUrl),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      _toast('Play Store khula gelo na');
    }
  }

  Widget _bg({required Widget child}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF071E28), _deep, Color(0xFF14532D)],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _LanternPainter())),
        SafeArea(child: child),
        if (_toastMsg != null)
          Positioned(
            left: 24,
            right: 24,
            bottom: 76,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: _ink.withOpacity(0.92),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _gold.withOpacity(0.6)),
              ),
              child: Text(_toastMsg!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: _cream,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
            ),
          ),
        if (_adBusy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x88000000),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: _gold),
                  SizedBox(height: 12),
                  Text('Ad load hocche…',
                      style: TextStyle(color: _cream, fontSize: 16)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _title(String text, double size) => Text(text,
      textAlign: TextAlign.center,
      style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: _cream,
          shadows: const [
            Shadow(color: _red, offset: Offset(2, 3), blurRadius: 0),
            Shadow(color: Colors.black54, offset: Offset(0, 6), blurRadius: 12),
          ]));

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {Color color = _red}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(20),
        elevation: 6,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: Colors.white, size: 26),
              const SizedBox(width: 10),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _toggleRow() {
    Widget chip(String label, IconData icon, bool on, VoidCallback tap) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Material(
            color: on ? _teal : Colors.white24,
            borderRadius: BorderRadius.circular(24),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: tap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(on ? icon : Icons.volume_off,
                      color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(label,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          ),
        );
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      chip('Music', Icons.music_note, _musicOn, _toggleMusic),
      chip('Sound', Icons.volume_up, _soundOn, _toggleSound),
    ]);
  }

  Widget _topBar(String title, VoidCallback back) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(children: [
        IconButton(
          onPressed: () {
            _playSfx('click');
            back();
          },
          icon: const Icon(Icons.arrow_back_rounded, color: _cream, size: 28),
        ),
        Expanded(
            child: Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: _cream,
                    fontSize: 22,
                    fontWeight: FontWeight.w900))),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
              color: Colors.black38, borderRadius: BorderRadius.circular(20)),
          child: Text('🪙 $_coins',
              style: const TextStyle(
                  color: _gold, fontSize: 16, fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }

  Widget _splash() => _bg(
        child: Center(
          child:
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(36),
              child: Image.asset('assets/logo.png',
                  width: 190,
                  height: 190,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      const Text('🍣', style: TextStyle(fontSize: 120))),
            ),
            const SizedBox(height: 24),
            _title('Sushi Train', 40),
            const SizedBox(height: 8),
            const Text('Belt theke sushi dhore order serve korun!',
                style: TextStyle(color: _gold, fontSize: 16)),
            const SizedBox(height: 28),
            const CircularProgressIndicator(color: _gold),
          ]),
        ),
      );

  Widget _home() => _bg(
        child: Column(children: [
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(20)),
              child: Text('🪙 $_coins',
                  style: const TextStyle(
                      color: _gold, fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ]),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: Image.asset('assets/logo.png',
                width: 160,
                height: 160,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    const Text('🍣', style: TextStyle(fontSize: 100))),
          ),
          const SizedBox(height: 16),
          _title('Sushi\nTrain', 44),
          const SizedBox(height: 6),
          Text('Level $_unlocked porjonto khula',
              style: const TextStyle(color: _cream, fontSize: 16)),
          const SizedBox(height: 18),
          _bigButton(
              'PLAY', Icons.play_arrow_rounded, () => _startLevel(_unlocked)),
          _bigButton('Levels', Icons.map_rounded,
              () => setState(() => _screen = _Screen.levels),
              color: _teal),
          _bigButton('How to Play', Icons.help_rounded,
              () => setState(() => _screen = _Screen.howTo),
              color: _wood),
          _bigButton('More Games', Icons.grid_view_rounded, _openMoreGames,
              color: const Color(0xFF6A4C93)),
          const SizedBox(height: 14),
          _toggleRow(),
          const SizedBox(height: 16),
              ]),
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _howTo() => _bg(
        child: Column(children: [
          _topBar('How to Play', () => setState(() => _screen = _Screen.home)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final (emoji, text) in const [
                  ('🚂', 'Sushi plate belt-e ghure ghure ashe — duita belt, du dike.'),
                  ('🧾', 'Uporer order card-e customer ja chaiche, thik sei sushi plate-e tap korun.'),
                  ('🍣', 'Order-er sob item serve hole notun customer asbe. Goal order sesh hole level win!'),
                  ('❤️', 'Vul plate tap korle ekta heart jabe. 3 heart sesh hole level sesh.'),
                  ('🎁', 'Rewarded ad dekhe belt slow ba extra heart nite paren.'),
                ])
                  Card(
                    color: _cream,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                    child: ListTile(
                      leading:
                          Text(emoji, style: const TextStyle(fontSize: 32)),
                      title: Text(text,
                          style: const TextStyle(
                              fontSize: 16,
                              color: _ink,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                const SizedBox(height: 16),
                Center(
                    child: _bigButton('PLAY', Icons.play_arrow_rounded,
                        () => _startLevel(_unlocked))),
              ],
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _levels() => _bg(
        child: Column(children: [
          _topBar(
              'Sushi Levels', () => setState(() => _screen = _Screen.home)),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4, mainAxisSpacing: 12, crossAxisSpacing: 12),
              itemCount: max(_unlocked + 8, 24),
              itemBuilder: (_, i) {
                final level = i + 1;
                final locked = level > _unlocked;
                final stars = _stars[level] ?? 0;
                return Material(
                  color: locked ? Colors.white24 : _cream,
                  borderRadius: BorderRadius.circular(18),
                  elevation: locked ? 0 : 4,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: locked
                        ? () => _toast('Age ager level sesh korun 🔒')
                        : () => _startLevel(level),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(locked ? '🔒' : '🍣',
                              style: const TextStyle(fontSize: 24)),
                          Text('$level',
                              style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: locked ? _cream : _ink)),
                          Text('★' * stars + '☆' * (3 - stars),
                              style: const TextStyle(
                                  color: _gold, fontSize: 13)),
                        ]),
                  ),
                );
              },
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  Widget _plateWidget(_Plate plate, double beltWidth) {
    final kind = kSushiKinds[plate.kind];
    final glow = _hintGlow && _order.contains(plate.kind);
    const size = 74.0;
    return Positioned(
      left: plate.x * beltWidth - size / 2,
      top: plate.row == 0 ? 6 : 104,
      child: GestureDetector(
        onTap: () => _tapPlate(plate),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [
              Colors.white,
              Color(kind.topColor).withOpacity(0.55),
              Color(kind.accent),
            ], stops: const [0.45, 0.78, 1]),
            border:
                Border.all(color: glow ? _gold : Colors.white, width: glow ? 5 : 3),
            boxShadow: [
              BoxShadow(
                  color: glow ? _gold.withOpacity(0.9) : Colors.black45,
                  blurRadius: glow ? 18 : 8,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: Center(
              child: Text(kind.emoji, style: const TextStyle(fontSize: 36))),
        ),
      ),
    );
  }

  Widget _playing() {
    final cfg = _cfg!;
    return _bg(
      child: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
            child: Row(children: [
              IconButton(
                onPressed: () => setState(() => _paused = true),
                icon: const Icon(Icons.pause_circle_filled,
                    color: _cream, size: 32),
              ),
              Text('Level ${cfg.level}',
                  style: const TextStyle(
                      color: _cream,
                      fontSize: 20,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              Text('⭐ $_score',
                  style: const TextStyle(
                      color: _gold,
                      fontSize: 17,
                      fontWeight: FontWeight.w800)),
              const SizedBox(width: 10),
              Text('❤️' * _hearts + '🤍' * max(0, 3 - _hearts),
                  style: const TextStyle(fontSize: 15)),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: _cream,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _gold, width: 2.5),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black45,
                    blurRadius: 10,
                    offset: Offset(0, 4))
              ],
            ),
            child: Row(children: [
              const Text('🧑‍🍳', style: TextStyle(fontSize: 30)),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final k in _order)
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Color(kSushiKinds[k].topColor)
                              .withOpacity(0.35),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: Color(kSushiKinds[k].accent), width: 1.6),
                        ),
                        child: Text(kSushiKinds[k].emoji,
                            style: const TextStyle(fontSize: 26)),
                      ),
                    if (_order.isEmpty)
                      const Text('Serve hoyeche! 🎉',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: _ink)),
                  ],
                ),
              ),
              Text('$_servedOrders/${cfg.ordersToServe} 🧾',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900, color: _ink)),
            ]),
          ),
          if (_combo >= 2)
            Text('🔥 Combo x$_combo',
                style: const TextStyle(
                    color: _gold, fontSize: 16, fontWeight: FontWeight.w900)),
          const Spacer(),
          LayoutBuilder(builder: (context, cons) {
            final w = cons.maxWidth;
            return Container(
              height: 196,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF263238),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: _wood, width: 6),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(children: [
                  Positioned.fill(
                      child: CustomPaint(painter: _BeltPainter())),
                  for (final p in _plates) _plateWidget(p, w - 8),
                ]),
              ),
            );
          }),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _powerChip('🐢 Slow Belt', _slowBelt, () {
              if (_slowBelt) return;
              _rewarded(() {
                setState(() => _slowBelt = true);
                _toast('Belt slow hoyeche 🐢');
                Timer(const Duration(seconds: 25), () {
                  if (mounted) setState(() => _slowBelt = false);
                });
              });
            }),
            _powerChip('❤️ +Heart', false, () {
              _rewarded(() {
                setState(() => _hearts = min(_hearts + 1, 5));
                _toast('Extra heart ❤️');
              });
            }),
            _powerChip('💡 Hint', _hintGlow, () {
              setState(() {
                _hintGlow = true;
                _idleMs = 0;
              });
              _playSfx('hint');
            }),
          ]),
          const Spacer(),
          const BannerAdBox(),
        ]),
        if (_paused && !_ended) _pausePopup(),
        if (_ended) _endPopup(),
      ]),
    );
  }

  Widget _powerChip(String label, bool active, VoidCallback tap) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Material(
          color: active ? _gold : _teal,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: tap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Text(label,
                  style: TextStyle(
                      color: active ? _ink : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      );

  Widget _popupCard(List<Widget> children) => Positioned.fill(
        child: ColoredBox(
          color: const Color(0xAA000000),
          child: Center(
            child: Container(
              margin: const EdgeInsets.all(28),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _cream,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: _gold, width: 3),
              ),
              child:
                  Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      );

  Widget _pausePopup() => _popupCard([
        const Text('⏸️ Pause',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
        const SizedBox(height: 12),
        _toggleRow(),
        const SizedBox(height: 8),
        _bigButton('Resume', Icons.play_arrow_rounded,
            () => setState(() => _paused = false)),
        _bigButton(
            'Restart', Icons.refresh_rounded, () => _startLevel(_cfg!.level),
            color: _teal),
        _bigButton(
            'Home',
            Icons.home_rounded,
            () => setState(() {
                  _paused = false;
                  _screen = _Screen.home;
                }),
            color: _wood),
      ]);

  Widget _endPopup() {
    final stars = starsFor(heartsLeft: _hearts, mistakes: _mistakes);
    return _popupCard([
      Text(_won ? '🎉 Level Complete!' : '💔 Heart Sesh!',
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 27, fontWeight: FontWeight.w900, color: _ink)),
      const SizedBox(height: 8),
      if (_won)
        Text('★' * stars + '☆' * (3 - stars),
            style: const TextStyle(fontSize: 40, color: _gold)),
      Text('Score: $_score   🪙 $_coins',
          style: const TextStyle(
              fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
      const SizedBox(height: 10),
      if (_won)
        _bigButton('Next Level', Icons.arrow_forward_rounded, _nextLevel)
      else if (!_secondChanceUsed)
        _bigButton('🎁 Second Chance', Icons.favorite_rounded, () {
          _rewarded(() {
            setState(() {
              _secondChanceUsed = true;
              _ended = false;
              _hearts = 2;
            });
            _toast('Abar chance! ❤️❤️');
          });
        }),
      _bigButton(
          'Play Again', Icons.refresh_rounded, () => _startLevel(_cfg!.level),
          color: _teal),
      _bigButton('Home', Icons.home_rounded,
          () => setState(() => _screen = _Screen.home),
          color: _wood),
    ]);
  }

  Widget _moreGamesScreen() => _bg(
        child: Column(children: [
          _topBar('More Games', () => setState(() => _screen = _Screen.home)),
          if (_moreGamesLoading)
            const Padding(
              padding: EdgeInsets.all(6),
              child: LinearProgressIndicator(color: _gold),
            ),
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
                return Material(
                  color: _cream,
                  borderRadius: BorderRadius.circular(18),
                  elevation: 4,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _openStore(g),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.asset(g.logoAsset,
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                        width: 64,
                                        height: 64,
                                        decoration: BoxDecoration(
                                          gradient:
                                              LinearGradient(colors: g.colors),
                                          borderRadius:
                                              BorderRadius.circular(16),
                                        ),
                                        child: Center(
                                            child: Text(g.emoji,
                                                style: const TextStyle(
                                                    fontSize: 32))),
                                      )),
                            ),
                            const SizedBox(height: 6),
                            Text(g.name,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: _ink)),
                          ]),
                    ),
                  ),
                );
              },
            ),
          ),
          const BannerAdBox(),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: switch (_screen) {
        _Screen.splash => _splash(),
        _Screen.home => _home(),
        _Screen.howTo => _howTo(),
        _Screen.levels => _levels(),
        _Screen.playing => _playing(),
        _Screen.moreGames => _moreGamesScreen(),
      },
    );
  }
}

class _LanternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(40);
    for (var i = 0; i < 26; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.55;
      final r = 3 + rng.nextDouble() * 7;
      canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..color = (i.isEven ? _red : _gold).withOpacity(0.20)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BeltPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final slat = Paint()..color = Colors.white.withOpacity(0.10);
    for (double x = 0; x < size.width; x += 34) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 14, size.height), slat);
    }
    final rail = Paint()
      ..color = _gold.withOpacity(0.75)
      ..strokeWidth = 4;
    canvas.drawLine(Offset(0, size.height / 2),
        Offset(size.width, size.height / 2), rail);
    final arrow = Paint()..color = Colors.white.withOpacity(0.35);
    for (double x = 30; x < size.width; x += 90) {
      canvas.drawPath(
          Path()
            ..moveTo(x, 38)
            ..lineTo(x + 16, 48)
            ..lineTo(x, 58)
            ..close(),
          arrow);
      canvas.drawPath(
          Path()
            ..moveTo(x + 40, size.height - 38)
            ..lineTo(x + 24, size.height - 48)
            ..lineTo(x + 40, size.height - 58)
            ..close(),
          arrow);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
