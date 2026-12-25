// Prism Pop game screens: home -> game -> end.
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

class Piece {
  Piece(this.cells, this.color);
  final List<Point<int>> cells;
  final int color;
  int get width => cells.map((c) => c.x).reduce(max) + 1;
  int get height => cells.map((c) => c.y).reduce(max) + 1;
}

const List<Color> kColors = [
  Color(0xFFFF5C5C),
  Color(0xFFFFAA28),
  Color(0xFFFFDC3C),
  Color(0xFF46D26E),
  Color(0xFF32AAFF),
  Color(0xFFAA64FF),
  Color(0xFFFF5CA8),
  Color(0xFF2AD4C4),
];

final List<List<Point<int>>> kShapes = [
  [const Point(0, 0)],
  [const Point(0, 0), const Point(1, 0)],
  [const Point(0, 0), const Point(0, 1)],
  [const Point(0, 0), const Point(1, 0), const Point(2, 0)],
  [const Point(0, 0), const Point(0, 1), const Point(0, 2)],
  [const Point(0, 0), const Point(1, 0), const Point(0, 1), const Point(1, 1)],
  [const Point(0, 0), const Point(0, 1), const Point(0, 2), const Point(1, 2)],
  [const Point(1, 0), const Point(1, 1), const Point(1, 2), const Point(0, 2)],
  [const Point(0, 0), const Point(1, 0), const Point(2, 0), const Point(1, 1)],
  [const Point(0, 0), const Point(1, 0), const Point(2, 0), const Point(3, 0)],
  [const Point(0, 0), const Point(0, 1), const Point(0, 2), const Point(0, 3)],
  [
    const Point(0, 0),
    const Point(1, 0),
    const Point(2, 0),
    const Point(0, 1),
    const Point(1, 1),
    const Point(2, 1)
  ],
  [
    const Point(0, 0),
    const Point(1, 0),
    const Point(0, 1),
    const Point(1, 1),
    const Point(0, 2),
    const Point(1, 2)
  ],
  [const Point(0, 0), const Point(1, 0), const Point(1, 1), const Point(2, 1)],
  [const Point(1, 0), const Point(2, 0), const Point(0, 1), const Point(1, 1)],
  [
    const Point(0, 0),
    const Point(1, 0),
    const Point(2, 0),
    const Point(0, 1),
    const Point(1, 1),
    const Point(2, 1),
    const Point(0, 2),
    const Point(1, 2),
    const Point(2, 2)
  ],
];

/// Green progress bar: progress through the current 10-level cycle.
/// It fills level by level and RESETS to empty when a multiple of 10
/// is reached (the interstitial ad moment), then fills again for the
/// next 10 levels — forever, level is unlimited.
double tenLevelProgress(int level, double levelFraction) {
  final inCycle = level % 10; // 1..9, then 0 at 10/20/30 (reset)
  return ((inCycle + levelFraction.clamp(0.0, 1.0)) / 10).clamp(0.0, 1.0);
}

/// Shape weights for [level] (kShapes order). Difficulty rises every
/// level with NO cap: past level 10 the big awkward shapes keep
/// getting heavier and small easy shapes keep shrinking (min weight
/// 1), so level 50 is harder than level 20, level 100 harder still.
/// The tray playability check still guarantees a fair tray.
List<int> shapeWeightsForLevel(int level) {
  const tiers = [
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 0],
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 1],
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 1],
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 2],
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 2],
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 3],
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 3],
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 4],
    [1, 2, 2, 3, 3, 4, 6, 6, 6, 6, 6, 6, 6, 5, 5, 4],
    [1, 1, 1, 2, 2, 3, 6, 6, 6, 7, 7, 7, 7, 5, 5, 5],
  ];
  if (level <= tiers.length) return List.of(tiers[level - 1]);
  final extra = level - tiers.length; // 1, 2, 3, ... unlimited
  final base = tiers.last;
  return [
    for (var i = 0; i < base.length; i++)
      if (kShapes[i].length >= 6)
        base[i] + extra * 2 // 2x3 / 3x2 / 3x3 keep growing
      else if (kShapes[i].length >= 4)
        base[i] + extra
      else
        max(1, base[i] - extra ~/ 5), // tiny pieces fade out
  ];
}

enum Screen { splash, home, game, end, spin, moreGames }

/// Two ways to play the same board with exactly the same rules:
/// Adventure is the level journey (clear the target lines to finish
/// the level, then move to the next, harder level); Classic is the
/// original endless run where the level rises with the score.
enum GameMode { adventure, classic }

/// Lines to clear to finish Adventure [level]. Grows gently and caps
/// at 10; the pieces themselves also get harder every level (see
/// [shapeWeightsForLevel]), so later levels stay challenging.
int adventureTargetLines(int level) => 3 + min(7, (max(1, level) - 1) ~/ 2);

/// Spin-wheel segments: points per segment and their pick weights.
/// Big prizes are rare; every spin still wins something.
const List<int> kSpinPoints = [10, 50, 20, 100, 10, 200, 50, 500];
const List<int> kSpinWeights = [30, 15, 25, 10, 30, 5, 15, 2];

int pickSpinIndex(Random rng) {
  var roll = rng.nextInt(kSpinWeights.fold(0, (a, b) => a + b));
  for (var i = 0; i < kSpinWeights.length; i++) {
    roll -= kSpinWeights[i];
    if (roll < 0) return i;
  }
  return kSpinWeights.length - 1;
}

/// Final wheel rotation (in turns) so segment [index] stops under the
/// top pointer, after at least [fullTurns] extra revolutions.
double spinTargetTurns(double currentTurns, int index, {int fullTurns = 5}) {
  final fraction = (index + 0.5) / kSpinPoints.length;
  var target = currentTurns.floor() + fullTurns + (1 - fraction) % 1;
  if (target < currentTurns + fullTurns - 1) target += 1;
  return target;
}

/// True when [piece] can be placed with its origin at ([row], [col]).
bool canPlaceOnBoard(List<List<int?>> board, Piece piece, int row, int col) {
  final n = board.length;
  for (final c in piece.cells) {
    final r = row + c.y, cc = col + c.x;
    if (r < 0 || r >= n || cc < 0 || cc >= n) return false;
    if (board[r][cc] != null) return false;
  }
  return true;
}

/// True when [piece] fits in at least one position on [board].
bool pieceFitsOnBoard(List<List<int?>> board, Piece piece) {
  for (var r = 0; r < board.length; r++) {
    for (var c = 0; c < board.length; c++) {
      if (canPlaceOnBoard(board, piece, r, c)) return true;
    }
  }
  return false;
}

/// True when at least one tray piece fits.
bool anyTrayPieceFits(List<List<int?>> board, List<Piece?> tray) =>
    tray.whereType<Piece>().any((p) => pieceFitsOnBoard(board, p));

/// Empty cells left on [board].
int emptyCellCount(List<List<int?>> board) =>
    board.expand((row) => row).where((v) => v == null).length;

/// The board must be almost completely full before the game may end.
/// While at least this many cells are still empty there is still room
/// to keep playing, so an unlucky tray is swapped for pieces that fit
/// instead of ending the game early (this was killing runs at level
/// 5-6 with half the board still empty).
const int kGameOverEmptyLimit = 12;

/// True only when the game is *really* over: no tray piece fits
/// anywhere AND the board is almost full, so there is no realistic
/// chance left to complete and vanish a line. Before that point the
/// player keeps playing with a fresh, fitting tray.
bool isTrulyGameOver(List<List<int?>> board, List<Piece?> tray) =>
    !anyTrayPieceFits(board, tray) &&
    emptyCellCount(board) < kGameOverEmptyLimit;

/// Cells a Bomb blast clears: exactly 5 cells in a plus shape
/// (centre + up + down + left + right). The centre is clamped one
/// cell in from every edge, so tapping a corner or edge cell still
/// blasts a full 5 cells instead of only 3-4.
List<Point<int>> bombBlastCells(int row, int col, int n) {
  final r = row.clamp(1, n - 2);
  final c = col.clamp(1, n - 2);
  return [
    Point(c, r), // centre
    Point(c, r - 1), // up
    Point(c, r + 1), // down
    Point(c - 1, r), // left
    Point(c + 1, r), // right
  ];
}

/// True when levelling from [oldLevel] to [newLevel] crosses a
/// multiple of 10 (10, 20, 30, ...): the interstitial ad moment.
/// Ads show every 10 levels, not at game over.
bool crossedInterstitialLevel(int oldLevel, int newLevel) =>
    newLevel ~/ 10 > oldLevel ~/ 10;

/// True when every piece in [tray] can be placed in some order
/// (simulating line clears along the way), so a freshly dealt tray
/// can never be a dead end by itself. The search is node-budgeted;
/// if the budget runs out the tray is accepted rather than rejected.
bool trayIsPlayable(List<List<int?>> board, List<Piece?> tray) {
  final pieces = tray.whereType<Piece>().toList();
  var budget = 4000;

  bool search(List<List<int?>> b, List<Piece> remaining) {
    if (remaining.isEmpty) return true;
    if (--budget < 0) return true; // out of budget: accept
    for (var i = 0; i < remaining.length; i++) {
      final piece = remaining[i];
      for (var r = 0; r < b.length; r++) {
        for (var c = 0; c < b.length; c++) {
          if (!canPlaceOnBoard(b, piece, r, c)) continue;
          final next = b.map((row) => List<int?>.from(row)).toList();
          for (final cell in piece.cells) {
            next[r + cell.y][c + cell.x] = piece.color;
          }
          // Vanish completed rows/cols, exactly like the real game.
          final fullRows = [
            for (var rr = 0; rr < next.length; rr++)
              if (next[rr].every((v) => v != null)) rr,
          ];
          final fullCols = [
            for (var cc = 0; cc < next.length; cc++)
              if (next.every((row) => row[cc] != null)) cc,
          ];
          for (final rr in fullRows) {
            for (var cc = 0; cc < next.length; cc++) {
              next[rr][cc] = null;
            }
          }
          for (final cc in fullCols) {
            for (var rr = 0; rr < next.length; rr++) {
              next[rr][cc] = null;
            }
          }
          final rest = [...remaining]..removeAt(i);
          if (search(next, rest)) return true;
          if (budget < 0) return true;
        }
      }
    }
    return false;
  }

  return search(board, pieces);
}

String dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Daily-victory streak after a win today: yesterday's streak grows,
/// a gap resets to 1, a second win today keeps the streak.
int nextDailyStreak(String lastWin, int streak, DateTime today) {
  if (lastWin == dayKey(today)) return streak < 1 ? 1 : streak;
  final yesterday = today.subtract(const Duration(days: 1));
  return lastWin == dayKey(yesterday) ? streak + 1 : 1;
}

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const int n = 8;
  final Random _rng = Random();
  final GlobalKey _boardKey = GlobalKey();

  Screen _screen = Screen.splash;
  List<List<int?>> _board = List.generate(n, (_) => List.filled(n, null));
  List<Piece?> _tray = [null, null, null];
  int? _selected;
  int? _dragIndex;
  // Instant custom drag: raw pointer events (no long-press, no gesture
  // arena wait) and ValueNotifiers so moving a piece repaints ONLY the
  // floating piece + board ghost overlay, never the whole screen.
  // The old Draggable + setState-on-move rebuilt the board, tray, stat
  // cards and the banner platform-view on every move event, which froze
  // dragging while the banner loaded and on slow/offline phones.
  final ValueNotifier<({int index, Offset pos})?> _dragPos =
      ValueNotifier(null);
  final ValueNotifier<({int row, int col})?> _hover = ValueNotifier(null);
  int? _activePointer;
  Offset? _pointerDownPos;
  double _cellSize = 40;
  bool _bombMode = false;
  int _score = 0, _best = 0, _combo = 1, _lines = 0, _moves = 0;
  bool _adBusy = false; // a rewarded ad is loading/showing for a power-up
  String? _adLoadingName; // which power-up the loading overlay is for
  int _points = 0; // spin-wheel points balance (persistent)
  Screen _spinReturn = Screen.home;
  double _wheelTurns = 0;
  bool _spinning = false;
  int? _pendingWin; // points to award when the wheel stops
  String? _spinMessage;
  bool _secondChanceUsed = false;
  GameMode _mode = GameMode.classic;
  List<MoreGame> _moreGames = kMoreGames; // bundled, then remote-merged
  String _moreGamesQuery = '';
  bool _inForeground = true;
  int _adventureLevel = 1; // persisted journey progress
  int _dailyStreak = 0; // consecutive daily victories
  String _dailyLastWin = ''; // yyyy-mm-dd of last adventure win
  String _dailyRewardClaimed = ''; // yyyy-mm-dd reward claimed
  bool _adventureWon = false; // end screen shows Level Complete
  bool _ending = false; // game-over already triggered; don't fire twice
  DateTime? _gameStart;
  Map<String, Object?>? _snapshot;
  bool _musicOn = true, _soundOn = true;
  // Background music and sound effects are fully separate: separate
  // players, separate toggles, music quieter so SFX stay audible.
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;
  late final AnimationController _bgAnim;
  late final AnimationController _borderAnim;
  Timer? _splashTimer;
  bool _clearing = false; // line-clear glow animation running
  final Set<int> _clearingCells = {};

  int get _level => _score ~/ 400 + 1;
  // Difficulty level for piece dealing: the journey level in
  // Adventure, the score level in Classic (original behaviour).
  int get _effectiveLevel =>
      _mode == GameMode.adventure ? _adventureLevel : _level;
  int get _adventureTarget => adventureTargetLines(_adventureLevel);
  double get _levelFraction => (_score % 400) / 400;
  // Green bar = 10-level cycle, resets after the every-10-levels ad.
  double get _levelProgress => tenLevelProgress(_level, _levelFraction);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bgAnim =
        AnimationController(vsync: this, duration: const Duration(seconds: 7))
          ..repeat(reverse: true);
    // Rotating rainbow glow around the board border.
    _borderAnim =
        AnimationController(vsync: this, duration: const Duration(seconds: 6))
          ..repeat();
    _loadPrefs();
    _startMusic();
    // Foreground push -> toast (background pushes are shown by Android).
    PushService.instance.foregroundMessage.addListener(_onPushForeground);
    // Professional splash: ~2.4s brand animation, tap to skip.
    _splashTimer = Timer(const Duration(milliseconds: 2400), _leaveSplash);
  }

  @override
  // Leaving the app must silence it: pause music + SFX on
  // paused/inactive/hidden/detached, resume music on return only
  // when the music toggle is on. (Same fix needed in Snake Escape
  // and the dashboard app.)
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _inForeground = true;
        if (_musicOn) _music.play();
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _inForeground = false;
        _music.pause();
        for (final player in _sfxPool) {
          player.pause();
        }
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPushForeground);
    _splashTimer?.cancel();
    _bgAnim.dispose();
    _borderAnim.dispose();
    _dragPos.dispose();
    _hover.dispose();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _best = prefs.getInt('best') ?? 0;
      _points = prefs.getInt('points') ?? 0;
      _adventureLevel = prefs.getInt('adventure_level') ?? 1;
      _dailyStreak = prefs.getInt('daily_streak') ?? 0;
      _dailyLastWin = prefs.getString('daily_last_win') ?? '';
      _dailyRewardClaimed = prefs.getString('daily_reward_claimed') ?? '';
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
    });
    if (_musicOn) _music.play();
    PushService.instance.updateProfile({
      'bestScore': _best,
      'adventureLevel': _adventureLevel,
      'points': _points,
    });
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('best', _best);
    await prefs.setInt('points', _points);
    await prefs.setInt('adventure_level', _adventureLevel);
    await prefs.setInt('daily_streak', _dailyStreak);
    await prefs.setString('daily_last_win', _dailyLastWin);
    await prefs.setString('daily_reward_claimed', _dailyRewardClaimed);
    await prefs.setBool('music', _musicOn);
    await prefs.setBool('sound', _soundOn);
  }

  Future<void> _startMusic() async {
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.30);
      if (_musicOn) await _music.play();
    } catch (_) {}
  }

  Future<void> _playSfx(String name) async {
    if (!_soundOn || !_inForeground) return;
    try {
      // Round-robin pool: placement and vanish sounds can overlap
      // instead of cutting each other off. Full volume, above music.
      final player = _sfxPool[_sfxNext++ % _sfxPool.length];
      await player.setVolume(1.0);
      await player.setAsset('assets/audio/$name.wav');
      await player.play();
    } catch (_) {}
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    _savePrefs();
    _playSfx('click');
  }

  // Progressive difficulty, unlimited: see shapeWeightsForLevel.
  Piece _randomPiece() {
    final weights = shapeWeightsForLevel(_effectiveLevel);
    var roll = _rng.nextInt(weights.fold(0, (a, b) => a + b));
    var index = 0;
    while (roll >= weights[index]) {
      roll -= weights[index];
      index++;
    }
    return Piece(kShapes[index], _rng.nextInt(kColors.length));
  }

  // New tray of 3. Harder levels deal bigger pieces, but the tray is
  // only dealt when all three pieces can actually be placed in some
  // order (line clears simulated), so a fresh tray is never a dead
  // end by itself — the board only fills up through the player's own
  // placements.
  List<Piece?> _newTray() {
    for (var attempt = 0; attempt < 40; attempt++) {
      final tray = <Piece?>[_randomPiece(), _randomPiece(), _randomPiece()];
      if (trayIsPlayable(_board, tray)) return tray;
    }
    return _fittingTray();
  }

  // Tray where every piece fits somewhere right now, preferring the
  // larger fitting shapes so the pressure stays on. Used when random
  // trays keep failing the playability check, and as the rescue tray
  // when no current piece fits but the board is not full yet.
  List<Piece?> _fittingTray() {
    final fitting = kShapes
        .map((s) => Piece(s, _rng.nextInt(kColors.length)))
        .where(_pieceFitsAnywhere)
        .toList()
      ..sort((a, b) => b.cells.length.compareTo(a.cells.length));
    if (fitting.isEmpty) {
      return [_randomPiece(), _randomPiece(), _randomPiece()];
    }
    // Pick from the larger half of the fitting shapes, with variety.
    final pool = fitting.take(max(3, (fitting.length / 2).ceil())).toList();
    return List.generate(3, (_) {
      final shape = pool[_rng.nextInt(pool.length)];
      return Piece(shape.cells, _rng.nextInt(kColors.length));
    });
  }

  void _newGame([GameMode? mode]) {
    if (mode != null) _mode = mode;
    setState(() {
      _board = List.generate(n, (_) => List.filled(n, null));
      _score = 0;
      _combo = 1;
      _lines = 0;
      _moves = 0;
      _tray = _newTray(); // level 1 pieces for a fresh game
      _clearing = false;
      _clearingCells.clear();
      _selected = null;
      _bombMode = false;
      _adBusy = false;
      _adLoadingName = null;
      _secondChanceUsed = false;
      _adventureWon = false;
      _ending = false;
      _snapshot = null;
      _screen = Screen.game;
      _gameStart = DateTime.now();
    });
    _playSfx('click');
    Backend.instance.log('game_start', {
      'mode': _mode.name,
      'level': _effectiveLevel,
    });
  }

  // Adventure: target lines cleared -> level complete. The journey
  // level advances (and is saved), bonus points land, and crossing a
  // multiple of 10 still shows the interstitial, exactly like Classic.
  void _completeAdventureLevel() {
    if (_ending) return;
    _ending = true;
    final finished = _adventureLevel;
    _points += 50;
    _dailyStreak = nextDailyStreak(_dailyLastWin, _dailyStreak, DateTime.now());
    _dailyLastWin = dayKey(DateTime.now());
    _adventureLevel++;
    _adventureWon = true;
    _savePrefs();
    _playSfx('levelup');
    PushService.instance.updateProfile({
      'bestScore': _best,
      'lastScore': _score,
      'lastLevel': finished,
      'adventureLevel': _adventureLevel,
      'mode': _mode.name,
      'points': _points,
    });
    Backend.instance.log('level_complete', {
      'mode': _mode.name,
      'level': finished,
      'score': _score,
      'lines': _lines,
    });
    void show() {
      if (mounted) setState(() => _screen = Screen.end);
    }

    if (crossedInterstitialLevel(finished, _adventureLevel)) {
      Ads.instance.showInterstitial(show);
    } else {
      show();
    }
  }

  bool _canPlace(Piece piece, int row, int col) =>
      canPlaceOnBoard(_board, piece, row, col);

  // Snap a dragged piece to the nearest valid cell near the drop point.
  // Forgiving by one cell in every direction, so a piece can be placed
  // flush side-by-side against blocks already on the board even when the
  // finger lands a few pixels over the neighbouring occupied cell.
  Point<int> _snap(Piece piece, Offset local, double cell) {
    final rawCol = local.dx / cell, rawRow = local.dy / cell;
    Point<int>? best;
    var bestDist = double.infinity;
    for (var r = rawRow.floor() - 1; r <= rawRow.floor() + 1; r++) {
      for (var c = rawCol.floor() - 1; c <= rawCol.floor() + 1; c++) {
        if (!_canPlace(piece, r, c)) continue;
        final d = (r - rawRow) * (r - rawRow) + (c - rawCol) * (c - rawCol);
        if (d < bestDist) {
          bestDist = d;
          best = Point(c, r);
        }
      }
    }
    if (best != null) return best;
    // No valid spot nearby: clamp into the board so the red ghost shows.
    return Point(
      rawCol.round().clamp(0, n - piece.width),
      rawRow.round().clamp(0, n - piece.height),
    );
  }

  bool _pieceFitsAnywhere(Piece piece) => pieceFitsOnBoard(_board, piece);

  void _saveSnapshot() {
    _snapshot = {
      'board': _board.map((row) => List<int?>.from(row)).toList(),
      'tray': List<Piece?>.from(_tray),
      'score': _score,
      'combo': _combo,
      'lines': _lines,
      'moves': _moves,
    };
  }

  // Rows/cols that would be completed if [piece] were placed at
  // ([row], [col]) — used for the gold glow highlight while dragging.
  ({Set<int> rows, Set<int> cols}) _wouldClear(Piece piece, int row, int col) {
    final sim = _board.map((r) => List<int?>.from(r)).toList();
    for (final c in piece.cells) {
      sim[row + c.y][col + c.x] = piece.color;
    }
    final rows = <int>{}, cols = <int>{};
    for (var r = 0; r < n; r++) {
      if (sim[r].every((v) => v != null)) rows.add(r);
    }
    for (var c = 0; c < n; c++) {
      if (List.generate(n, (r) => sim[r][c]).every((v) => v != null)) {
        cols.add(c);
      }
    }
    return (rows: rows, cols: cols);
  }

  void _place(int trayIndex, int row, int col) {
    if (_clearing) return;
    final piece = _tray[trayIndex];
    if (piece == null || !_canPlace(piece, row, col)) {
      _playSfx('click');
      return;
    }
    _saveSnapshot();
    final oldLevel = _level;
    late final ({Set<int> rows, Set<int> cols}) full;
    setState(() {
      for (final c in piece.cells) {
        _board[row + c.y][col + c.x] = piece.color;
      }
      _tray[trayIndex] = null;
      _selected = null;
      _dragIndex = null;
      _hover.value = null;
      _dragPos.value = null;
      _moves++;
      // Score is NOT added yet when a line will vanish: the player
      // sees the glow, the line vanishes, THEN the score counts up.
      full = _wouldClear(piece, row, col);
      if (full.rows.isNotEmpty || full.cols.isNotEmpty) {
        // Glow the completed lines first, then they vanish.
        _clearing = true;
        _clearingCells
          ..clear()
          ..addAll([
            for (final r in full.rows)
              for (var c = 0; c < n; c++) r * n + c,
            for (final c in full.cols)
              for (var r = 0; r < n; r++) r * n + c,
          ]);
      }
    });
    _playSfx('place'); // placement sound, always audible
    if (!_clearing) {
      setState(() {
        _score += piece.cells.length * 10;
        _combo = 1;
        if (_tray.every((p) => p == null)) {
          _tray = _newTray();
        }
        if (_score > _best) _best = _score;
      });
      _afterMove(oldLevel);
      return;
    }
    // Let the glow show, then vanish with the clear sound.
    Future.delayed(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      final cleared = full.rows.length + full.cols.length;
      setState(() {
        for (final idx in _clearingCells) {
          _board[idx ~/ n][idx % n] = null;
        }
        _clearingCells.clear();
        _clearing = false;
        _lines += cleared;
        // Placement + vanish score land together, after the vanish.
        _score += piece.cells.length * 10 + cleared * 100 * _combo;
        _combo++;
        if (_tray.every((p) => p == null)) {
          _tray = _newTray();
        }
        if (_score > _best) _best = _score;
      });
      _playSfx('clear'); // vanish sound
      _afterMove(oldLevel);
    });
  }

  void _afterMove(int oldLevel) {
    _savePrefs();
    if (_mode == GameMode.adventure &&
        _screen == Screen.game &&
        !_ending &&
        _lines >= _adventureTarget) {
      _completeAdventureLevel();
      return;
    }
    if (_mode == GameMode.classic && _level > oldLevel) {
      _playSfx('levelup');
      Backend.instance.log('level_up', {'level': _level, 'score': _score});
    }
    // Interstitial ad every 10 levels (reaching level 10, 20, 30...),
    // then continue the same game. No interstitial at game over.
    if (_mode == GameMode.classic &&
        crossedInterstitialLevel(oldLevel, _level) &&
        _screen == Screen.game &&
        !_ending) {
      Ads.instance.showInterstitial(() {
        if (mounted) _checkGameOver();
      });
      return;
    }
    _checkGameOver();
  }

  // Game over ONLY when it is truly over: no tray piece fits anywhere
  // AND the board is almost completely full, so no line can vanish
  // any more. If pieces stop fitting while plenty of cells are still
  // empty, the tray is swapped for pieces that fit and play goes on —
  // the game never ends early at level 5-6 with room left on the
  // board. It ends after many wrong placements have filled the board.
  void _checkGameOver() {
    if (_screen != Screen.game || _ending) return;
    if (anyTrayPieceFits(_board, _tray)) return;
    if (!isTrulyGameOver(_board, _tray)) {
      setState(() {
        _tray = _fittingTray();
        _selected = null;
      });
      _playSfx('click');
      _toast('New pieces — keep going!');
      return;
    }
    _gameOver();
  }

  void _gameOver() {
    if (_ending) return;
    _ending = true;
    _playSfx('gameover');
    final seconds = _gameStart == null
        ? 0
        : DateTime.now().difference(_gameStart!).inSeconds;
    PushService.instance.updateProfile({
      'bestScore': _best,
      'lastScore': _score,
      'lastLevel': _effectiveLevel,
      'adventureLevel': _adventureLevel,
      'mode': _mode.name,
    });
    Backend.instance.log('game_end', {
      'mode': _mode.name,
      'score': _score,
      'level': _effectiveLevel,
      'lines': _lines,
      'moves': _moves,
      'seconds': seconds,
    });
    // Straight to the end screen: interstitials now show every 10
    // levels during play, not at game over. Second Chance (rewarded)
    // is still offered on the end screen.
    if (mounted) setState(() => _screen = Screen.end);
  }

  // Every power-up use requires watching one rewarded ad. There are no
  // free counts: [apply] runs only after the reward is earned and the
  // ad closes; if no ad can load or it is skipped, nothing is applied.
  //
  // The tap gives feedback immediately: a loading overlay appears at
  // once and the ad layer waits/retries for an ad to load, instead of
  // the old silent instant failure ("Bomb chap dile kore na").
  void _rewardedWithFeedback(
    String name, {
    required VoidCallback onReward,
    required VoidCallback onUnavailable,
  }) {
    if (_adBusy) return;
    setState(() {
      _adBusy = true;
      _adLoadingName = name;
    });
    _playSfx('click');
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() {
          _adBusy = false;
          _adLoadingName = null;
        });
        onReward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() {
          _adBusy = false;
          _adLoadingName = null;
        });
        onUnavailable();
      },
    );
  }

  void _powerUpWithAd(String name, VoidCallback apply) {
    if (_adBusy || _clearing || _screen != Screen.game) return;
    _rewardedWithFeedback(
      name,
      onReward: apply,
      onUnavailable: () =>
          _toast('Ad load hoyni — internet on kore abar $name tap korun'),
    );
  }

  void _tapBomb() {
    if (_bombMode) {
      // Already unlocked by the ad and aiming. Tapping Bomb again
      // must NOT silently cancel (that made it look broken): remind
      // the player to tap the board. The banner's X cancels instead.
      _playSfx('click');
      _toast('Board-e tap korun — 5 cell blast hobe!');
      return;
    }
    _powerUpWithAd('Bomb', () {
      setState(() {
        _bombMode = true;
        _selected = null;
      });
      _playSfx('levelup');
      _toast('Bomb ready! Board-e tap korun — 5 cell blast hobe');
    });
  }

  void _cancelBomb() {
    if (!_bombMode) return;
    setState(() => _bombMode = false);
    _playSfx('click');
  }

  // Blast exactly 5 cells (plus shape, see bombBlastCells) where the
  // player taps after the rewarded ad. The 5 cells flash first, then
  // vanish with the bomb sound, then the score lands — same rhythm
  // as a line clear, so the blast is impossible to miss.
  void _useBomb(int row, int col) {
    if (!_bombMode || _clearing) return; // only after the ad
    _saveSnapshot();
    final oldLevel = _level;
    final cells = bombBlastCells(row, col, n);
    final clearedBlocks = cells.where((p) => _board[p.y][p.x] != null).length;
    setState(() {
      _bombMode = false;
      _clearing = true;
      _clearingCells
        ..clear()
        ..addAll(cells.map((p) => p.y * n + p.x));
    });
    _playSfx('bomb');
    Future.delayed(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      setState(() {
        for (final p in cells) {
          _board[p.y][p.x] = null;
        }
        _clearingCells.clear();
        _clearing = false;
        _score += clearedBlocks * 10;
        if (_score > _best) _best = _score;
      });
      _toast('💥 $clearedBlocks block blast! +${clearedBlocks * 10}');
      _afterMove(oldLevel);
    });
  }

  void _useShuffle() {
    _powerUpWithAd('Shuffle', () {
      setState(() {
        _tray = _newTray();
        _selected = null;
      });
      _playSfx('click');
      _checkGameOver();
    });
  }

  void _useUndo() {
    if (_clearing) return;
    if (_snapshot == null) {
      _toast('Nothing to undo');
      return;
    }
    _powerUpWithAd('Undo', () {
      final s = _snapshot;
      if (s == null) return;
      setState(() {
        _board = (s['board'] as List).cast<List<int?>>();
        _tray = (s['tray'] as List).cast<Piece?>();
        _score = s['score'] as int;
        _combo = s['combo'] as int;
        _lines = s['lines'] as int;
        _moves = s['moves'] as int;
        _selected = null;
        _snapshot = null;
      });
      _playSfx('click');
      _checkGameOver();
    });
  }

  void _openSpin() {
    setState(() {
      _spinReturn = _screen;
      _spinMessage = null;
      _screen = Screen.spin;
    });
    _playSfx('click');
  }

  // One spin = one rewarded ad. The wheel spins only after the reward
  // is earned; points are added when the wheel stops.
  void _spinWithAd() {
    if (_adBusy || _spinning) return;
    _rewardedWithFeedback(
      'Spin',
      onReward: () {
        final index = pickSpinIndex(_rng);
        setState(() {
          _spinning = true;
          _pendingWin = kSpinPoints[index];
          _spinMessage = null;
          _wheelTurns = spinTargetTurns(_wheelTurns, index);
        });
        _playSfx('click');
      },
      onUnavailable: () =>
          _toast('Ad load hoyni — internet on kore abar try korun'),
    );
  }

  void _onWheelStopped() {
    if (!_spinning || _pendingWin == null) return;
    final win = _pendingWin!;
    setState(() {
      _spinning = false;
      _pendingWin = null;
      _points += win;
      _spinMessage = 'You won $win points!';
    });
    _savePrefs();
    _playSfx('levelup');
    Backend.instance.log('spin_win', {'points': win, 'balance': _points});
  }

  void _secondChance() {
    _rewardedWithFeedback(
      'Second Chance',
      onReward: () {
        setState(() {
          for (var r = n - 2; r < n; r++) {
            for (var c = 0; c < n; c++) {
              _board[r][c] = null;
            }
          }
          _secondChanceUsed = true;
          _ending = false;
          _screen = Screen.game;
        });
        _playSfx('levelup');
        _toast('Second chance! Keep popping');
        // If even the cleared rows leave no fitting piece, end again
        // (Second Chance is spent, so this cannot loop).
        _checkGameOver();
      },
      onUnavailable: () =>
          _toast('Ad load hoyni — internet on kore abar try korun'),
    );
  }

  void _onPushForeground() {
    final message = PushService.instance.foregroundMessage.value;
    if (message == null || !mounted) return;
    _playSfx('levelup');
    _toast(
        '🔔 ${pushToastText(title: message.notification?.title, body: message.notification?.body, data: message.data)}');
  }

  void _toast(String msg) {
    // Floating, lifted above the bottom banner ad: the old default
    // SnackBar sat behind/over the banner and was easy to miss, which
    // made a failed Bomb tap look like nothing happened at all.
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(msg,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        backgroundColor: const Color(0xFF3A2A7A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  Widget _glossyCell(Color color, double size) {
    return Container(
      width: size,
      height: size,
      margin: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(color, Colors.white, 0.35)!,
            color,
            Color.lerp(color, Colors.black, 0.22)!,
          ],
        ),
        boxShadow: [
          BoxShadow(
              color: color.withOpacity(0.45),
              blurRadius: 4,
              offset: const Offset(0, 2))
        ],
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          height: size * 0.34,
          margin: EdgeInsets.all(size * 0.1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.2),
            color: Colors.white.withOpacity(0.35),
          ),
        ),
      ),
    );
  }

  Widget _pieceWidget(Piece piece, double cell) {
    return SizedBox(
      width: piece.width * cell,
      height: piece.height * cell,
      child: Stack(children: [
        for (final c in piece.cells)
          Positioned(
            left: c.x * cell,
            top: c.y * cell,
            child: _glossyCell(kColors[piece.color], cell - 3),
          ),
      ]),
    );
  }

  Widget _statCard(String label, String value, Color valueColor) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, Color(0xFFE7E2FF)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.7)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 8,
                offset: const Offset(0, 3))
          ],
        ),
        child: Column(children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: Color(0xFF6B6390))),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (child, anim) =>
                ScaleTransition(scale: anim, child: child),
            child: Text(value,
                key: ValueKey(value),
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: valueColor)),
          ),
        ]),
      ),
    );
  }

  Widget _toggleButton(IconData icon, String label, VoidCallback onTap) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF241B57),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
  }

  void _toggleMusic() {
    setState(() => _musicOn = !_musicOn);
    if (_musicOn && _inForeground) {
      _music.play();
    } else {
      _music.pause();
    }
    _savePrefs();
  }

  void _leaveSplash() {
    if (!mounted || _screen != Screen.splash) return;
    setState(() => _screen = Screen.home);
  }

  /// Professional animated splash: glossy blocks drop in one by one,
  /// logo scales with elastic ease, rainbow title fades up, loading
  /// bar fills, then it glides into the home screen. Tap to skip.
  Widget _splashScreen() {
    Widget dropBlock(int color, int order) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 650 + order * 160),
        curve: Curves.elasticOut,
        builder: (context, t, child) => Transform.translate(
          offset: Offset(0, -90 * (1 - t)),
          child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
        ),
        child: _glossyCell(kColors[color], 46),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _leaveSplash,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  Colors.white.withOpacity(0.24),
                  Colors.white.withOpacity(0.04),
                ]),
                border: Border.all(
                    color: Colors.white.withOpacity(0.4), width: 1.5),
                boxShadow: [
                  BoxShadow(
                      color: const Color(0xFFAA64FF).withOpacity(0.6),
                      blurRadius: 40,
                      spreadRadius: 3),
                ],
              ),
              child: Stack(alignment: Alignment.center, children: [
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    dropBlock(0, 0),
                    dropBlock(1, 1),
                  ]),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    dropBlock(4, 2),
                    dropBlock(3, 3),
                  ]),
                ]),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 1100),
                  curve: Curves.elasticOut,
                  builder: (context, t, child) =>
                      Transform.scale(scale: t, child: child),
                  child: const Icon(Icons.star, size: 40, color: Colors.white),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(
                    offset: Offset(0, 24 * (1 - t)), child: child),
              ),
              child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [
                    Color(0xFFFF5C5C),
                    Color(0xFFFFAA28),
                    Color(0xFFFFDC3C),
                    Color(0xFF46D26E),
                    Color(0xFF32AAFF),
                    Color(0xFFAA64FF),
                  ],
                ).createShader(bounds),
                child: const Text('PRISM POP!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 50,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 2)),
              ),
            ),
            const SizedBox(height: 8),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1200),
              curve: Curves.easeOut,
              builder: (context, t, child) => Opacity(opacity: t, child: child),
              child: const Text('Drag - Match - Pop!',
                  style: TextStyle(color: Colors.white70, fontSize: 16)),
            ),
            const SizedBox(height: 34),
            // Rainbow loading bar.
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 210,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 2100),
                  curve: Curves.easeInOut,
                  builder: (context, t, _) => Stack(children: [
                    Container(height: 9, color: Colors.white12),
                    FractionallySizedBox(
                      widthFactor: t,
                      child: Container(
                        height: 9,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(colors: [
                            Color(0xFFFF5C5C),
                            Color(0xFFFFAA28),
                            Color(0xFF46D26E),
                            Color(0xFF32AAFF),
                            Color(0xFFAA64FF),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Loading...',
                style: TextStyle(color: Colors.white38, fontSize: 12)),
          ]),
        ),
      ),
    );
  }

  // --- Premium home (v1.0.6) ---------------------------------------
  // Big glossy PRISM POP logo, Adventure / Classic mode buttons and a
  // More Games shelf of glossy app boxes, in the style the owner
  // asked for, with original Prism Pop branding throughout.

  // Open the More Games page: show bundled/cached boxes instantly,
  // then fetch the remote Firestore list and merge it in, so a game
  // added from the dashboard appears without an app update.
  void _openMoreGames() {
    _playSfx('click');
    setState(() {
      _screen = Screen.moreGames;
      _moreGamesQuery = '';
    });
    MoreGamesService.instance.cached().then((games) {
      if (mounted && _screen == Screen.moreGames) {
        setState(() => _moreGames = games);
      }
    });
    MoreGamesService.instance.refresh().then((games) {
      if (mounted && _screen == Screen.moreGames) {
        setState(() => _moreGames = games);
      }
    });
  }

  Future<void> _openMoreGame(MoreGame game) async {
    _playSfx('click');
    Backend.instance.log('more_game_tap', {'game': game.packageId});
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(game.storeUrl),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      _toast('Play Store khula jayni — internet on kore abar try korun');
    }
  }

  // One glossy logo letter: rainbow gradient face, white gloss shine,
  // chunky drop shadow and a slight playful tilt.
  Widget _logoLetter(String letter, Color color, double size, double tilt) {
    return Transform.rotate(
      angle: tilt,
      child: Stack(children: [
        // Chunky 3D base.
        Transform.translate(
          offset: const Offset(0, 5),
          child: Text(letter,
              style: TextStyle(
                  fontSize: size,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  color: Color.lerp(color, Colors.black, 0.45))),
        ),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(color, Colors.white, 0.55)!,
              color,
              Color.lerp(color, Colors.black, 0.18)!,
            ],
            stops: const [0, 0.45, 1],
          ).createShader(bounds),
          child: Text(letter,
              style: TextStyle(
                  fontSize: size,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  color: Colors.white,
                  shadows: const [
                    Shadow(
                        color: Colors.black38,
                        blurRadius: 10,
                        offset: Offset(0, 6)),
                  ])),
        ),
      ]),
    );
  }

  Widget _prismLogo() {
    const prism = 'PRISM';
    const tilts = [-0.06, 0.04, -0.03, 0.05, -0.05];
    return AnimatedBuilder(
      animation: _bgAnim,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, -6 * _bgAnim.value),
        child: child,
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // Golden prism gem crowning the logo.
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFE97A), Color(0xFFFFAA28)],
            ),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                  color: const Color(0xFFFFAA28).withOpacity(0.7),
                  blurRadius: 18,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: const Icon(Icons.diamond, size: 26, color: Colors.white),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < prism.length; i++)
              _logoLetter(prism[i], kColors[i % kColors.length], 56, tilts[i]),
          ]),
        ),
        // POP! in glossy cyan italic, like a second logo line.
        Stack(children: [
          Transform.translate(
            offset: const Offset(0, 5),
            child: const Text('POP!',
                style: TextStyle(
                    fontSize: 48,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    height: 1,
                    letterSpacing: 4,
                    color: Color(0xFF0B4F8A))),
          ),
          ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF9BF3FF), Color(0xFF22C8F5), Color(0xFF0E8FE0)],
              stops: [0, 0.5, 1],
            ).createShader(bounds),
            child: const Text('POP!',
                style: TextStyle(
                    fontSize: 48,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    height: 1,
                    letterSpacing: 4,
                    color: Colors.white,
                    shadows: [
                      Shadow(
                          color: Colors.black38,
                          blurRadius: 12,
                          offset: Offset(0, 6)),
                    ])),
          ),
        ]),
        const SizedBox(height: 4),
        const Text('D R A G   •   M A T C H   •   P O P',
            style: TextStyle(
                color: Color(0xFFBFE9FF),
                fontSize: 13,
                fontWeight: FontWeight.w900,
                letterSpacing: 1)),
      ]),
    );
  }

  // Wide glossy mode button with icon, title, subtitle and shine.
  Widget _modeButton({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
            border:
                Border.all(color: Colors.white.withOpacity(0.65), width: 1.6),
            boxShadow: [
              BoxShadow(
                  color: colors.last.withOpacity(0.65),
                  blurRadius: 18,
                  offset: const Offset(0, 7)),
            ],
          ),
          child: Stack(children: [
            // Top gloss shine.
            Positioned(
              left: 14,
              right: 14,
              top: 6,
              child: Container(
                height: 16,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: Colors.white.withOpacity(0.28),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.25),
                    border: Border.all(color: Colors.white, width: 1.6),
                  ),
                  child: Icon(icon, size: 28, color: Colors.white),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              fontStyle: FontStyle.italic,
                              height: 1.05,
                              color: Colors.white,
                              shadows: [
                                Shadow(
                                    color: Colors.black26,
                                    blurRadius: 6,
                                    offset: Offset(0, 3)),
                              ])),
                      Text(subtitle,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.white.withOpacity(0.92))),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, size: 30, color: Colors.white),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  // One glossy More Games app box: drawn icon + name pill below.
  // Professional glossy app-icon box: rounded squircle, gradient,
  // drawn art / bold symbol badge, gloss highlight and shadow.
  Widget _moreGameBox(MoreGame game, {double size = 78}) {
    final radius = BorderRadius.circular(size * 0.28);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openMoreGame(game),
        borderRadius: radius,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(game.colors.first, Colors.white, 0.25)!,
                  game.colors.first,
                  game.colors.last,
                  Color.lerp(game.colors.last, Colors.black, 0.25)!,
                ],
                stops: const [0, 0.35, 0.8, 1],
              ),
              border: Border.all(color: Colors.white, width: 2.4),
              boxShadow: [
                BoxShadow(
                    color: game.colors.last.withOpacity(0.70),
                    blurRadius: 16,
                    offset: const Offset(0, 7)),
                BoxShadow(
                    color: Colors.black.withOpacity(0.25),
                    blurRadius: 6,
                    offset: const Offset(0, 3)),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(children: [
                Positioned.fill(
                  child: CustomPaint(painter: _MoreGameIconPainter(game.kind)),
                ),
                if (game.kind == 'emoji')
                  Center(
                    child: Container(
                      width: size * 0.62,
                      height: size * 0.62,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          Colors.white.withOpacity(0.95),
                          Colors.white.withOpacity(0.55),
                        ]),
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withOpacity(0.30),
                              blurRadius: 10,
                              offset: const Offset(0, 4)),
                        ],
                      ),
                      child: Stack(alignment: Alignment.center, children: [
                        Icon(moreGameSymbol(game),
                            size: size * 0.40,
                            color: game.colors.last,
                            shadows: const [
                              Shadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 2)),
                            ]),
                        // Small theme emoji as a corner accent only.
                        Positioned(
                          right: size * 0.02,
                          bottom: size * 0.02,
                          child: Text(game.emoji,
                              style: TextStyle(fontSize: size * 0.20)),
                        ),
                      ]),
                    ),
                  ),
                // Diagonal gloss highlight across the top.
                Positioned(
                  left: -size * 0.2,
                  right: -size * 0.2,
                  top: -size * 0.34,
                  child: Transform.rotate(
                    angle: -0.35,
                    child: Container(
                      height: size * 0.52,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withOpacity(0.55),
                            Colors.white.withOpacity(0.05),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Inner rim light.
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                          color: Colors.white.withOpacity(0.55), width: 1.2),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: const LinearGradient(
                  colors: [Color(0xFF5B7CFF), Color(0xFF3A4FD0)]),
              border: Border.all(color: Colors.white.withOpacity(0.7)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 6,
                    offset: const Offset(0, 3)),
              ],
            ),
            child: Text(game.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
          ),
        ]),
      ),
    );
  }


  int get _medalCount =>
      (_adventureLevel - 1) + (_best ~/ 1000) + _dailyStreak;
  bool get _dailyRewardReady => _dailyRewardClaimed != dayKey(DateTime.now());

  void _claimDailyReward() {
    if (!_dailyRewardReady) {
      _toast('Aajker daily reward neya hoyeche — kal abar asun');
      return;
    }
    setState(() {
      _points += 50;
      _dailyRewardClaimed = dayKey(DateTime.now());
    });
    _savePrefs();
    _playSfx('levelup');
    Backend.instance.log('daily_reward', {'points': 50, 'balance': _points});
    _toast('Daily reward: +50 coins!');
  }

  void _openMedals() {
    _playSfx('click');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Row(children: [
          Icon(Icons.military_tech, color: Color(0xFFFFAA28), size: 32),
          SizedBox(width: 8),
          Text('Medal', style: TextStyle(fontWeight: FontWeight.w900)),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _medalRow(Icons.map, 'Adventure levels complete',
              '${_adventureLevel - 1}'),
          _medalRow(Icons.emoji_events, 'Best score medal', '${_best ~/ 1000}'),
          _medalRow(Icons.local_fire_department, 'Daily victory streak',
              'x$_dailyStreak'),
          const Divider(),
          _medalRow(Icons.star, 'Total medals', '$_medalCount'),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  Widget _medalRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Icon(icon, color: const Color(0xFF2A3F8F)),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
      ]),
    );
  }

  void _openSettings() {
    _playSfx('click');
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Row(children: [
            Icon(Icons.settings, color: Color(0xFF2A3F8F), size: 30),
            SizedBox(width: 8),
            Text('Settings', style: TextStyle(fontWeight: FontWeight.w900)),
          ]),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(
              secondary: const Icon(Icons.music_note),
              title: const Text('Music'),
              value: _musicOn,
              onChanged: (_) { _toggleMusic(); setLocal(() {}); },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.volume_up),
              title: const Text('Sound'),
              value: _soundOn,
              onChanged: (_) { _toggleSound(); setLocal(() {}); },
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Drag blocks, complete lines, pop! Bomb clears 5 cells.',
                  textAlign: TextAlign.center),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      ),
    );
  }

  // Round golden top button with label + red dot (Medal / Spin style).
  Widget _topRoundButton(IconData icon, String label, VoidCallback onTap,
      {bool dot = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFE97A), Color(0xFFFF8A28)],
              ),
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: [
                BoxShadow(
                    color: const Color(0xFFFFAA28).withOpacity(0.7),
                    blurRadius: 14,
                    offset: const Offset(0, 4)),
              ],
            ),
            child: Icon(icon, size: 26, color: Colors.white),
          ),
          if (dot)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFFF5C5C),
                  border: Border.all(color: Colors.white, width: 1.6),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _homeScreen() {
    return Container(
      // Bright blue home backdrop, premium and clean; the game screen
      // keeps its deep purple prism backdrop.
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF123A9E), Color(0xFF0B5FD6), Color(0xFF0A8FE0)],
        ),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Top row: Best + Coins pills, Medal, Spin, Settings.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(children: [
                    _homePill(Icons.emoji_events, 'Best', '$_best',
                        const Color(0xFFFFDC3C)),
                    const SizedBox(width: 8),
                    _homePill(Icons.monetization_on, 'Coins', '$_points',
                        const Color(0xFFFFB020)),
                    const SizedBox(width: 18),
                    _topRoundButton(Icons.military_tech, 'Medal', _openMedals,
                        dot: _dailyRewardReady),
                    const SizedBox(width: 10),
                    _topRoundButton(Icons.casino, 'Spin', _openSpin, dot: true),
                    const SizedBox(width: 10),
                    _topRoundButton(Icons.settings, 'Settings', _openSettings),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  _prismLogo(),
                  const SizedBox(height: 16),
                  // Adventure journey card (white, like a trophy card).
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.30),
                            blurRadius: 14,
                            offset: const Offset(0, 6)),
                      ],
                    ),
                    child: Column(children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: const BoxDecoration(
                          color: Color(0xFFB9C8F5),
                          borderRadius:
                              BorderRadius.vertical(top: Radius.circular(18)),
                        ),
                        child: const Text('Adventure Journey',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF2A3F8F),
                                fontSize: 15,
                                fontWeight: FontWeight.w900)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 10),
                        child: Row(children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFFE97A), Color(0xFFFFAA28)],
                              ),
                            ),
                            child: const Icon(Icons.emoji_events,
                                size: 28, color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                                'Level $_adventureLevel  •  pop $_adventureTarget lines',
                                style: const TextStyle(
                                    color: Color(0xFF2A3F8F),
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900)),
                          ),
                          Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.star,
                                size: 20, color: Color(0xFFFF5CA8)),
                            Text('$_points',
                                style: const TextStyle(
                                    color: Color(0xFF2A3F8F),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900)),
                          ]),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  _modeButton(
                    icon: Icons.place,
                    title: 'Adventure',
                    subtitle:
                        'Level $_adventureLevel — pop $_adventureTarget lines to win',
                    colors: const [Color(0xFFFFC94D), Color(0xFFF59A00)],
                    onTap: () => _newGame(GameMode.adventure),
                  ),
                  const SizedBox(height: 14),
                  _modeButton(
                    icon: Icons.all_inclusive,
                    title: 'Classic',
                    subtitle: 'Endless — kotodur jete parben?',
                    colors: const [Color(0xFF2AD4A0), Color(0xFF0FA37A)],
                    onTap: () => _newGame(GameMode.classic),
                  ),
                  const SizedBox(height: 14),
                  _modeButton(
                    icon: Icons.sports_esports,
                    title: 'More Games',
                    subtitle: 'Amader baki game gulo dekhen',
                    colors: const [Color(0xFF38C8FF), Color(0xFF0E8FE0)],
                    onTap: _openMoreGames,
                  ),
                  const SizedBox(height: 18),
                  // Separate Music / Sound glass toggles.
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _homeToggle(_musicOn ? Icons.music_note : Icons.music_off,
                        'Music', _musicOn, _toggleMusic),
                    const SizedBox(width: 12),
                    _homeToggle(_soundOn ? Icons.volume_up : Icons.volume_off,
                        'Sound', _soundOn, _toggleSound),
                  ]),
                  const SizedBox(height: 16),
                  // Daily victories + daily reward card.
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.30),
                            blurRadius: 14,
                            offset: const Offset(0, 6)),
                      ],
                    ),
                    child: Column(children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: const BoxDecoration(
                          color: Color(0xFFB9C8F5),
                          borderRadius:
                              BorderRadius.vertical(top: Radius.circular(18)),
                        ),
                        child: const Text('Consecutive Daily Victories',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF2A3F8F),
                                fontSize: 15,
                                fontWeight: FontWeight.w900)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 10),
                        child: Row(children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFFE97A), Color(0xFFFFAA28)],
                              ),
                            ),
                            child: const Icon(Icons.workspace_premium,
                                size: 28, color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text('WIN  x$_dailyStreak',
                                style: const TextStyle(
                                    color: Color(0xFF2A3F8F),
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900)),
                          ),
                          ElevatedButton.icon(
                            onPressed: _claimDailyReward,
                            icon: Icon(_dailyRewardReady
                                ? Icons.card_giftcard
                                : Icons.check_circle),
                            label: Text(_dailyRewardReady
                                ? 'Daily +50'
                                : 'Claimed'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _dailyRewardReady
                                  ? const Color(0xFFFF8A28)
                                  : Colors.grey,
                              foregroundColor: Colors.white,
                              textStyle:
                                  const TextStyle(fontWeight: FontWeight.w900),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                            ),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  // Bottom other-games icon strip (tap -> Play Store).
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final name in const [
                        'Mahjong Bloom',
                        'Starlight Sudoku',
                        'Snake Escape',
                        'Tea House Sort',
                      ])
                        SizedBox(
                          width: 76,
                          child: _moreGameBox(
                            _moreGames.firstWhere((g) => g.name == name,
                                orElse: () => kMoreGames
                                    .firstWhere((g) => g.name == name)),
                            size: 62,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  // Separate More Games page: glossy app boxes (drawn logo + name)
  // in a grid. Tapping a box opens its Play Store listing.
  Widget _moreGamesScreen() {
    final query = _moreGamesQuery.trim().toLowerCase();
    final games = query.isEmpty
        ? _moreGames
        : _moreGames
            .where((g) => g.name.toLowerCase().contains(query))
            .toList();
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF123A9E), Color(0xFF0B5FD6), Color(0xFF0A8FE0)],
        ),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              child: Column(children: [
                Row(children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        _playSfx('click');
                        setState(() => _screen = Screen.home);
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Ink(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: Colors.white.withOpacity(0.18),
                          border: Border.all(
                              color: Colors.white.withOpacity(0.6), width: 1.4),
                        ),
                        child: const Icon(Icons.arrow_back,
                            color: Colors.white, size: 24),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Icon(Icons.sports_esports,
                      color: Colors.white, size: 30),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('More Games',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              fontStyle: FontStyle.italic,
                              shadows: [
                                Shadow(
                                    color: Colors.black26,
                                    blurRadius: 8,
                                    offset: Offset(0, 3)),
                              ])),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(
                    '${_moreGames.length}ta game — ekta-te tap korun, Play Store khulbe',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Color(0xFFBFE9FF),
                        fontSize: 14,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                // Search across all boxes.
                TextField(
                  onChanged: (v) => setState(() => _moreGamesQuery = v),
                  style: const TextStyle(
                      color: Color(0xFF123A9E), fontWeight: FontWeight.w800),
                  decoration: InputDecoration(
                    hintText: 'Game khujun…',
                    hintStyle: const TextStyle(color: Color(0xFF5B7CFF)),
                    prefixIcon:
                        const Icon(Icons.search, color: Color(0xFF123A9E)),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                const SizedBox(height: 18),
                if (games.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Text('Ei name-e kono game nai',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800)),
                  )
                else
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 20,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.72,
                    children: [
                      for (final game in games) _moreGameBox(game, size: 86),
                    ],
                  ),
                const SizedBox(height: 24),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: Colors.white.withOpacity(0.14),
                    border: Border.all(color: Colors.white.withOpacity(0.4)),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.storefront, color: Color(0xFFFFDC3C), size: 20),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text('Sob game Play Store-e pawa jabe',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        );
      }),
    );
  }

  Widget _homePill(IconData icon, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withOpacity(0.55)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 7),
        Text('$label: $value',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _homeToggle(IconData icon, String label, bool on, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            color: on
                ? Colors.white.withOpacity(0.92)
                : Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.35)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon,
                  size: 19,
                  color: on ? const Color(0xFF241B57) : Colors.white54),
              const SizedBox(width: 7),
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: on ? const Color(0xFF241B57) : Colors.white54)),
            ]),
          ),
        ),
      ),
    );
  }

  // --- Instant drag -------------------------------------------------
  // Pointer down starts the drag immediately (piece lifts under the
  // finger at once); a short tap without movement still selects.
  void _pointerDown(int i, PointerDownEvent e) {
    if (_activePointer != null || _tray[i] == null || _clearing) return;
    _activePointer = e.pointer;
    _pointerDownPos = e.position;
    setState(() {
      _dragIndex = i;
      _selected = i;
      _bombMode = false;
    });
    _dragPos.value = (index: i, pos: e.position);
    _updateHover(i, e.position);
  }

  void _pointerMove(int i, PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    _dragPos.value = (index: i, pos: e.position);
    _updateHover(i, e.position);
  }

  void _updateHover(int i, Offset globalPos) {
    final piece = _tray[i];
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    if (piece == null || box == null) return;
    final local = box.globalToLocal(globalPos) -
        Offset(piece.width * _cellSize / 2, piece.height * _cellSize / 2);
    final snapped = _snap(piece, local, _cellSize);
    final next = (row: snapped.y, col: snapped.x);
    if (_hover.value != next) _hover.value = next;
  }

  void _pointerUp(int i, PointerUpEvent e) {
    if (e.pointer != _activePointer) return;
    final down = _pointerDownPos;
    final hover = _hover.value;
    _activePointer = null;
    _pointerDownPos = null;
    _dragPos.value = null;
    _hover.value = null;
    setState(() => _dragIndex = null);
    final moved = down == null ? 999.0 : (e.position - down).distance;
    if (moved < 12) {
      // Plain tap: toggle selection (tap-to-place still works).
      setState(() => _selected = _selected == i ? null : i);
      _playSfx('click');
      return;
    }
    if (hover != null) _place(i, hover.row, hover.col);
  }

  void _pointerCancel(int i, PointerCancelEvent e) {
    if (e.pointer != _activePointer) return;
    _activePointer = null;
    _pointerDownPos = null;
    _dragPos.value = null;
    _hover.value = null;
    setState(() => _dragIndex = null);
  }

  // Power-up button: each use costs one rewarded ad (AD badge).
  Widget _powerButton(String label, IconData icon, Color color, bool active,
      VoidCallback onTap) {
    final loading = _adBusy && _adLoadingName == label;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: active
                  ? [Color.lerp(color, Colors.white, 0.25)!, color]
                  : [
                      Colors.white.withOpacity(0.20),
                      Colors.white.withOpacity(0.08),
                    ],
            ),
            border: Border.all(
              color: active ? Colors.white : color.withOpacity(0.75),
              width: active ? 2.2 : 1.4,
            ),
            boxShadow: [
              BoxShadow(
                  color: color.withOpacity(active ? 0.65 : 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 4))
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.lerp(color, Colors.white, 0.45)!,
                      color,
                      Color.lerp(color, Colors.black, 0.2)!,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                        color: color.withOpacity(0.6),
                        blurRadius: 8,
                        offset: const Offset(0, 3))
                  ],
                ),
                child: loading
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Colors.white),
                      )
                    : Icon(icon, size: 19, color: Colors.white),
              ),
              Positioned(
                right: -9,
                top: -6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFDC3C),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: const Color(0xFF241B57), width: 1.2),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.play_arrow, size: 10, color: Color(0xFF241B57)),
                    Text('AD',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF241B57))),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 5),
            Text(loading ? 'Ad loading…' : label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                  color: Colors.white,
                )),
          ]),
        ),
      ),
    );
  }

  Widget _trayBox(int i, double boardSize, double cell) {
    final piece = _tray[i];
    final selected = _selected == i;
    final accent =
        piece == null ? const Color(0xFF46D26E) : kColors[piece.color];
    final boxW = boardSize / 3 - 12;
    // Fit every shape inside its box, including 4-wide and 3x3 pieces.
    final trayCell = piece == null
        ? cell * 0.62
        : min(cell * 0.62, min((boxW - 14) / piece.width, 74 / piece.height));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: 96,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: selected
              ? [const Color(0xFFFFF6D8), const Color(0xFFFFE3A3)]
              : [
                  Colors.white.withOpacity(0.22),
                  Colors.white.withOpacity(0.07),
                ],
        ),
        border: Border.all(
          color: selected ? const Color(0xFFFFAA28) : accent.withOpacity(0.55),
          width: selected ? 3 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withOpacity(selected ? 0.55 : 0.25),
            blurRadius: selected ? 16 : 9,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(children: [
        // Soft inner glow in the piece colour.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: RadialGradient(
                center: const Alignment(0, -0.4),
                radius: 1.1,
                colors: [accent.withOpacity(0.20), Colors.transparent],
              ),
            ),
          ),
        ),
        Center(
          child: piece == null
              ? Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF46D26E).withOpacity(0.18),
                    border:
                        Border.all(color: const Color(0xFF46D26E), width: 2),
                  ),
                  child: const Icon(Icons.check,
                      size: 24, color: Color(0xFF46D26E)),
                )
              : Listener(
                  // Raw pointer: drag starts the instant the finger
                  // touches - no long-press hold, no arena delay -
                  // even while the banner is loading or offline.
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => _pointerDown(i, e),
                  onPointerMove: (e) => _pointerMove(i, e),
                  onPointerUp: (e) => _pointerUp(i, e),
                  onPointerCancel: (e) => _pointerCancel(i, e),
                  child: Opacity(
                    opacity: _dragIndex == i ? 0.30 : 1.0,
                    child: _pieceWidget(piece, trayCell),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _gameScreen(double boardSize) {
    final cell = boardSize / n;
    _cellSize = cell;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                  _mode == GameMode.adventure
                      ? 'PRISM POP!  🗺️ Lv $_adventureLevel'
                      : 'PRISM POP!  ∞ Classic',
                  style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white)),
            ),
          ),
          for (final b in [
            IconButton(
                onPressed: _openSpin,
                icon: const Icon(Icons.casino, color: Color(0xFFFFDC3C))),
            IconButton(
                onPressed: () => setState(() => _screen = Screen.home),
                icon: const Icon(Icons.home, color: Colors.white)),
            IconButton(
                onPressed: _toggleMusic,
                icon: Icon(_musicOn ? Icons.music_note : Icons.music_off,
                    color: Colors.white)),
            IconButton(
                onPressed: _toggleSound,
                icon: Icon(_soundOn ? Icons.volume_up : Icons.volume_off,
                    color: Colors.white)),
            IconButton(
                onPressed: () => _newGame(),
                icon: const Icon(Icons.refresh, color: Colors.white)),
          ])
            SizedBox(
                width: 40,
                child: IconButtonTheme(
                  data: const IconButtonThemeData(
                    style: ButtonStyle(
                      padding: WidgetStatePropertyAll(EdgeInsets.zero),
                      minimumSize: WidgetStatePropertyAll(Size(40, 40)),
                    ),
                  ),
                  child: b,
                )),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(children: [
          _statCard('SCORE', '$_score', const Color(0xFFFF5C5C)),
          _statCard('BEST', '$_best', const Color(0xFF241B57)),
          _statCard('COMBO', 'x$_combo', const Color(0xFFFFAA28)),
          _statCard('LEVEL', '$_effectiveLevel', const Color(0xFF32AAFF)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(children: [
          Row(children: [
            const Icon(Icons.flag, size: 13, color: Color(0xFF46D26E)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                _mode == GameMode.adventure
                    ? 'Adventure Lv $_adventureLevel — pop $_lines/$_adventureTarget lines'
                    : 'Level $_level - next ad: level ${((_level ~/ 10) + 1) * 10}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700),
              ),
            ),
            Text(
                '${((_mode == GameMode.adventure ? (_lines / _adventureTarget).clamp(0.0, 1.0) : _levelProgress) * 100).round()}%',
                style: const TextStyle(
                    color: Color(0xFF46D26E),
                    fontSize: 11,
                    fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: TweenAnimationBuilder<double>(
              tween: Tween(
                  begin: 0,
                  end: _mode == GameMode.adventure
                      ? (_lines / _adventureTarget).clamp(0.0, 1.0)
                      : _levelProgress),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 9,
                backgroundColor: Colors.white24,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(Color(0xFF46D26E)),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      // Animated rotating glowing rainbow border. Only this thin
      // border layer repaints (RepaintBoundary + painter listenable);
      // board cells and dragging are never rebuilt by it.
      RepaintBoundary(
        child: CustomPaint(
          painter: _RotatingBorderPainter(_borderAnim),
          child: Container(
            width: boardSize + 12,
            height: boardSize + 12,
            padding: const EdgeInsets.all(6),
            child: Container(
              decoration: BoxDecoration(
                  color: const Color(0xFF342A6E),
                  borderRadius: BorderRadius.circular(18)),
              child: Stack(children: [
                RepaintBoundary(
                    child: SizedBox(
                  key: _boardKey,
                  width: boardSize,
                  height: boardSize,
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: n),
                    itemCount: n * n,
                    itemBuilder: (context, index) {
                      final r = index ~/ n, c = index % n;
                      final value = _board[r][c];
                      return GestureDetector(
                        onTap: () {
                          if (_bombMode) {
                            _useBomb(r, c);
                          } else if (_selected != null) {
                            _place(_selected!, r, c);
                          }
                        },
                        child: Stack(children: [
                          value == null
                              ? Container(
                                  margin: const EdgeInsets.all(1.5),
                                  decoration: BoxDecoration(
                                      color: const Color(0xFF453A85),
                                      borderRadius: BorderRadius.circular(8)),
                                )
                              : _glossyCell(kColors[value], cell - 3),
                          // Bomb aiming: filled cells glow red as targets.
                          if (_bombMode && value != null)
                            Container(
                              margin: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFFFF5C5C), width: 2),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFFF5C5C)
                                        .withOpacity(0.55),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                          if (_clearingCells.contains(index))
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.75),
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: Colors.white, width: 2.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFFFDC3C)
                                        .withOpacity(0.95),
                                    blurRadius: 16,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                        ]),
                      );
                    },
                  ),
                )),
                // Ghost preview + gold line glow: repainted alone via
                // ValueNotifier while dragging; board cells never rebuild.
                Positioned.fill(
                  child: IgnorePointer(
                    child: ValueListenableBuilder<({int row, int col})?>(
                      valueListenable: _hover,
                      builder: (context, hover, _) {
                        final piece =
                            _dragIndex == null ? null : _tray[_dragIndex!];
                        if (hover == null || piece == null) {
                          return const SizedBox.shrink();
                        }
                        final valid = _canPlace(piece, hover.row, hover.col);
                        final glow = valid
                            ? _wouldClear(piece, hover.row, hover.col)
                            : (rows: <int>{}, cols: <int>{});
                        return CustomPaint(
                          painter: _GhostPainter(
                            piece: piece,
                            row: hover.row,
                            col: hover.col,
                            valid: valid,
                            glowRows: glow.rows,
                            glowCols: glow.cols,
                            cell: cell,
                            n: n,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                // Bomb aiming banner (after the rewarded ad): tells the
                // player exactly what to do next, with an X to cancel.
                if (_bombMode)
                  Positioned(
                    top: 8, left: 8, right: 8,
                    // Tapping the banner itself blasts the top-centre
                    // 5 cells, so it never blocks a board tap silently.
                    child: GestureDetector(
                      onTap: () => _useBomb(0, n ~/ 2),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [
                            Color(0xFFFF5C5C),
                            Color(0xFFFFAA28),
                          ]),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white, width: 1.6),
                          boxShadow: [
                            BoxShadow(
                                color:
                                    const Color(0xFFFF5C5C).withOpacity(0.65),
                                blurRadius: 14,
                                offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Row(children: [
                          const Text('💣', style: TextStyle(fontSize: 20)),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Board-e tap korun — 5 cell blast hobe!',
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white),
                            ),
                          ),
                          GestureDetector(
                            onTap: _cancelBomb,
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.25),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.close,
                                  size: 18, color: Colors.white),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          for (var i = 0; i < 3; i++)
            Expanded(child: _trayBox(i, boardSize, cell)),
        ]),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          _powerButton(
              'Bomb', Icons.bolt, const Color(0xFFFF5C5C), _bombMode, _tapBomb),
          _powerButton('Shuffle', Icons.shuffle, const Color(0xFF32AAFF), false,
              _useShuffle),
          _powerButton(
              'Undo', Icons.undo, const Color(0xFFAA64FF), false, _useUndo),
        ]),
      ),
      const Spacer(),
    ]);
  }

  Widget _spinScreen() {
    final size = min(MediaQuery.of(context).size.width - 64, 320.0);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Row(children: [
          IconButton(
            onPressed:
                _spinning ? null : () => setState(() => _screen = _spinReturn),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
          const Text('SPIN & WIN',
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: Colors.white)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
                color: const Color(0xFFFFDC3C),
                borderRadius: BorderRadius.circular(18)),
            child: Text('⭐ $_points pts',
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF241B57))),
          ),
        ]),
      ),
      const Spacer(),
      Stack(alignment: Alignment.topCenter, clipBehavior: Clip.none, children: [
        AnimatedRotation(
          turns: _wheelTurns,
          duration: const Duration(seconds: 4),
          curve: Curves.easeOutCubic,
          onEnd: _onWheelStopped,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 6),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10))
              ],
            ),
            child: CustomPaint(painter: _WheelPainter()),
          ),
        ),
        const Positioned(
          top: -14,
          child:
              Icon(Icons.arrow_drop_down, size: 52, color: Color(0xFFFFDC3C)),
        ),
        Positioned(
          top: size / 2 - 30,
          child: Container(
            width: 60,
            height: 60,
            decoration: const BoxDecoration(
                color: Colors.white, shape: BoxShape.circle),
            child: const Icon(Icons.star, size: 34, color: Color(0xFFFFAA28)),
          ),
        ),
      ]),
      const SizedBox(height: 26),
      SizedBox(
        height: 30,
        child: Text(
          _spinning
              ? 'Spinning…'
              : (_spinMessage ?? 'Watch an ad, spin, win points!'),
          style: const TextStyle(
              fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white),
        ),
      ),
      const SizedBox(height: 12),
      ElevatedButton.icon(
        onPressed: (_spinning || _adBusy) ? null : _spinWithAd,
        icon: const Icon(Icons.play_circle_fill),
        label: Text(_spinning ? 'Spinning…' : 'Watch Ad & Spin',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFFF5CA8),
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.white24,
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          elevation: 8,
        ),
      ),
      const Spacer(),
    ]);
  }

  Widget _endRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF6B6390))),
        Text(value,
            style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Color(0xFF241B57))),
      ]),
    );
  }

  Widget _endScreen() {
    final stars = _score >= 2000 ? 3 : (_score >= 800 ? 2 : 1);
    return Column(children: [
      const Spacer(),
      const Icon(Icons.emoji_events, size: 76, color: Color(0xFFFFDC3C)),
      Text('★' * stars + '☆' * (3 - stars),
          style: const TextStyle(fontSize: 44, color: Color(0xFFFFDC3C))),
      Text(_adventureWon ? 'Level Complete! 🎉' : 'Game Over!',
          style: const TextStyle(
              fontSize: 36, fontWeight: FontWeight.w900, color: Colors.white)),
      if (_adventureWon)
        const Text('+50 points bonus!',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Color(0xFFFFDC3C))),
      const SizedBox(height: 14),
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          _endRow('Score', '$_score'),
          _endRow('Best', '$_best'),
          _endRow('Level',
              '${_adventureWon ? _adventureLevel - 1 : _effectiveLevel}'),
          _endRow('Lines popped', '$_lines'),
          _endRow('Moves', '$_moves'),
        ]),
      ),
      const SizedBox(height: 20),
      if (!_secondChanceUsed && !_adventureWon)
        ElevatedButton.icon(
          onPressed: _secondChance,
          icon: const Icon(Icons.play_circle_fill),
          label: const Text('Watch ad: Second Chance'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFFF5CA8),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          ),
        ),
      const SizedBox(height: 12),
      ElevatedButton(
        onPressed: () => _newGame(),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF46D26E),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        ),
        child: Text(_adventureWon ? 'Next Level ▶' : 'Play Again',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _toggleButton(Icons.casino, 'Spin & Win', _openSpin),
        const SizedBox(width: 12),
        _toggleButton(
            Icons.home, 'Home', () => setState(() => _screen = Screen.home)),
      ]),
      const Spacer(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final boardSize = min(width - 36, 420.0);
    return Scaffold(
      body: Stack(children: [
        // Premium animated backdrop: deep gradient + drifting glow orbs
        // and floating glossy blocks behind every screen.
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF4A2E8A), Color(0xFF241B57), Color(0xFF120B33)],
            ),
          ),
        ),
        // Static premium backdrop (gradient + glow orbs + floating
        // blocks). It used to repaint every frame forever, stealing
        // GPU from dragging on low-end phones; now it paints once.
        RepaintBoundary(
          child: Builder(builder: (context) {
            final w = MediaQuery.of(context).size.width;
            final h = MediaQuery.of(context).size.height;
            Widget orb(double x, double y, double size, Color color) =>
                Positioned(
                  left: x * w,
                  top: y * h,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        color.withOpacity(0.35),
                        Colors.transparent,
                      ]),
                    ),
                  ),
                );
            Widget block(double x, double y, double size, int color) =>
                Positioned(
                  left: x * w,
                  top: y * h,
                  child: Transform.rotate(
                    angle: 0.25,
                    child: Opacity(
                        opacity: 0.35,
                        child: _glossyCell(kColors[color], size)),
                  ),
                );
            return Stack(children: [
              orb(-0.20, -0.08, 340, const Color(0xFFAA64FF)),
              orb(0.62, 0.52, 380, const Color(0xFF32AAFF)),
              orb(0.15, 0.74, 300, const Color(0xFFFF5CA8)),
              block(0.06, 0.10, 30, 0),
              block(0.86, 0.16, 24, 2),
              block(0.78, 0.72, 34, 3),
              block(0.10, 0.82, 22, 4),
              block(0.90, 0.45, 18, 5),
              block(0.03, 0.48, 18, 6),
            ]);
          }),
        ),
        SafeArea(
          child: Column(children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.97, end: 1.0).animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(_screen),
                  child: switch (_screen) {
                    Screen.splash => _splashScreen(),
                    Screen.home => _homeScreen(),
                    Screen.game => _gameScreen(boardSize),
                    Screen.end => _endScreen(),
                    Screen.spin => _spinScreen(),
                    Screen.moreGames => _moreGamesScreen(),
                  },
                ),
              ),
            ),
            // ONE persistent banner for every screen: it loads once at
            // start instead of reloading (and janking drag) on every
            // screen change. Fixed height: no layout shift while it
            // loads, online or offline.
            // No ad on the splash screen; it keeps loading offstage
            // so home/game show it instantly without a reload.
            Visibility(
              visible: _screen != Screen.splash,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: const BannerAdBox(),
            ),
            const SizedBox(height: 6),
          ]),
        ),
        // Floating dragged piece: follows the finger via ValueNotifier,
        // repainting only itself.
        ValueListenableBuilder<({int index, Offset pos})?>(
          valueListenable: _dragPos,
          builder: (context, drag, _) {
            if (drag == null) return const SizedBox.shrink();
            final piece = _tray[drag.index];
            if (piece == null) return const SizedBox.shrink();
            final cell = _cellSize;
            return Positioned(
              left: drag.pos.dx - piece.width * cell / 2,
              top: drag.pos.dy - piece.height * cell / 2,
              child: IgnorePointer(
                child: Transform.scale(
                  scale: 1.06,
                  child: _pieceWidget(piece, cell),
                ),
              ),
            );
          },
        ),
        // Rewarded-ad loading overlay: tapping Bomb/Shuffle/Undo/Spin
        // shows this immediately while the ad loads (retrying in the
        // background), so the tap never looks like it did nothing.
        // The full-screen ad itself covers this once it shows.
        if (_adBusy)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withOpacity(0.45),
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 40),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2E2270),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                        color: Colors.white.withOpacity(0.35), width: 1.4),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.5),
                          blurRadius: 24,
                          offset: const Offset(0, 10)),
                    ],
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(
                        color: Color(0xFFFFDC3C), strokeWidth: 4),
                    const SizedBox(height: 16),
                    Text(
                      '${_adLoadingName ?? 'Power-up'} ad load hocche…',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: Colors.white),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Ad dekhlei unlock hobe',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white70),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Rotating glowing rainbow border around the board: a sweep
/// gradient that spins continuously, drawn twice (soft wide glow +
/// bright core line). Repaints only itself via the animation.
class _RotatingBorderPainter extends CustomPainter {
  _RotatingBorderPainter(this.animation) : super(repaint: animation);
  final Animation<double> animation;

  static const _colors = [
    Color(0xFFFF5C5C),
    Color(0xFFFFAA28),
    Color(0xFFFFDC3C),
    Color(0xFF46D26E),
    Color(0xFF32AAFF),
    Color(0xFFAA64FF),
    Color(0xFFFF5C5C),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect =
        RRect.fromRectAndRadius(rect.deflate(3), const Radius.circular(22));
    final gradient = SweepGradient(
      colors: _colors,
      transform: GradientRotation(animation.value * 2 * pi),
    );
    // Soft outer glow.
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = gradient.createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    // Bright rotating core.
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = gradient.createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
  }

  @override
  bool shouldRepaint(covariant _RotatingBorderPainter old) =>
      old.animation != animation;
}

/// Paints the drag ghost (green = fits, red = blocked) and the gold
/// glow on lines the placement would complete.
class _GhostPainter extends CustomPainter {
  _GhostPainter({
    required this.piece,
    required this.row,
    required this.col,
    required this.valid,
    required this.glowRows,
    required this.glowCols,
    required this.cell,
    required this.n,
  });
  final Piece piece;
  final int row, col, n;
  final bool valid;
  final Set<int> glowRows, glowCols;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()..color = const Color(0xFFFFDC3C).withOpacity(0.40);
    for (final r in glowRows) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(1.5, r * cell + 1.5, n * cell - 3, cell - 3),
            const Radius.circular(8)),
        gold,
      );
    }
    for (final c in glowCols) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(c * cell + 1.5, 1.5, cell - 3, n * cell - 3),
            const Radius.circular(8)),
        gold,
      );
    }
    final fill = Paint()
      ..color = (valid ? const Color(0xFF46D26E) : const Color(0xFFFF5C5C))
          .withOpacity(0.55);
    final border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final c in piece.cells) {
      final rect = Rect.fromLTWH((col + c.x) * cell + 1.5,
          (row + c.y) * cell + 1.5, cell - 3, cell - 3);
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(8));
      canvas.drawRRect(rr, fill);
      canvas.drawRRect(rr, border);
    }
  }

  @override
  bool shouldRepaint(covariant _GhostPainter old) =>
      old.row != row ||
      old.col != col ||
      old.valid != valid ||
      old.piece != piece ||
      old.cell != cell;
}

/// Paints the 8 coloured spin-wheel segments with their point labels.
/// Segment 0 starts at the top and segments go clockwise, matching
/// [spinTargetTurns].
class _WheelPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final seg = 2 * pi / kSpinPoints.length;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < kSpinPoints.length; i++) {
      final start = -pi / 2 + i * seg;
      canvas.drawArc(
          rect, start, seg, true, Paint()..color = kColors[i % kColors.length]);
      canvas.drawArc(
          rect,
          start,
          seg,
          true,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5);
      // Point label, rotated to point out from the centre.
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(start + seg / 2);
      final tp = TextPainter(
        text: TextSpan(
          text: '${kSpinPoints[i]}',
          style: const TextStyle(
              fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(radius * 0.62 - tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Drawn logo art for each More Games app box. Original simple
/// artwork per game, painted inside the glossy rounded box.
class _MoreGameIconPainter extends CustomPainter {
  _MoreGameIconPainter(this.kind);
  final String kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    Paint fill(Color c) => Paint()..color = c;
    switch (kind) {
      case 'snake':
        // Coiled snake body with head, eyes, tongue and an apple.
        final body = Paint()
          ..color = const Color(0xFF14532D)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.17
          ..strokeCap = StrokeCap.round;
        final path = Path()
          ..moveTo(w * 0.22, h * 0.78)
          ..cubicTo(w * 0.70, h * 0.82, w * 0.78, h * 0.60, w * 0.50, h * 0.56)
          ..cubicTo(w * 0.26, h * 0.52, w * 0.28, h * 0.34, w * 0.52, h * 0.32);
        canvas.drawPath(path, body);
        final belly = Paint()
          ..color = const Color(0xFFBBF7A0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.07
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(path, belly);
        canvas.drawCircle(Offset(w * 0.62, h * 0.30), w * 0.17,
            fill(const Color(0xFF1E7A3C)));
        canvas.drawCircle(
            Offset(w * 0.57, h * 0.26), w * 0.045, fill(Colors.white));
        canvas.drawCircle(
            Offset(w * 0.68, h * 0.26), w * 0.045, fill(Colors.white));
        canvas.drawCircle(
            Offset(w * 0.57, h * 0.27), w * 0.022, fill(Colors.black));
        canvas.drawCircle(
            Offset(w * 0.68, h * 0.27), w * 0.022, fill(Colors.black));
        final tongue = Paint()
          ..color = const Color(0xFFFF5C5C)
          ..strokeWidth = w * 0.035
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
            Offset(w * 0.78, h * 0.33), Offset(w * 0.90, h * 0.30), tongue);
        canvas.drawCircle(Offset(w * 0.82, h * 0.76), w * 0.11,
            fill(const Color(0xFFFF5C5C)));
        canvas.drawCircle(Offset(w * 0.78, h * 0.72), w * 0.035,
            fill(Colors.white.withOpacity(0.8)));
        break;
      case 'mahjong':
        // Cream mahjong tile with a pink bloom and green leaves.
        final tile = RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.20, h * 0.12, w * 0.60, h * 0.76),
            Radius.circular(w * 0.12));
        canvas.drawRRect(
            tile.shift(const Offset(0, 4)), fill(const Color(0xFF2E7D5B)));
        canvas.drawRRect(tile, fill(const Color(0xFFFFF8EC)));
        canvas.drawRRect(
            tile,
            Paint()
              ..color = const Color(0xFFE7549B)
              ..style = PaintingStyle.stroke
              ..strokeWidth = w * 0.035);
        final centre = Offset(w * 0.50, h * 0.44);
        for (var i = 0; i < 5; i++) {
          final a = -pi / 2 + i * 2 * pi / 5;
          canvas.drawCircle(
              centre + Offset(cos(a) * w * 0.14, sin(a) * w * 0.14),
              w * 0.11,
              fill(const Color(0xFFFF8FC2)));
        }
        canvas.drawCircle(centre, w * 0.085, fill(const Color(0xFFFFDC3C)));
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(w * 0.38, h * 0.72),
                width: w * 0.26,
                height: h * 0.11),
            fill(const Color(0xFF46D26E)));
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(w * 0.62, h * 0.72),
                width: w * 0.26,
                height: h * 0.11),
            fill(const Color(0xFF2FA84F)));
        break;
      case 'sudoku':
        // White sudoku grid, numbers and a golden star.
        final board = RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.14, w * 0.72, h * 0.72),
            Radius.circular(w * 0.10));
        canvas.drawRRect(board, fill(Colors.white));
        final line = Paint()
          ..color = const Color(0xFF8FA3E8)
          ..strokeWidth = w * 0.022;
        for (var i = 1; i < 3; i++) {
          canvas.drawLine(Offset(w * (0.14 + 0.24 * i), h * 0.14),
              Offset(w * (0.14 + 0.24 * i), h * 0.86), line);
          canvas.drawLine(Offset(w * 0.14, h * (0.14 + 0.24 * i)),
              Offset(w * 0.86, h * (0.14 + 0.24 * i)), line);
        }
        void number(String t, double x, double y, Color c) {
          final tp = TextPainter(
            text: TextSpan(
                text: t,
                style: TextStyle(
                    fontSize: w * 0.20, fontWeight: FontWeight.w900, color: c)),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(x * w - tp.width / 2, y * h - tp.height / 2));
        }

        number('1', 0.26, 0.26, const Color(0xFF1B2566));
        number('2', 0.50, 0.26, const Color(0xFF1B2566));
        number('6', 0.26, 0.74, const Color(0xFF1466D6));
        number('9', 0.74, 0.74, const Color(0xFF1B2566));
        // Golden star in the centre cell.
        final star = Path();
        final c = Offset(w * 0.50, h * 0.50);
        for (var i = 0; i < 10; i++) {
          final r = i.isEven ? w * 0.11 : w * 0.05;
          final a = -pi / 2 + i * pi / 5;
          final pt = c + Offset(cos(a) * r, sin(a) * r);
          i == 0 ? star.moveTo(pt.dx, pt.dy) : star.lineTo(pt.dx, pt.dy);
        }
        star.close();
        canvas.drawPath(star, fill(const Color(0xFFFFAA28)));
        break;
      case 'tea':
        // Teacup with steam curls and a saucer.
        final steam = Paint()
          ..color = Colors.white.withOpacity(0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.045
          ..strokeCap = StrokeCap.round;
        for (final x in [0.38, 0.55]) {
          final p = Path()
            ..moveTo(w * x, h * 0.34)
            ..cubicTo(w * (x - 0.08), h * 0.26, w * (x + 0.08), h * 0.22, w * x,
                h * 0.13);
          canvas.drawPath(p, steam);
        }
        final cup = Path()
          ..moveTo(w * 0.20, h * 0.42)
          ..lineTo(w * 0.72, h * 0.42)
          ..cubicTo(w * 0.70, h * 0.68, w * 0.60, h * 0.78, w * 0.46, h * 0.78)
          ..cubicTo(w * 0.32, h * 0.78, w * 0.22, h * 0.68, w * 0.20, h * 0.42)
          ..close();
        canvas.drawPath(cup, fill(Colors.white));
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(w * 0.46, h * 0.42),
                width: w * 0.52,
                height: h * 0.10),
            fill(const Color(0xFFB5651D)));
        canvas.drawArc(
            Rect.fromCenter(
                center: Offset(w * 0.76, h * 0.56),
                width: w * 0.24,
                height: h * 0.26),
            -pi / 2,
            pi,
            false,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = w * 0.07);
        canvas.drawCircle(Offset(w * 0.46, h * 0.60), w * 0.075,
            fill(const Color(0xFFE7549B)));
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(w * 0.46, h * 0.86),
                width: w * 0.66,
                height: h * 0.09),
            fill(Colors.white.withOpacity(0.85)));
        break;
      case 'reef':
        // Pixel-style fish, bubbles and coral.
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(w * 0.44, h * 0.48),
                width: w * 0.58,
                height: h * 0.36),
            fill(const Color(0xFFFFAA28)));
        final tail = Path()
          ..moveTo(w * 0.68, h * 0.48)
          ..lineTo(w * 0.90, h * 0.30)
          ..lineTo(w * 0.90, h * 0.66)
          ..close();
        canvas.drawPath(tail, fill(const Color(0xFFFF7A59)));
        canvas.drawCircle(
            Offset(w * 0.30, h * 0.44), w * 0.055, fill(Colors.white));
        canvas.drawCircle(
            Offset(w * 0.30, h * 0.44), w * 0.028, fill(Colors.black));
        for (final b in [
          (0.24, 0.22, 0.05),
          (0.36, 0.15, 0.035),
          (0.78, 0.20, 0.045),
        ]) {
          canvas.drawCircle(Offset(w * b.$1, h * b.$2), w * b.$3,
              fill(Colors.white.withOpacity(0.75)));
        }
        final coral = Paint()
          ..color = const Color(0xFFFF5CA8)
          ..strokeWidth = w * 0.07
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
            Offset(w * 0.28, h * 0.90), Offset(w * 0.28, h * 0.72), coral);
        canvas.drawLine(
            Offset(w * 0.28, h * 0.80), Offset(w * 0.16, h * 0.70), coral);
        canvas.drawLine(
            Offset(w * 0.28, h * 0.78), Offset(w * 0.40, h * 0.68), coral);
        canvas.drawLine(
            Offset(w * 0.72, h * 0.90),
            Offset(w * 0.72, h * 0.76),
            Paint()
              ..color = const Color(0xFFAA64FF)
              ..strokeWidth = w * 0.07
              ..strokeCap = StrokeCap.round);
        break;
      case 'bakery':
        // Cupcake with pink frosting, cherry and bubbles.
        final wrapper = Path()
          ..moveTo(w * 0.26, h * 0.54)
          ..lineTo(w * 0.74, h * 0.54)
          ..lineTo(w * 0.66, h * 0.88)
          ..lineTo(w * 0.34, h * 0.88)
          ..close();
        canvas.drawPath(wrapper, fill(const Color(0xFF8A4FFF)));
        final stripe = Paint()
          ..color = Colors.white.withOpacity(0.55)
          ..strokeWidth = w * 0.035
          ..strokeCap = StrokeCap.round;
        for (final x in [0.40, 0.50, 0.60]) {
          canvas.drawLine(Offset(w * x, h * 0.58),
              Offset(w * (x + (x - 0.5) * 0.3), h * 0.84), stripe);
        }
        canvas.drawCircle(Offset(w * 0.34, h * 0.50), w * 0.15,
            fill(const Color(0xFFFF8FC2)));
        canvas.drawCircle(Offset(w * 0.66, h * 0.50), w * 0.15,
            fill(const Color(0xFFFF8FC2)));
        canvas.drawCircle(Offset(w * 0.50, h * 0.38), w * 0.19,
            fill(const Color(0xFFFFB3D9)));
        canvas.drawCircle(Offset(w * 0.50, h * 0.20), w * 0.085,
            fill(const Color(0xFFFF5C5C)));
        canvas.drawCircle(Offset(w * 0.47, h * 0.17), w * 0.028,
            fill(Colors.white.withOpacity(0.85)));
        for (final b in [(0.18, 0.24), (0.84, 0.30), (0.80, 0.14)]) {
          canvas.drawCircle(Offset(w * b.$1, h * b.$2), w * 0.04,
              fill(Colors.white.withOpacity(0.7)));
        }
        break;
      default:
        // Decorative bubbles/stars behind the theme emoji.
        canvas.drawCircle(Offset(w * 0.22, h * 0.24), w * 0.10,
            fill(Colors.white.withOpacity(0.35)));
        canvas.drawCircle(Offset(w * 0.80, h * 0.20), w * 0.07,
            fill(Colors.white.withOpacity(0.45)));
        canvas.drawCircle(Offset(w * 0.78, h * 0.80), w * 0.12,
            fill(Colors.white.withOpacity(0.28)));
        canvas.drawCircle(Offset(w * 0.18, h * 0.82), w * 0.06,
            fill(Colors.white.withOpacity(0.40)));
    }
  }

  @override
  bool shouldRepaint(covariant _MoreGameIconPainter old) => old.kind != kind;
}
