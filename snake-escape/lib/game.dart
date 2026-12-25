// Snake Escape: tangled premium snakes, heads pointing outward.
// Tap a snake whose lane to the edge is clear and it slithers out
// along its own coils. Unlimited levels: more snakes, slimmer bodies,
// tighter tangles, and a countdown timer on the opposite side of the
// HUD from the score. AdMob test ads (banner / interstitial every 10
// levels / rewarded for Hint, Undo, Re-tangle, Spin, extra time),
// Firebase events tagged app=snake_escape for the one multi-app
// owner dashboard.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ads.dart';
import 'backend.dart';

// ---------------------------------------------------------------------
// Model + level generation (pure, unit-tested)
// ---------------------------------------------------------------------

class Snake {
  Snake({
    required this.id,
    required this.cells, // tail -> head
    required this.dir, // head direction, pointing outward
    required this.colorIndex,
    this.golden = false,
  });

  final int id;
  final List<Point<int>> cells;
  final Point<int> dir;
  final int colorIndex;
  final bool golden;

  Point<int> get head => cells.last;

  /// Cells in front of the head up to the board edge.
  List<Point<int>> lane(int grid) {
    final out = <Point<int>>[];
    var p = Point(head.x + dir.x, head.y + dir.y);
    while (p.x >= 0 && p.y >= 0 && p.x < grid && p.y < grid) {
      out.add(p);
      p = Point(p.x + dir.x, p.y + dir.y);
    }
    return out;
  }
}

class LevelSpec {
  const LevelSpec(this.grid, this.snakeCount, this.thickness, this.seconds,
      this.minLen, this.maxLen);
  final int grid;
  final int snakeCount;
  final double thickness; // body width as a fraction of a cell
  final int seconds;
  final int minLen; // snake length in cells
  final int maxLen;
}

/// Unlimited difficulty: Level 1 starts with 10 snakes and every
/// level adds exactly one more. As levels rise the snakes get
/// thinner and shorter, the nest grows to fit them, and tangles
/// tighten. Never caps out.
LevelSpec specForLevel(int level) {
  final count = 9 + level; // L1 = 10, L2 = 11, L3 = 12, ...
  // Thinner every level (0.81 of a cell at L1, ~0.51 at L50,
  // ~0.37 at L100), floored so they stay tappable/visible.
  final thickness = max(0.22, 0.82 / (1 + level * 0.012));
  // Shorter every level: 3-6 cells at L1, 3-5 by L13, 3-4 by L25,
  // 3 by L37, and 2-3 from L80 on.
  final maxLen = max(3, 6 - (level - 1) ~/ 12);
  final minLen = level >= 80 ? 2 : 3;
  // Nest grows so the extra snake always fits at a tangled density.
  final avgLen = (minLen + maxLen) / 2;
  final density = count > 100 ? 0.44 : 0.5;
  final grid = max(8, sqrt(count * avgLen / density).ceil());
  final seconds = (60 + count * 6).clamp(60, 900).toInt();
  return LevelSpec(grid, count, thickness, seconds, minLen, maxLen);
}

const List<Point<int>> _dirs = [
  Point(1, 0),
  Point(-1, 0),
  Point(0, 1),
  Point(0, -1),
];

/// Generate a guaranteed-solvable tangled board.
///
/// Snakes are placed one by one; each new snake's escape lane must be
/// clear of every snake placed before it. Escaping in reverse
/// placement order therefore always works, however tangled it looks.
List<Snake> generateLevel(int level, [Random? rng]) {
  final spec = specForLevel(level);
  final grid = spec.grid;
  final random = rng ?? Random(level * 7919 + DateTime.now().microsecond);
  var best = <Snake>[];
  // Fewer full-board retries on huge levels; per-snake attempts
  // scale with the snake count so 10 + 1/level actually places.
  final boardTries = spec.snakeCount > 60 ? 8 : 60;
  for (var boardTry = 0; boardTry < boardTries; boardTry++) {
    final snakes = <Snake>[];
    final occupied = <Point<int>>{};
    var attempts = 0;
    var sincePlaced = 0;
    while (snakes.length < spec.snakeCount &&
        attempts < spec.snakeCount * 600) {
      attempts++;
      sincePlaced++;
      final dir = _dirs[random.nextInt(4)];
      // Head in the outer half, pointing outward.
      final head = _outerHead(grid, dir, random);
      final laneCells = <Point<int>>[];
      var p = Point(head.x + dir.x, head.y + dir.y);
      while (p.x >= 0 && p.y >= 0 && p.x < grid && p.y < grid) {
        laneCells.add(p);
        p = Point(p.x + dir.x, p.y + dir.y);
      }
      if (occupied.contains(head) || laneCells.any(occupied.contains)) {
        continue;
      }
      // Length from the spec (shorter at higher levels). If a slot
      // keeps failing, fall back to the shortest snake so the full
      // 10 + 1/level count still fits the nest.
      var length = spec.minLen +
          (spec.maxLen > spec.minLen
              ? random.nextInt(spec.maxLen - spec.minLen + 1)
              : 0);
      if (sincePlaced > (spec.snakeCount > 60 ? 100 : 250)) {
        length = spec.minLen;
      }
      // Random-walk the body backwards from the head, coiling.
      final body = <Point<int>>[head];
      final forbidden = {...occupied, ...laneCells, head};
      var ok = true;
      while (body.length < length) {
        final cur = body.last;
        final options = _dirs
            .map((d) => Point(cur.x + d.x, cur.y + d.y))
            .where((c) =>
                c.x >= 0 &&
                c.y >= 0 &&
                c.x < grid &&
                c.y < grid &&
                !forbidden.contains(c))
            .toList();
        if (options.isEmpty) {
          ok = false;
          break;
        }
        // Prefer turning (more bends = tighter tangle at high level).
        options.sort((a, b) {
          int bends(Point<int> c) =>
              (c.x != cur.x && body.length > 1 && body[body.length - 2].x == cur.x)
                  ? 0
                  : 1;
          return bends(a).compareTo(bends(b));
        });
        final pick = options[random.nextInt(min(options.length, 2))];
        body.add(pick);
        forbidden.add(pick);
      }
      if (!ok) continue;
      final cells = body.reversed.toList(); // tail -> head
      snakes.add(Snake(
        id: snakes.length,
        cells: cells,
        dir: dir,
        colorIndex: random.nextInt(kSnakeColors.length),
        golden: snakes.length == 0 && level % 3 == 0,
      ));
      occupied.addAll(cells);
      sincePlaced = 0;
    }
    if (snakes.length > best.length) best = snakes;
    if (snakes.length >= spec.snakeCount) break;
  }
  return best;
}

Point<int> _outerHead(int grid, Point<int> dir, Random r) {
  final half = grid ~/ 2;
  int along() => r.nextInt(grid);
  if (dir.x == 1) return Point(half + r.nextInt(grid - half), along());
  if (dir.x == -1) return Point(r.nextInt(half + 1), along());
  if (dir.y == 1) return Point(along(), half + r.nextInt(grid - half));
  return Point(along(), r.nextInt(half + 1));
}

/// The snake blocking [snake]'s lane, or null when it can escape.
Snake? blockerOf(Snake snake, List<Snake> snakes, int grid) {
  final lane = snake.lane(grid).toSet();
  for (final other in snakes) {
    if (other.id == snake.id) continue;
    if (other.cells.any(lane.contains)) return other;
  }
  return null;
}

bool isSolvable(List<Snake> snakes, int grid) {
  final left = [...snakes];
  var progressed = true;
  while (left.isNotEmpty && progressed) {
    progressed = false;
    for (final s in [...left]) {
      if (blockerOf(s, left, grid) == null) {
        left.remove(s);
        progressed = true;
      }
    }
  }
  return left.isEmpty;
}

// Premium snake palette: (light, base, dark)
const List<(Color, Color, Color)> kSnakeColors = [
  (Color(0xFF7DFFB2), Color(0xFF22C55E), Color(0xFF15803D)),
  (Color(0xFF7DD3FC), Color(0xFF0EA5E9), Color(0xFF0369A1)),
  (Color(0xFFFDBA74), Color(0xFFF97316), Color(0xFFC2410C)),
  (Color(0xFFF0ABFC), Color(0xFFD946EF), Color(0xFFA21CAF)),
  (Color(0xFFFCA5A5), Color(0xFFEF4444), Color(0xFFB91C1C)),
  (Color(0xFF5EEAD4), Color(0xFF14B8A6), Color(0xFF0F766E)),
  (Color(0xFFFDE68A), Color(0xFFF59E0B), Color(0xFFB45309)),
  (Color(0xFFC4B5FD), Color(0xFF8B5CF6), Color(0xFF6D28D9)),
];
const (Color, Color, Color) kGolden = (
  Color(0xFFFFF3B0),
  Color(0xFFFFC400),
  Color(0xFFB8860B)
);

// ---------------------------------------------------------------------
// Audio: background music and SFX are fully separate (own toggles).
// ---------------------------------------------------------------------

class GameAudio {
  GameAudio._();
  static final GameAudio instance = GameAudio._();
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfx = [AudioPlayer(), AudioPlayer(), AudioPlayer()];
  int _next = 0;
  bool musicOn = true;
  bool soundOn = true;
  bool _musicStarted = false;

  Future<void> startMusic() async {
    if (_musicStarted) {
      if (musicOn) await _music.play();
      return;
    }
    _musicStarted = true;
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      if (musicOn) await _music.play();
    } catch (_) {}
  }

  Future<void> setMusic(bool on) async {
    musicOn = on;
    if (on) {
      await startMusic();
    } else {
      await _music.pause();
    }
  }

  void play(String name) {
    if (!soundOn) return;
    final player = _sfx[_next++ % _sfx.length];
    () async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.setVolume(0.95);
        await player.play();
      } catch (_) {}
    }();
  }
}

// ---------------------------------------------------------------------
// UI
// ---------------------------------------------------------------------

enum _Screen { splash, home, game, end }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with TickerProviderStateMixin {
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  int _unlocked = 1;
  int _coins = 0;
  int _bestScore = 0;
  int _levelPage = 0;

  // Game state
  int _level = 1;
  int _grid = 6;
  double _thickness = 0.8;
  List<Snake> _snakes = [];
  int _score = 0;
  int _combo = 0;
  int _lives = 3;
  double _timeLeft = 60;
  int _timeTotal = 60;
  bool _paused = false;
  bool _won = false;
  String _loseReason = '';
  int _coinsEarned = 0;
  DateTime? _levelStartedAt;
  final List<Snake> _escapedStack = [];
  int? _escapingId;
  int? _blockedId;
  int? _blockerId;
  int? _hintId;
  bool _adBusy = false;
  String _toast = '';
  Timer? _ticker;
  Timer? _toastTimer;
  late final AnimationController _escapeAnim;
  late final AnimationController _blockedAnim;
  late final AnimationController _ambient; // blink / tongue / glow
  int _lastTickSecond = -1;

  @override
  void initState() {
    super.initState();
    _escapeAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) _finishEscape();
      });
    _blockedAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 380));
    _ambient = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat();
    _loadPrefs();
    Timer(const Duration(milliseconds: 2300), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
      }
    });
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _unlocked = prefs.getInt('unlocked_level') ?? 1;
      _coins = prefs.getInt('coins') ?? 0;
      _bestScore = prefs.getInt('best_score') ?? 0;
      GameAudio.instance.musicOn = prefs.getBool('music_on') ?? true;
      GameAudio.instance.soundOn = prefs.getBool('sound_on') ?? true;
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _toastTimer?.cancel();
    _escapeAnim.dispose();
    _blockedAnim.dispose();
    _ambient.dispose();
    super.dispose();
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toast = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toast = '');
    });
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    final spec = specForLevel(level);
    setState(() {
      _level = level;
      _grid = spec.grid;
      _thickness = spec.thickness;
      _snakes = generateLevel(level);
      _score = 0;
      _combo = 0;
      _lives = 3;
      _timeLeft = spec.seconds.toDouble();
      _timeTotal = spec.seconds;
      _paused = false;
      _won = false;
      _coinsEarned = 0;
      _escapedStack.clear();
      _escapingId = null;
      _blockedId = null;
      _blockerId = null;
      _hintId = null;
      _levelStartedAt = DateTime.now();
      _screen = _Screen.game;
    });
    GameAudio.instance.startMusic();
    Backend.instance.log('game_start', {'level': level});
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _screen != _Screen.game || _paused) return;
      setState(() => _timeLeft -= 0.2);
      final sec = _timeLeft.ceil();
      if (sec <= 10 && sec > 0 && sec != _lastTickSecond) {
        _lastTickSecond = sec;
        GameAudio.instance.play('tick');
      }
      if (_timeLeft <= 0) {
        _timeLeft = 0;
        _lose('time');
      }
    });
  }

  void _tapSnake(Snake snake) {
    if (_paused || _escapingId != null || _screen != _Screen.game) return;
    final blocker = blockerOf(snake, _snakes, _grid);
    if (blocker == null) {
      setState(() {
        _escapingId = snake.id;
        _hintId = null;
        _blockerId = null;
      });
      GameAudio.instance.play('escape');
      _escapeAnim.forward(from: 0);
    } else {
      setState(() {
        _blockedId = snake.id;
        _blockerId = blocker.id;
        _combo = 0;
        _lives--;
      });
      GameAudio.instance.play('blocked');
      GameAudio.instance.play('hiss');
      _blockedAnim.forward(from: 0);
      _showToast('Lane blocked! Lal snake-ta soran age.');
      if (_lives <= 0) {
        Timer(const Duration(milliseconds: 600), () => _lose('lives'));
      }
    }
  }

  void _finishEscape() {
    final id = _escapingId;
    if (id == null) return;
    final snake = _snakes.where((s) => s.id == id).firstOrNull;
    setState(() {
      _escapingId = null;
      if (snake != null) {
        _snakes.remove(snake);
        _escapedStack.add(snake);
        _combo++;
        _score += (snake.golden ? 300 : 100) * _combo;
      }
    });
    if (_snakes.isEmpty) _win();
  }

  int get _elapsedSeconds => _levelStartedAt == null
      ? 0
      : DateTime.now().difference(_levelStartedAt!).inSeconds;

  void _win() {
    _ticker?.cancel();
    final timeBonus = _timeLeft.round() * 5;
    _score += timeBonus;
    _coinsEarned = 20 + _lives * 10 + (_level % 10 == 0 ? 50 : 0);
    _coins += _coinsEarned;
    if (_level >= _unlocked) _unlocked = _level + 1;
    if (_score > _bestScore) _bestScore = _score;
    _prefs?.setInt('unlocked_level', _unlocked);
    _prefs?.setInt('coins', _coins);
    _prefs?.setInt('best_score', _bestScore);
    GameAudio.instance.play('win');
    GameAudio.instance.play('coin');
    Backend.instance.log('game_end', {
      'score': _score,
      'level': _level,
      'seconds': _elapsedSeconds,
      'result': 'win',
    });
    Backend.instance.log('level_up', {'score': _score, 'level': _level});
    setState(() {
      _won = true;
      _screen = _Screen.end;
    });
  }

  void _lose(String reason) {
    if (_screen != _Screen.game) return;
    _ticker?.cancel();
    GameAudio.instance.play('lose');
    Backend.instance.log('game_end', {
      'score': _score,
      'level': _level,
      'seconds': _elapsedSeconds,
      'result': reason,
    });
    setState(() {
      _won = false;
      _loseReason = reason;
      _screen = _Screen.end;
    });
  }

  void _nextLevel() {
    GameAudio.instance.play('click');
    if (_level % 10 == 0) {
      // Full-screen ad every 10 levels, then play continues.
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(_level + 1);
      });
    } else {
      _startLevel(_level + 1);
    }
  }

  // ---------------- rewarded power-ups ----------------

  void _rewarded(String label, VoidCallback onReward) {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    _showToast('$label ad load hocche…');
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        onReward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _showToast('Ad load hoyni — internet on kore abar tap korun');
      },
    );
  }

  void _hint() => _rewarded('Hint', () {
        final clear =
            _snakes.where((s) => blockerOf(s, _snakes, _grid) == null);
        if (clear.isEmpty) return;
        setState(() => _hintId = clear.first.id);
        _showToast('Sobuj lane wala snake-ta tap korun!');
        Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _hintId = null);
        });
      });

  void _undo() {
    if (_escapedStack.isEmpty) {
      _showToast('Undo korar moto kichu nai');
      return;
    }
    _rewarded('Undo', () {
      setState(() {
        final snake = _escapedStack.removeLast();
        _snakes.add(snake);
        _score = max(0, _score - 100);
        _combo = 0;
      });
    });
  }

  void _retangle() => _rewarded('Re-tangle', () {
        setState(() {
          _snakes = generateLevel(_level);
          _escapedStack.clear();
          _hintId = null;
          _blockerId = null;
        });
        _showToast('Notun kore pechano holo!');
      });

  void _extraTime() => _rewarded('+30 sec', () {
        setState(() {
          _timeLeft += 30;
          _screen = _Screen.game;
          _paused = false;
        });
        _ticker?.cancel();
        _startTickerOnly();
      });

  void _extraLife() => _rewarded('Extra life', () {
        setState(() {
          _lives = 1;
          _screen = _Screen.game;
          _paused = false;
        });
        _startTickerOnly();
      });

  void _startTickerOnly() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _screen != _Screen.game || _paused) return;
      setState(() => _timeLeft -= 0.2);
      if (_timeLeft <= 0) {
        _timeLeft = 0;
        _lose('time');
      }
    });
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B4D2A), Color(0xFF07331F), Color(0xFF041F13)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Expanded(
              child: Stack(children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: switch (_screen) {
                    _Screen.splash => _splash(),
                    _Screen.home => _home(),
                    _Screen.game => _game(),
                    _Screen.end => _end(),
                  },
                ),
                if (_toast.isNotEmpty)
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.78),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(_toast,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                if (_adBusy)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: Color(0x66000000),
                      child: Center(
                          child: CircularProgressIndicator(
                              color: Color(0xFF7DFFB2))),
                    ),
                  ),
              ]),
            ),
            // Persistent banner (hidden on splash, space reserved).
            if (_screen != _Screen.splash)
              const BannerAdBox()
            else
              const SizedBox(height: 50),
          ]),
        ),
      ),
    );
  }

  Widget _splash() {
    return GestureDetector(
      key: const ValueKey('splash'),
      onTap: () => setState(() => _screen = _Screen.home),
      child: Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 230,
            height: 230,
            child: AnimatedBuilder(
              animation: _ambient,
              builder: (context, _) => CustomPaint(
                painter: SnakeBoardPainter(
                  snakes: _heroSnakes(),
                  grid: 6,
                  thickness: 0.72,
                  phase: _ambient.value,
                  nest: false,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _title(44),
          const SizedBox(height: 8),
          const Text('Loading…',
              style: TextStyle(color: Colors.white70, fontSize: 15)),
        ]),
      ),
    );
  }

  Widget _title(double size) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(colors: [
        Color(0xFF7DFFB2),
        Color(0xFFFFD54F),
        Color(0xFF4FC3F7),
        Color(0xFFF0ABFC),
      ]).createShader(r),
      child: Text('SNAKE ESCAPE',
          style: TextStyle(
            color: Colors.white,
            fontSize: size,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 12)],
          )),
    );
  }

  List<Snake> _heroSnakes() => [
        Snake(id: 0, dir: const Point(0, -1), colorIndex: 0, cells: const [
          Point(2, 4), Point(2, 3), Point(3, 3), Point(3, 2), Point(3, 1),
        ]),
        Snake(id: 1, dir: const Point(1, 0), colorIndex: 1, cells: const [
          Point(1, 2), Point(2, 2), Point(2, 1), Point(3, 1), Point(4, 1),
        ]),
        Snake(id: 2, dir: const Point(0, 1), colorIndex: 2, cells: const [
          Point(3, 1), Point(3, 2), Point(2, 2), Point(2, 3), Point(2, 4),
        ]),
        Snake(id: 3, dir: const Point(-1, 0), colorIndex: 3, cells: const [
          Point(4, 3), Point(3, 3), Point(3, 4), Point(2, 4), Point(1, 4),
        ]),
      ];

  Widget _home() {
    final start = _levelPage * 12 + 1;
    return SingleChildScrollView(
      key: const ValueKey('home'),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(children: [
        SizedBox(
          width: 215,
          height: 215,
          child: AnimatedBuilder(
            animation: _ambient,
            builder: (context, _) => CustomPaint(
              painter: SnakeBoardPainter(
                snakes: _heroSnakes(),
                grid: 6,
                thickness: 0.72,
                phase: _ambient.value,
                nest: true,
              ),
            ),
          ),
        ),
        _title(38),
        const Text('Pechano sap ber korun — mukh baire, lane khali holei escape!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 13.5)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.10),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white24),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
            '🏆 Best: $_bestScore    🪙 $_coins coins    Level $_unlocked',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _bigButton('▶  PLAY', const [Color(0xFF34D399), Color(0xFF059669)],
            () {
          GameAudio.instance.play('click');
          _startLevel(_unlocked);
        }),
        const SizedBox(height: 12),
        _bigButton('🎡 Spin & Win Points',
            const [Color(0xFFFFB300), Color(0xFFFF6F00)], _showSpin),
        const SizedBox(height: 14),
        Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
          _toggle('🎵 Music', GameAudio.instance.musicOn, (on) async {
            await GameAudio.instance.setMusic(on);
            _prefs?.setBool('music_on', on);
            setState(() {});
          }),
          _toggle('🔊 Sound', GameAudio.instance.soundOn, (on) {
            GameAudio.instance.soundOn = on;
            _prefs?.setBool('sound_on', on);
            setState(() {});
            if (on) GameAudio.instance.play('click');
          }),
          _toggle('❓ How', true, (_) => _howToPlay()),
        ]),
        const SizedBox(height: 20),
        Row(children: [
          const Expanded(
            child: Text('LEVELS · ∞',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900)),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_left, color: Colors.white),
            onPressed: _levelPage == 0
                ? null
                : () => setState(() => _levelPage--),
          ),
          Text('$start–${start + 11}',
              style: const TextStyle(color: Colors.white70)),
          IconButton(
            icon: const Icon(Icons.chevron_right, color: Colors.white),
            onPressed: () => setState(() => _levelPage++),
          ),
        ]),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          children: [
            for (var i = 0; i < 12; i++)
              _levelCell(start + i),
          ],
        ),
      ]),
    );
  }

  Widget _levelCell(int level) {
    final unlocked = level <= _unlocked;
    return GestureDetector(
      onTap: unlocked
          ? () {
              GameAudio.instance.play('click');
              _startLevel(level);
            }
          : null,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: unlocked
                ? const [Color(0xFF22C55E), Color(0xFF0EA5E9)]
                : [Colors.white.withOpacity(0.08), Colors.white.withOpacity(0.04)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: level == _unlocked
                  ? const Color(0xFFFFD54F)
                  : Colors.white24,
              width: level == _unlocked ? 2.4 : 1),
        ),
        child: Center(
          child: unlocked
              ? Text('$level',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w900))
              : const Icon(Icons.lock, color: Colors.white38, size: 20),
        ),
      ),
    );
  }

  Widget _bigButton(String label, List<Color> colors, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 300,
        padding: const EdgeInsets.symmetric(vertical: 17),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(34),
          boxShadow: [
            BoxShadow(
                color: colors.first.withOpacity(0.5),
                blurRadius: 18,
                offset: const Offset(0, 7))
          ],
        ),
        child: Text(label,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.w900)),
      ),
    );
  }

  Widget _toggle(String label, bool on, ValueChanged<bool> changed) {
    return GestureDetector(
      onTap: () => changed(!on),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.white.withOpacity(0.14),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(label,
            style: TextStyle(
                color: on ? const Color(0xFF07331F) : Colors.white60,
                fontWeight: FontWeight.w800)),
      ),
    );
  }

  void _howToPlay() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF0B4D2A),
        title: const Text('Kivabe khelben?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          '🐍 Sapgulo pechano, mukh baire dike.\n'
          '👆 Mukher samner lane khali thakle sap-e tap korun — se beriye jabe.\n'
          '🚧 Lane-e onno sap thakle life jabe (mot 3 life).\n'
          '⏰ Ulta pashe timer — somoy sesh howar age sob sap ber korun!\n'
          '📈 Level unlimited: joto barbe, sap toto beshi, chikon ar kothin pechano.\n'
          '🎁 Hint / Undo / Re-tangle / Spin — ad dekhe free.',
          style: TextStyle(color: Colors.white70, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Bujhlam!'),
          ),
        ],
      ),
    );
  }

  Widget _game() {
    final danger = _timeLeft <= 15;
    return Padding(
      key: const ValueKey('game'),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(children: [
        Row(children: [
          IconButton(
            icon: const Icon(Icons.home, color: Colors.white),
            onPressed: () {
              _ticker?.cancel();
              setState(() => _screen = _Screen.home);
            },
          ),
          const Expanded(
            child: Text('SNAKE ESCAPE',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900)),
          ),
          _toggle('🎵', GameAudio.instance.musicOn, (on) async {
            await GameAudio.instance.setMusic(on);
            _prefs?.setBool('music_on', on);
            setState(() {});
          }),
          const SizedBox(width: 8),
          _toggle('🔊', GameAudio.instance.soundOn, (on) {
            GameAudio.instance.soundOn = on;
            _prefs?.setBool('sound_on', on);
            setState(() {});
          }),
          IconButton(
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                color: Colors.white),
            onPressed: () => setState(() => _paused = !_paused),
          ),
        ]),
        const SizedBox(height: 6),
        // HUD: score on the left, countdown timer on the opposite side.
        Row(children: [
          _hudCard('SCORE', '$_score', const Color(0xFFFF8A65)),
          const SizedBox(width: 8),
          _hudCard('LEVEL', '$_level', const Color(0xFF4FC3F7)),
          const SizedBox(width: 8),
          _hudCard('LIVES', '${'❤️' * max(0, _lives)}${'🖤' * max(0, 3 - _lives)}', const Color(0xFFF48FB1)),
          const SizedBox(width: 8),
          _hudCard(
            'TIME LEFT',
            '${(_timeLeft ~/ 60)}:${(_timeLeft % 60).floor().toString().padLeft(2, '0')}',
            danger ? const Color(0xFFFF5252) : const Color(0xFF7DFFB2),
          ),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: _timeTotal == 0 ? 0 : (_timeLeft / _timeTotal).clamp(0, 1),
            minHeight: 8,
            backgroundColor: Colors.white12,
            valueColor: AlwaysStoppedAnimation(
                danger ? const Color(0xFFFF5252) : const Color(0xFF34D399)),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(builder: (context, box) {
                final cell = box.maxWidth / _grid;
                return GestureDetector(
                  onTapDown: (details) {
                    final gx = details.localPosition.dx / cell - 0.5;
                    final gy = details.localPosition.dy / cell - 0.5;
                    Snake? nearest;
                    var bestDist = 0.75;
                    for (final s in _snakes) {
                      for (final c in s.cells) {
                        final d = sqrt(pow(c.x - gx, 2) + pow(c.y - gy, 2));
                        if (d < bestDist) {
                          bestDist = d.toDouble();
                          nearest = s;
                        }
                      }
                    }
                    if (nearest != null) _tapSnake(nearest);
                  },
                  child: AnimatedBuilder(
                    animation: Listenable.merge(
                        [_ambient, _escapeAnim, _blockedAnim]),
                    builder: (context, _) => CustomPaint(
                      painter: SnakeBoardPainter(
                        snakes: _snakes,
                        grid: _grid,
                        thickness: _thickness,
                        phase: _ambient.value,
                        nest: true,
                        escapingId: _escapingId,
                        escapeProgress: Curves.easeInOut
                            .transform(_escapeAnim.value),
                        blockedId:
                            _blockedAnim.isAnimating ? _blockedId : null,
                        blockedProgress: _blockedAnim.value,
                        blockerId: _blockerId,
                        hintId: _hintId,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _paused
              ? 'Paused — ▶ chap diye abar khelun'
              : 'Baki sap: ${_snakes.length}   Combo x${max(1, _combo)}',
          style: const TextStyle(
              color: Colors.white70, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Row(children: [
          _powerButton('💡 Hint', _hint),
          const SizedBox(width: 10),
          _powerButton('↩️ Undo', _undo),
          const SizedBox(width: 10),
          _powerButton('🌀 Re-tangle', _retangle),
        ]),
      ]),
    );
  }

  Widget _hudCard(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(children: [
          Text(label,
              style: const TextStyle(
                  color: Colors.black54,
                  fontSize: 10,
                  fontWeight: FontWeight.w800)),
          Text(value,
              maxLines: 1,
              style: TextStyle(
                  color: color, fontSize: 18, fontWeight: FontWeight.w900)),
        ]),
      ),
    );
  }

  Widget _powerButton(String label, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [Color(0xFF14532D), Color(0xFF0EA5E9)]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(children: [
            Text(label,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w900)),
            const Text('▶ AD',
                style: TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 10,
                    fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }

  Widget _end() {
    final stars = !_won ? 0 : (_lives >= 3 ? 3 : _lives == 2 ? 2 : 1);
    return Center(
      key: const ValueKey('end'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF116B3D), Color(0xFF07331F)],
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: const Color(0xFFFFD54F), width: 2),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 24)
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_won ? '🏆' : (_loseReason == 'time' ? '⏰' : '💔'),
                style: const TextStyle(fontSize: 58)),
            Text(
              _won
                  ? 'Level $_level Complete!'
                  : _loseReason == 'time'
                      ? "Time's Up!"
                      : 'Life Sesh!',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.w900),
            ),
            if (_won)
              Text('⭐' * stars,
                  style: const TextStyle(fontSize: 30)),
            const SizedBox(height: 12),
            Text(
              'Score: $_score\nBest: $_bestScore'
              '${_won ? '\n🪙 +$_coinsEarned coins' : ''}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.5),
            ),
            const SizedBox(height: 20),
            if (_won)
              _bigButton('Next Level ▶',
                  const [Color(0xFF34D399), Color(0xFF059669)], _nextLevel)
            else if (_loseReason == 'time')
              _bigButton('▶ AD — +30 sec',
                  const [Color(0xFFFFB300), Color(0xFFFF6F00)], _extraTime)
            else
              _bigButton('▶ AD — Extra Life',
                  const [Color(0xFFFFB300), Color(0xFFFF6F00)], _extraLife),
            const SizedBox(height: 12),
            _bigButton(
                _won ? '↻ Replay' : '↻ Abar Khelun',
                const [Color(0xFF0EA5E9), Color(0xFF2563EB)],
                () => _startLevel(_level)),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              child: const Text('🏠 Home',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
    );
  }

  // ---------------- spin & win ----------------

  void _showSpin() {
    showDialog<void>(
      context: context,
      builder: (context) => _SpinDialog(
        onWin: (points) {
          setState(() => _coins += points);
          _prefs?.setInt('coins', _coins);
          Backend.instance.log('spin_win', {'score': points});
          _showToast('🎉 +$points coins!');
        },
        rewarded: _rewarded,
      ),
    );
  }
}

const List<int> kSpinPoints = [10, 20, 50, 100, 200, 500];

int pickSpinIndex(Random rng) {
  const weights = [34, 28, 20, 11, 5, 2];
  var roll = rng.nextInt(weights.fold(0, (a, b) => a + b));
  for (var i = 0; i < weights.length; i++) {
    if (roll < weights[i]) return i;
    roll -= weights[i];
  }
  return 0;
}

class _SpinDialog extends StatefulWidget {
  const _SpinDialog({required this.onWin, required this.rewarded});
  final ValueChanged<int> onWin;
  final void Function(String, VoidCallback) rewarded;
  @override
  State<_SpinDialog> createState() => _SpinDialogState();
}

class _SpinDialogState extends State<_SpinDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(seconds: 4));
  double _turns = 0;
  bool _spinning = false;
  String _result = '';

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _spin() {
    if (_spinning) return;
    widget.rewarded('Spin', () {
      if (!mounted) return;
      final index = pickSpinIndex(Random());
      final centre = (index + 0.5) / kSpinPoints.length;
      final start = _turns;
      final target = start + 5 + ((1 - centre - (start % 1)) % 1);
      setState(() {
        _spinning = true;
        _result = '';
      });
      _c.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        setState(() {
          _turns = target;
          _spinning = false;
          _result = '🎉 ${kSpinPoints[index]} coins!';
        });
        GameAudio.instance.play('coin');
        widget.onWin(kSpinPoints[index]);
      });
      _turns = target;
      // Animate from start to target via listener-free tween below.
      _c.addListener(() {
        if (mounted) {
          setState(() {
            _turns = start +
                (target - start) *
                    Curves.easeOutCubic.transform(_c.value);
          });
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0B4D2A),
      title: const Text('🎡 Spin & Win',
          style: TextStyle(color: Colors.white)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 240,
          height: 240,
          child: CustomPaint(painter: _WheelPainter(_turns)),
        ),
        const SizedBox(height: 12),
        Text(_result.isEmpty ? 'Ad dekhe spin korun!' : _result,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
        ElevatedButton(
          onPressed: _spinning ? null : _spin,
          child: const Text('▶ AD & Spin'),
        ),
      ],
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.turns);
  final double turns;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 6;
    final colors = [
      const Color(0xFF22C55E),
      const Color(0xFF0EA5E9),
      const Color(0xFFF97316),
      const Color(0xFFD946EF),
      const Color(0xFFEF4444),
      const Color(0xFFFFC400),
    ];
    for (var i = 0; i < kSpinPoints.length; i++) {
      final start = (turns + i / kSpinPoints.length) * 2 * pi - pi / 2;
      final sweep = 2 * pi / kSpinPoints.length;
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: radius),
        start,
        sweep,
        true,
        Paint()..color = colors[i],
      );
      final mid = start + sweep / 2;
      final pos = centre +
          Offset(cos(mid) * radius * 0.68, sin(mid) * radius * 0.68);
      final tp = TextPainter(
        text: TextSpan(
          text: '${kSpinPoints[i]}',
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
    canvas.drawCircle(centre, 26, Paint()..color = Colors.white);
    canvas.drawCircle(
        centre, 26, Paint()..color = const Color(0xFFFFC400)..style = PaintingStyle.stroke..strokeWidth = 5);
    // Pointer at top.
    final pointer = Path()
      ..moveTo(centre.dx - 14, 0)
      ..lineTo(centre.dx + 14, 0)
      ..lineTo(centre.dx, 30)
      ..close();
    canvas.drawPath(pointer, Paint()..color = const Color(0xFFFF5252));
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.turns != turns;
}

// ---------------------------------------------------------------------
// Premium snake painter
// ---------------------------------------------------------------------

class SnakeBoardPainter extends CustomPainter {
  SnakeBoardPainter({
    required this.snakes,
    required this.grid,
    required this.thickness,
    required this.phase,
    required this.nest,
    this.escapingId,
    this.escapeProgress = 0,
    this.blockedId,
    this.blockedProgress = 0,
    this.blockerId,
    this.hintId,
  });

  final List<Snake> snakes;
  final int grid;
  final double thickness;
  final double phase; // 0..1 ambient loop (blink/tongue/glow)
  final bool nest;
  final int? escapingId;
  final double escapeProgress;
  final int? blockedId;
  final double blockedProgress;
  final int? blockerId;
  final int? hintId;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / grid;
    if (nest) _paintNest(canvas, size, cell);
    // Hint lane glow.
    for (final s in snakes) {
      if (s.id == hintId) {
        for (final c in s.lane(grid)) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(c.x * cell + 3, c.y * cell + 3, cell - 6, cell - 6),
              Radius.circular(cell * 0.25),
            ),
            Paint()..color = const Color(0xFF34D399).withOpacity(0.45),
          );
        }
      }
    }
    for (final s in snakes) {
      _paintSnake(canvas, s, cell);
    }
  }

  void _paintNest(Canvas canvas, Size size, double cell) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.5));
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14532D), Color(0xFF0B3D24), Color(0xFF062B18)],
        ).createShader(rect),
    );
    // Jungle leaves (deterministic).
    final rng = Random(11);
    for (var i = 0; i < 26; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = cell * (0.35 + rng.nextDouble() * 0.55);
      final a = rng.nextDouble() * pi;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(a);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 0.8),
        Paint()..color = const Color(0xFF22C55E).withOpacity(0.13),
      );
      canvas.restore();
    }
    // Grid dots.
    final dot = Paint()..color = Colors.white.withOpacity(0.10);
    for (var x = 0; x < grid; x++) {
      for (var y = 0; y < grid; y++) {
        canvas.drawCircle(
            Offset((x + 0.5) * cell, (y + 0.5) * cell), cell * 0.05, dot);
      }
    }
    // Rotating rainbow border light.
    final sweep = SweepGradient(
      startAngle: phase * 2 * pi,
      endAngle: phase * 2 * pi + 2 * pi,
      colors: const [
        Color(0xFFFF5252),
        Color(0xFFFFD54F),
        Color(0xFF34D399),
        Color(0xFF4FC3F7),
        Color(0xFFF0ABFC),
        Color(0xFFFF5252),
      ],
    );
    canvas.drawRRect(
      rrect.deflate(2),
      Paint()
        ..shader = sweep.createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  List<Offset> _points(Snake s, double cell) {
    var pts = s.cells
        .map((c) => Offset((c.x + 0.5) * cell, (c.y + 0.5) * cell))
        .toList();
    if (s.id == escapingId && escapeProgress > 0) {
      // Slither out: every segment follows the coil path, then the
      // lane, then off the board.
      final extended = [...pts];
      var p = s.head;
      for (var i = 0; i < grid + 3; i++) {
        p = Point(p.x + s.dir.x, p.y + s.dir.y);
        extended.add(Offset((p.x + 0.5) * cell, (p.y + 0.5) * cell));
      }
      final total = _pathLength(extended);
      final shift = escapeProgress * total;
      pts = [
        for (var i = 0; i < pts.length; i++)
          _samplePath(extended, i * cell + shift),
      ];
    }
    if (s.id == blockedId) {
      final bump = sin(blockedProgress * pi) * cell * 0.22;
      pts = pts
          .map((p) => p + Offset(s.dir.x * bump, s.dir.y * bump))
          .toList();
    }
    return pts;
  }

  double _pathLength(List<Offset> pts) {
    var total = 0.0;
    for (var i = 1; i < pts.length; i++) {
      total += (pts[i] - pts[i - 1]).distance;
    }
    return total;
  }

  Offset _samplePath(List<Offset> pts, double dist) {
    var remaining = dist;
    for (var i = 1; i < pts.length; i++) {
      final seg = (pts[i] - pts[i - 1]).distance;
      if (remaining <= seg) {
        final t = seg == 0 ? 0.0 : remaining / seg;
        return Offset.lerp(pts[i - 1], pts[i], t)!;
      }
      remaining -= seg;
    }
    return pts.last;
  }

  Path _smoothPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      path.lineTo(pts.last.dx, pts.last.dy);
      return path;
    }
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset(
          (pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  void _paintSnake(Canvas canvas, Snake s, double cell) {
    final pts = _points(s, cell);
    final w = cell * thickness;
    final (light, base, dark) = s.golden ? kGolden : kSnakeColors[s.colorIndex];
    final path = _smoothPath(pts);
    final highlighted = s.id == blockerId || s.id == hintId;
    if (highlighted) {
      canvas.drawPath(
        path,
        Paint()
          ..color = (s.id == blockerId
                  ? const Color(0xFFFF5252)
                  : const Color(0xFF34D399))
              .withOpacity(0.55 + 0.35 * sin(phase * 2 * pi))
          ..style = PaintingStyle.stroke
          ..strokeWidth = w + cell * 0.34
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }
    // Shadow, outline, glossy gradient body, highlight.
    canvas.save();
    canvas.translate(0, cell * 0.07);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withOpacity(0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..color = dark
        ..style = PaintingStyle.stroke
        ..strokeWidth = w + cell * 0.10
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final bounds = path.getBounds().inflate(cell);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, base, dark],
        ).createShader(bounds)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // Scale bands along the body.
    final bandPaint = Paint()..color = Colors.white.withOpacity(0.20);
    final totalLen = _pathLength(pts);
    for (var d = cell * 0.5; d < totalLen - cell * 0.3; d += cell * 0.55) {
      final pos = _samplePath(pts, d);
      canvas.drawCircle(pos, w * 0.30, bandPaint);
    }
    canvas.save();
    canvas.translate(-w * 0.16, -w * 0.20);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withOpacity(0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.30
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
    final expression = s.id == escapingId
        ? 'happy' // smile while escaping
        : (s.id == blockedId || s.id == blockerId)
            ? 'angry' // wrong tap: both snakes angry
            : 'smile';
    _paintHead(canvas, s, pts.last, cell, w, light, base, dark, expression);
  }

  void _paintHead(Canvas canvas, Snake s, Offset head, double cell,
      double w, Color light, Color base, Color dark,
      [String expression = 'smile']) {
    final angle = atan2(s.dir.y.toDouble(), s.dir.x.toDouble());
    canvas.save();
    canvas.translate(head.dx, head.dy);
    canvas.rotate(angle);
    final hr = w * 0.62;
    // Forked tongue (flicks in/out).
    final flick = max(0.0, sin(phase * 2 * pi * 2)) ;
    if (flick > 0.25) {
      final len = hr * (0.7 + flick * 0.7);
      final tongue = Paint()
        ..color = const Color(0xFFFF3D71)
        ..strokeWidth = max(2.0, w * 0.09)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(hr * 0.85, 0), Offset(hr * 0.85 + len, 0), tongue);
      canvas.drawLine(Offset(hr * 0.85 + len, 0),
          Offset(hr * 0.85 + len + hr * 0.35, -hr * 0.28), tongue);
      canvas.drawLine(Offset(hr * 0.85 + len, 0),
          Offset(hr * 0.85 + len + hr * 0.35, hr * 0.28), tongue);
    }
    // Head with scale plate + gloss.
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: hr * 2.15, height: hr * 1.8),
      Paint()..color = dark,
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(-hr * 0.05, -hr * 0.05),
          width: hr * 2.0,
          height: hr * 1.65),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, base, dark],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: hr)),
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(-hr * 0.25, -hr * 0.42),
          width: hr * 1.0,
          height: hr * 0.5),
      Paint()..color = Colors.white.withOpacity(0.45),
    );
    // Eyes (blink near phase 0).
    final blink = phase < 0.06 || phase > 0.97 ? 0.15 : 1.0;
    for (final side in [-1, 1]) {
      final eye = Offset(hr * 0.28, side * hr * 0.42);
      canvas.drawOval(
        Rect.fromCenter(
            center: eye, width: hr * 0.52, height: hr * 0.52 * blink),
        Paint()..color = Colors.white,
      );
      if (blink > 0.5) {
        canvas.drawCircle(eye + Offset(hr * 0.08, 0), hr * 0.15,
            Paint()
              ..color = expression == 'angry'
                  ? const Color(0xFFB71C1C)
                  : const Color(0xFF14213D));
        canvas.drawCircle(eye + Offset(hr * 0.14, -hr * 0.07), hr * 0.06,
            Paint()..color = Colors.white);
      }
      if (expression == 'angry') {
        // Slanted angry brow.
        canvas.drawLine(
          eye + Offset(-hr * 0.30, -side * hr * 0.34),
          eye + Offset(hr * 0.30, side * hr * 0.10),
          Paint()
            ..color = const Color(0xFF4E0E0E)
            ..strokeWidth = max(2.5, w * 0.11)
            ..strokeCap = StrokeCap.round,
        );
      }
      // Blush.
      canvas.drawCircle(Offset(hr * 0.05, side * hr * 0.68), hr * 0.17,
          Paint()..color = const Color(0xFFFF8FAB).withOpacity(0.65));
    }
    // Mouth by expression: escaping = big happy smile, wrong tap =
    // angry frown, idle = gentle smile.
    if (expression == 'happy') {
      canvas.drawArc(
        Rect.fromCenter(
            center: Offset(hr * 0.42, 0), width: hr * 0.85, height: hr * 0.8),
        -1.25,
        2.5,
        true,
        Paint()..color = const Color(0xFF6D1B2E),
      );
      canvas.drawArc(
        Rect.fromCenter(
            center: Offset(hr * 0.42, hr * 0.16),
            width: hr * 0.5,
            height: hr * 0.4),
        0.2,
        2.7,
        true,
        Paint()..color = const Color(0xFFFF8FAB),
      );
    } else if (expression == 'angry') {
      canvas.drawArc(
        Rect.fromCenter(
            center: Offset(hr * 0.62, 0), width: hr * 0.65, height: hr * 0.6),
        2.25,
        1.8,
        false,
        Paint()
          ..color = const Color(0xFF4E0E0E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(2.5, w * 0.09)
          ..strokeCap = StrokeCap.round,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(
            center: Offset(hr * 0.45, 0), width: hr * 0.7, height: hr * 0.55),
        -0.9,
        1.8,
        false,
        Paint()
          ..color = dark
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(2.0, w * 0.07)
          ..strokeCap = StrokeCap.round,
      );
    }
    if (s.golden) {
      final tp = TextPainter(
        text: const TextSpan(text: '⭐', style: TextStyle(fontSize: 20)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(-hr * 0.4, -hr * 1.35));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SnakeBoardPainter old) => true;
}
