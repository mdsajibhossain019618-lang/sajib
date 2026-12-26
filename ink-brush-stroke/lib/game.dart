// Ink Brush Stroke — premium sumi-e one-stroke painting puzzle.
// Splash -> home -> how-to / level select / More Games -> game ->
// win/lose. Separate Music/Sound toggles; leaving the app stops all
// audio. No dashboard in this app (owner dashboard is separate).
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'more_games.dart';
import 'stroke.dart';

const _ink = Color(0xFF1B2430);
const _inkSoft = Color(0xFF334155);
const _paper = Color(0xFFF7F0DC);
const _paperDeep = Color(0xFFEFE3C2);
const _vermilion = Color(0xFFD64533);
const _gold = Color(0xFFC99A2E);
const _jade = Color(0xFF2E7D6B);

enum _Screen { splash, home, howto, levels, more, playing }

enum _Popup { none, win, lose, pause, settings }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  _Screen _screen = _Screen.splash;
  _Popup _popup = _Popup.none;
  SharedPreferences? _prefs;
  bool _musicOn = true;
  bool _soundOn = true;
  bool _inForeground = true;
  bool _adBusy = false;

  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  int _unlocked = 1;
  int _coins = 0;
  int _bestScore = 0;
  Map<int, int> _stars = {};

  StrokeGame? _game;
  Cell? _hintCell;
  Timer? _hintTimer;
  int _elapsedSec = 0;
  Timer? _clock;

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
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
      _unlocked = prefs.getInt('unlocked') ?? 1;
      _coins = prefs.getInt('coins') ?? 0;
      _bestScore = prefs.getInt('best_score') ?? 0;
      final raw = prefs.getString('stars') ?? '';
      _stars = {
        for (final part in raw.split(','))
          if (part.contains(':'))
            int.parse(part.split(':')[0]): int.parse(part.split(':')[1]),
      };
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
      await _music.setVolume(0.55);
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  void _playSfx(String name) {
    if (!_soundOn || !_inForeground) return;
    final player = _sfxPool[_sfxNext++ % _sfxPool.length];
    unawaited(() async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.play();
      } catch (_) {}
    }());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    _inForeground = fg;
    if (!fg) {
      unawaited(_music.pause().catchError((_) {}));
      for (final p in _sfxPool) {
        unawaited(p.pause().catchError((_) {}));
      }
      _clock?.cancel();
    } else {
      if (_musicOn) unawaited(_music.play().catchError((_) {}));
      if (_screen == _Screen.playing && _popup == _Popup.none) _startClock();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hintTimer?.cancel();
    _clock?.cancel();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setBool('music', _musicOn);
      await prefs.setBool('sound', _soundOn);
      await prefs.setInt('unlocked', _unlocked);
      await prefs.setInt('coins', _coins);
      await prefs.setInt('best_score', _bestScore);
      await prefs.setString(
          'stars', _stars.entries.map((e) => '${e.key}:${e.value}').join(','));
    } catch (_) {}
  }

  void _toggleMusic() {
    setState(() => _musicOn = !_musicOn);
    if (_musicOn && _inForeground) {
      unawaited(_music.play().catchError((_) {}));
    } else {
      unawaited(_music.pause().catchError((_) {}));
    }
    _save();
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        unawaited(p.pause().catchError((_) {}));
      }
    }
    _save();
  }

  void _startLevel(int level) {
    _playSfx('select');
    setState(() {
      _game = StrokeGame(generateLevel(level));
      _hintCell = null;
      _popup = _Popup.none;
      _screen = _Screen.playing;
      _elapsedSec = 0;
    });
    Backend.instance.log('game_start', {'level': level});
    _startClock();
    _armIdleHint();
  }

  void _startClock() {
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _screen == _Screen.playing && _popup == _Popup.none) {
        setState(() => _elapsedSec++);
      }
    });
  }

  void _armIdleHint() {
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || _screen != _Screen.playing || _popup != _Popup.none) {
        return;
      }
      final hint = _game?.hint();
      if (hint != null) setState(() => _hintCell = hint);
    });
  }

  void _touchCell(Cell cell) {
    final game = _game;
    if (game == null || _popup != _Popup.none || _adBusy) return;
    if (game.path.length > 1 && cell == game.path[game.path.length - 2]) {
      setState(() {
        game.undo();
        _hintCell = null;
      });
      _playSfx('undo');
      HapticFeedback.selectionClick();
      _armIdleHint();
      return;
    }
    if (game.paint(cell)) {
      setState(() => _hintCell = null);
      _playSfx('brush');
      HapticFeedback.lightImpact();
      if (game.isComplete) {
        _onWin();
      } else if (game.isStuck) {
        _onStuck();
      } else {
        _armIdleHint();
      }
    }
  }

  void _onWin() {
    final game = _game!;
    _clock?.cancel();
    _hintTimer?.cancel();
    _playSfx('stamp');
    Future<void>.delayed(
        const Duration(milliseconds: 250), () => _playSfx('win'));
    final level = game.levelData.level;
    final earned = 20 + game.stars * 10;
    setState(() {
      _coins += earned;
      if ((_stars[level] ?? 0) < game.stars) _stars[level] = game.stars;
      if (_unlocked < level + 1) _unlocked = level + 1;
      if (_bestScore < game.score) _bestScore = game.score;
      _popup = _Popup.win;
    });
    _save();
    Backend.instance.log('game_end', {
      'level': level,
      'result': 'win',
      'score': game.score,
      'stars': game.stars,
      'seconds': _elapsedSec,
    });
    if (level % 10 == 0) {
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) Ads.instance.showInterstitial(() {});
      });
    }
  }

  void _onStuck() {
    _clock?.cancel();
    _hintTimer?.cancel();
    _playSfx('wrong');
    Future<void>.delayed(
        const Duration(milliseconds: 300), () => _playSfx('lose'));
    setState(() => _popup = _Popup.lose);
    Backend.instance.log('game_end', {
      'level': _game!.levelData.level,
      'result': 'stuck',
      'painted': _game!.painted,
      'total': _game!.total,
    });
  }

  void _rewarded(String what, VoidCallback apply) {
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
        _toast('Ad ekhon paowa jayni, pore abar try korun.');
      },
    );
    Backend.instance.log('powerup_tap', {'kind': what});
  }

  void _useHint() {
    final game = _game;
    if (game == null) return;
    _rewarded('hint', () {
      final hint = game.hint();
      setState(() {
        game.hintsUsed++;
        _hintCell = hint;
      });
      _playSfx('hint');
      if (hint == null) _toast('Brush atke geche — undo korun.');
    });
  }

  void _secondChance() {
    final game = _game;
    if (game == null) return;
    _rewarded('second_chance', () {
      setState(() {
        for (var i = 0; i < 4 && game.canUndo; i++) {
          game.undo();
        }
        _popup = _Popup.none;
        _hintCell = game.hint();
      });
      _playSfx('levelup');
      _startClock();
      _armIdleHint();
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_popup != _Popup.none) {
          setState(() => _popup = _Popup.none);
        } else if (_screen == _Screen.playing) {
          setState(() => _popup = _Popup.pause);
        } else if (_screen != _Screen.home && _screen != _Screen.splash) {
          setState(() => _screen = _Screen.home);
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(
                child: CustomPaint(painter: _BackdropPainter())),
            SafeArea(
              child: Column(
                children: [
                  Expanded(child: _body()),
                  const BannerAdBox(),
                ],
              ),
            ),
            if (_popup != _Popup.none) _popupOverlay(),
            if (_adBusy)
              Container(
                color: Colors.black45,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: _paper),
                      SizedBox(height: 12),
                      Text('Ad load hocche…',
                          style: TextStyle(color: _paper, fontSize: 16)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    switch (_screen) {
      case _Screen.splash:
        return _splash();
      case _Screen.home:
        return _home();
      case _Screen.howto:
        return _howto();
      case _Screen.levels:
        return _levels();
      case _Screen.more:
        return _moreGames();
      case _Screen.playing:
        return _playing();
    }
  }

  Widget _splash() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: Image.asset('assets/logo.png', width: 150, height: 150),
          ),
          const SizedBox(height: 20),
          const Text('Ink Brush Stroke',
              style: TextStyle(
                  fontSize: 32, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 6),
          const Text('Ek stroke-e puro chhobi aka',
              style: TextStyle(fontSize: 16, color: _inkSoft)),
          const SizedBox(height: 24),
          const SizedBox(
            width: 120,
            child: LinearProgressIndicator(
                color: _vermilion, backgroundColor: _paperDeep),
          ),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.75),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
      ]),
    );
  }

  Widget _bigButton(
      String label, IconData icon, List<Color> colors, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.45),
                blurRadius: 14,
                offset: const Offset(0, 6)),
          ],
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: Colors.white, size: 26),
          const SizedBox(width: 10),
          Text(label,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 1)),
        ]),
      ),
    );
  }

  Widget _menuButton(String label, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        _playSfx('click');
        onTap();
      },
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.8),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _ink.withOpacity(0.15)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: _ink, size: 22),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
        ]),
      ),
    );
  }

  Widget _home() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
      child: Column(
        children: [
          Row(children: [
            _pill(Icons.monetization_on, '$_coins', _gold),
            const Spacer(),
            _pill(Icons.emoji_events, 'Best $_bestScore', _vermilion),
            const SizedBox(width: 8),
            IconButton(
              onPressed: () => setState(() => _popup = _Popup.settings),
              icon: const Icon(Icons.settings, color: _ink, size: 28),
            ),
          ]),
          const Spacer(),
          ClipRRect(
            borderRadius: BorderRadius.circular(40),
            child: Image.asset('assets/logo.png', width: 168, height: 168),
          ),
          const SizedBox(height: 16),
          const Text('Ink Brush Stroke',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 32, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 4),
          const Text('Brush na tule sob ghor rong korun',
              style: TextStyle(fontSize: 16, color: _inkSoft)),
          const Spacer(),
          _bigButton('PLAY  •  Level $_unlocked', Icons.brush,
              const [_vermilion, Color(0xFFB23227)],
              () => _startLevel(_unlocked)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: _menuButton('Levels', Icons.grid_view,
                    () => setState(() => _screen = _Screen.levels))),
            const SizedBox(width: 12),
            Expanded(
                child: _menuButton('How to Play', Icons.help_outline,
                    () => setState(() => _screen = _Screen.howto))),
          ]),
          const SizedBox(height: 12),
          _menuButton('More Games', Icons.sports_esports,
              () => setState(() => _screen = _Screen.more)),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _header(String title) {
    return Row(children: [
      IconButton(
        onPressed: () => setState(() => _screen = _Screen.home),
        icon: const Icon(Icons.arrow_back, color: _ink, size: 28),
      ),
      Text(title,
          style: const TextStyle(
              fontSize: 26, fontWeight: FontWeight.w900, color: _ink)),
    ]);
  }

  Widget _howto() {
    const steps = [
      (Icons.brush, 'Brush shuru', 'Lal ghera ghor theke brush shuru hoy.'),
      (
        Icons.swipe,
        'Drag korun',
        'Angul drag kore pasher ghore rong korun. Brush tola jabe na!'
      ),
      (Icons.grid_on, 'Sob ghor', 'Sada kagojer sob ghor ekbar kore rong korte hobe.'),
      (
        Icons.undo,
        'Pichone jan',
        'Vul hole ager ghore drag kore firun, ba Undo chap din.'
      ),
      (Icons.lightbulb, 'Hint', 'Atke gele Hint dekhabe porer ghor konta.'),
      (Icons.star, 'Star', 'Undo/hint chara sesh korle 3 star!'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        children: [
          _header('How to Play'),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                for (final s in steps)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.82),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _ink.withOpacity(0.12)),
                    ),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: _vermilion.withOpacity(0.14),
                        child: Icon(s.$1, color: _vermilion, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.$2,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: _ink)),
                            Text(s.$3,
                                style: const TextStyle(
                                    fontSize: 15, color: _inkSoft)),
                          ],
                        ),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
          _bigButton('PLAY', Icons.play_arrow,
              const [_vermilion, Color(0xFFB23227)],
              () => _startLevel(_unlocked)),
        ],
      ),
    );
  }

  Widget _levels() {
    final count = max(90, _unlocked + 30);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        children: [
          Row(children: [
            Expanded(child: _header('Levels')),
            _pill(Icons.star, '${_stars.values.fold(0, (a, b) => a + b)}',
                _gold),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              itemCount: count,
              itemBuilder: (_, i) {
                final level = i + 1;
                final locked = level > _unlocked;
                final stars = _stars[level] ?? 0;
                return GestureDetector(
                  onTap: locked
                      ? () => _toast('Age ager level sesh korun.')
                      : () => _startLevel(level),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: locked
                          ? null
                          : const LinearGradient(
                              colors: [Color(0xFF2B3A4A), _ink]),
                      color: locked ? Colors.white.withOpacity(0.55) : null,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: level == _unlocked
                              ? _vermilion
                              : _ink.withOpacity(0.15),
                          width: level == _unlocked ? 2.5 : 1),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (locked)
                          const Icon(Icons.lock, color: _inkSoft, size: 26)
                        else
                          Text('$level',
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  color: _paper)),
                        const SizedBox(height: 3),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var s = 0; s < 3; s++)
                              Icon(Icons.star,
                                  size: 14,
                                  color: s < stars
                                      ? _gold
                                      : Colors.white.withOpacity(0.35)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _moreGames() {
    return FutureBuilder<List<MoreGame>>(
      future: MoreGamesService.instance.refresh(),
      builder: (context, snapshot) {
        final games = snapshot.data ?? kMoreGames;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            children: [
              Row(children: [
                Expanded(child: _header('More Games')),
                _pill(Icons.sports_esports, '${games.length} games', _jade),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.8,
                  ),
                  itemCount: games.length,
                  itemBuilder: (_, i) => _gameBox(games[i]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _gameBox(MoreGame game) {
    return GestureDetector(
      onTap: () async {
        _playSfx('click');
        Backend.instance.log('more_games_click', {'game': game.name});
        try {
          await launchUrl(Uri.parse(game.storeUrl),
              mode: LaunchMode.externalApplication);
        } catch (_) {
          _toast('Play Store khola jayni.');
        }
      },
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: game.colors),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                      color: game.colors.last.withOpacity(0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 5)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Image.asset(
                  game.logoAsset,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Center(
                    child: Icon(moreGameSymbol(game),
                        size: 46, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(game.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w800, color: _ink)),
        ],
      ),
    );
  }

  Widget _playing() {
    final game = _game!;
    final data = game.levelData;
    final progress = game.painted / game.total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _popup = _Popup.pause),
              icon:
                  const Icon(Icons.pause_circle_filled, color: _ink, size: 32),
            ),
            _pill(Icons.brush, 'Level ${data.level}', _vermilion),
            const Spacer(),
            _pill(Icons.timer, '${_elapsedSec}s', _inkSoft),
            const SizedBox(width: 8),
            _pill(Icons.monetization_on, '$_coins', _gold),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 14,
                  color: _ink,
                  backgroundColor: Colors.white.withOpacity(0.7),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text('${game.painted}/${game.total}',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900, color: _ink)),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: data.cols / data.rows,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cellW = constraints.maxWidth / data.cols;
                    final cellH = constraints.maxHeight / data.rows;
                    Cell? cellAt(Offset p) {
                      final x = (p.dx / cellW).floor();
                      final y = (p.dy / cellH).floor();
                      if (x < 0 || y < 0 || x >= data.cols || y >= data.rows) {
                        return null;
                      }
                      return Cell(x, y);
                    }

                    return GestureDetector(
                      onTapDown: (d) {
                        final c = cellAt(d.localPosition);
                        if (c != null) _touchCell(c);
                      },
                      onPanUpdate: (d) {
                        final c = cellAt(d.localPosition);
                        if (c != null) _touchCell(c);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: _paper.withOpacity(0.92),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: _ink, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                                color: _ink.withOpacity(0.25),
                                blurRadius: 16,
                                offset: const Offset(0, 8)),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: CustomPaint(
                            painter: _BoardPainter(
                              data: data,
                              path: game.path,
                              hint: _hintCell,
                            ),
                            size: Size.infinite,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: _menuButton('Undo', Icons.undo, () {
                if (game.undo()) {
                  setState(() => _hintCell = null);
                  _playSfx('undo');
                  _armIdleHint();
                }
              }),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _menuButton('Restart', Icons.refresh, () {
                setState(() {
                  game.restart();
                  _hintCell = null;
                  _elapsedSec = 0;
                });
                _playSfx('click');
                _armIdleHint();
              }),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _menuButton('Hint', Icons.lightbulb, _useHint),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _popupOverlay() {
    final game = _game;
    Widget card;
    switch (_popup) {
      case _Popup.win:
        card = _card([
          const Text('অসাধারণ!',
              style: TextStyle(
                  fontSize: 30, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var s = 0; s < 3; s++)
              Icon(Icons.star,
                  size: 44,
                  color:
                      s < (game?.stars ?? 0) ? _gold : _ink.withOpacity(0.18)),
          ]),
          const SizedBox(height: 8),
          Text(
              'Level ${game!.levelData.level} sesh  •  Score ${game.score}  •  ${_elapsedSec}s',
              style: const TextStyle(fontSize: 16, color: _inkSoft)),
          const SizedBox(height: 18),
          _bigButton('NEXT LEVEL', Icons.arrow_forward,
              const [_vermilion, Color(0xFFB23227)], () {
            _startLevel(game.levelData.level + 1);
          }),
          const SizedBox(height: 10),
          _menuButton('Home', Icons.home, () {
            setState(() {
              _popup = _Popup.none;
              _screen = _Screen.home;
            });
          }),
        ]);
      case _Popup.lose:
        card = _card([
          const Icon(Icons.brush, size: 52, color: _vermilion),
          const SizedBox(height: 8),
          const Text('Brush atke geche!',
              style: TextStyle(
                  fontSize: 26, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 6),
          Text('${game!.painted}/${game.total} ghor rong hoyeche.',
              style: const TextStyle(fontSize: 16, color: _inkSoft)),
          const SizedBox(height: 18),
          _bigButton('SECOND CHANCE', Icons.play_circle_fill,
              const [_jade, Color(0xFF1F5C4E)], _secondChance),
          const SizedBox(height: 10),
          _menuButton('Restart', Icons.refresh, () {
            setState(() {
              game.restart();
              _popup = _Popup.none;
              _elapsedSec = 0;
            });
            _startClock();
            _armIdleHint();
          }),
          const SizedBox(height: 10),
          _menuButton('Home', Icons.home, () {
            setState(() {
              _popup = _Popup.none;
              _screen = _Screen.home;
            });
          }),
        ]);
      case _Popup.pause:
        card = _card([
          const Text('Pause',
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 16),
          _bigButton('RESUME', Icons.play_arrow,
              const [_vermilion, Color(0xFFB23227)], () {
            setState(() => _popup = _Popup.none);
            _startClock();
          }),
          const SizedBox(height: 10),
          _menuButton('Restart', Icons.refresh, () {
            setState(() {
              _game?.restart();
              _popup = _Popup.none;
              _elapsedSec = 0;
            });
            _startClock();
          }),
          const SizedBox(height: 10),
          _toggleRow('Music', Icons.music_note, _musicOn, _toggleMusic),
          _toggleRow('Sound', Icons.volume_up, _soundOn, _toggleSound),
          const SizedBox(height: 10),
          _menuButton('Home', Icons.home, () {
            setState(() {
              _popup = _Popup.none;
              _screen = _Screen.home;
            });
          }),
        ]);
      case _Popup.settings:
        card = _card([
          const Text('Settings',
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 14),
          _toggleRow('Music', Icons.music_note, _musicOn, _toggleMusic),
          _toggleRow('Sound', Icons.volume_up, _soundOn, _toggleSound),
          const SizedBox(height: 12),
          _bigButton('DONE', Icons.check,
              const [_vermilion, Color(0xFFB23227)],
              () => setState(() => _popup = _Popup.none)),
        ]);
      case _Popup.none:
        card = const SizedBox.shrink();
    }
    return Container(
      color: Colors.black54,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: card,
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _ink, width: 2),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 24,
              offset: const Offset(0, 10)),
        ],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _toggleRow(
      String label, IconData icon, bool value, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(icon, color: _ink),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
        ),
        Switch(
            value: value, onChanged: (_) => onTap(), activeColor: _vermilion),
      ]),
    );
  }
}

/// Sumi-e backdrop: cream paper, vermilion sun, ink mountain layers,
/// bamboo silhouettes, falling petals.
class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paper = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFBF4DE), _paper, _paperDeep],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, paper);

    final sunC = Offset(size.width * 0.8, size.height * 0.16);
    canvas.drawCircle(sunC, 74, Paint()..color = _vermilion.withOpacity(0.16));
    canvas.drawCircle(
        sunC, 52, Paint()..color = _vermilion.withOpacity(0.85));

    void mountains(double baseY, double amp, Color color, double seed) {
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 8) {
        final y = baseY -
            amp *
                (0.55 + 0.45 * sin(x / 90 + seed)) *
                (0.6 + 0.4 * sin(x / 37 + seed * 2));
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    mountains(size.height * 0.86, 90, _ink.withOpacity(0.14), 1.3);
    mountains(size.height * 0.93, 70, _ink.withOpacity(0.24), 4.1);
    mountains(size.height * 1.0, 46, _ink.withOpacity(0.38), 7.7);

    final bamboo = Paint()
      ..color = _jade.withOpacity(0.5)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final x = 16.0 + i * 22;
      canvas.drawLine(
          Offset(x, size.height * 0.42), Offset(x + 8, size.height), bamboo);
      for (var j = 0; j < 4; j++) {
        final y = size.height * (0.48 + j * 0.13);
        canvas.drawLine(Offset(x - 4, y), Offset(x + 12, y), bamboo);
      }
    }
    final petal = Paint()..color = const Color(0xFFE8A0B4).withOpacity(0.75);
    final rng = Random(46);
    for (var i = 0; i < 26; i++) {
      final c = Offset(
          rng.nextDouble() * size.width, rng.nextDouble() * size.height * 0.7);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(rng.nextDouble() * pi);
      canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 11, height: 6), petal);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Board: stone cells, paper cells, thick ink stroke, brush head,
/// start seal and hint glow.
class _BoardPainter extends CustomPainter {
  const _BoardPainter({required this.data, required this.path, this.hint});
  final StrokeLevel data;
  final List<Cell> path;
  final Cell? hint;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / data.cols;
    final ch = size.height / data.rows;
    Offset center(Cell c) => Offset((c.x + 0.5) * cw, (c.y + 0.5) * ch);

    for (var y = 0; y < data.rows; y++) {
      for (var x = 0; x < data.cols; x++) {
        final cell = Cell(x, y);
        final rect = Rect.fromLTWH(x * cw + 3, y * ch + 3, cw - 6, ch - 6);
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
        if (data.paper.contains(cell)) {
          canvas.drawRRect(
              rrect, Paint()..color = Colors.white.withOpacity(0.85));
          canvas.drawRRect(
              rrect,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.4
                ..color = _ink.withOpacity(0.22));
        } else {
          canvas.drawRRect(
              rrect, Paint()..color = _inkSoft.withOpacity(0.82));
          final peak = Path()
            ..moveTo(rect.left + rect.width * 0.18, rect.bottom - 8)
            ..lineTo(rect.center.dx, rect.top + rect.height * 0.24)
            ..lineTo(rect.right - rect.width * 0.18, rect.bottom - 8)
            ..close();
          canvas.drawPath(
              peak, Paint()..color = Colors.white.withOpacity(0.28));
        }
      }
    }

    final h = hint;
    if (h != null) {
      canvas.drawCircle(center(h), min(cw, ch) * 0.42,
          Paint()..color = _gold.withOpacity(0.45));
      canvas.drawCircle(
          center(h),
          min(cw, ch) * 0.3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = _gold);
    }

    if (path.length > 1) {
      for (var i = 0; i < path.length - 1; i++) {
        final t = path.length <= 2 ? 1.0 : i / (path.length - 2);
        final paint = Paint()
          ..color = Color.lerp(_inkSoft, _ink, 0.35 + 0.65 * t)!
          ..strokeWidth = min(cw, ch) * 0.52
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(center(path[i]), center(path[i + 1]), paint);
      }
    }
    for (final c in path) {
      canvas.drawCircle(center(c), min(cw, ch) * 0.26, Paint()..color = _ink);
    }

    canvas.drawCircle(
        center(data.start),
        min(cw, ch) * 0.34,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..color = _vermilion);

    final head = center(path.last);
    canvas.drawCircle(
        head, min(cw, ch) * 0.3, Paint()..color = _vermilion.withOpacity(0.22));
    canvas.drawCircle(
        head, min(cw, ch) * 0.17, Paint()..color = _vermilion);
    canvas.drawCircle(
        head.translate(-min(cw, ch) * 0.05, -min(cw, ch) * 0.05),
        min(cw, ch) * 0.06,
        Paint()..color = Colors.white.withOpacity(0.85));
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) =>
      old.path.length != path.length ||
      old.hint != hint ||
      old.data != data ||
      (path.isNotEmpty && old.path.isNotEmpty && old.path.last != path.last);
}
