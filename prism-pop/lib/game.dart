// Prism Pop game screens: home -> game -> end.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ads.dart';
import 'backend.dart';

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
  [const Point(0, 0), const Point(1, 0), const Point(2, 0), const Point(0, 1), const Point(1, 1), const Point(2, 1)],
  [const Point(0, 0), const Point(1, 0), const Point(0, 1), const Point(1, 1), const Point(0, 2), const Point(1, 2)],
  [const Point(0, 0), const Point(1, 0), const Point(1, 1), const Point(2, 1)],
  [const Point(1, 0), const Point(2, 0), const Point(0, 1), const Point(1, 1)],
  [const Point(0, 0), const Point(1, 0), const Point(2, 0), const Point(0, 1), const Point(1, 1), const Point(2, 1), const Point(0, 2), const Point(1, 2), const Point(2, 2)],
];

enum Screen { home, game, end, spin }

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

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with SingleTickerProviderStateMixin {
  static const int n = 8;
  final Random _rng = Random();
  final GlobalKey _boardKey = GlobalKey();

  Screen _screen = Screen.home;
  List<List<int?>> _board = List.generate(n, (_) => List.filled(n, null));
  List<Piece?> _tray = [null, null, null];
  int? _selected;
  int? _dragIndex;
  int? _hoverRow;
  int? _hoverCol;
  bool _bombMode = false;
  int _score = 0, _best = 0, _combo = 1, _lines = 0, _moves = 0;
  bool _adBusy = false; // a rewarded ad is loading/showing for a power-up
  int _points = 0; // spin-wheel points balance (persistent)
  Screen _spinReturn = Screen.home;
  double _wheelTurns = 0;
  bool _spinning = false;
  int? _pendingWin; // points to award when the wheel stops
  String? _spinMessage;
  bool _secondChanceUsed = false;
  bool _ending = false; // game-over already triggered; don't fire twice
  DateTime? _gameStart;
  Map<String, Object?>? _snapshot;
  bool _musicOn = true, _soundOn = true;
  // Background music and sound effects are fully separate: separate
  // players, separate toggles, music quieter so SFX stay audible.
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool =
      List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;
  late final AnimationController _bgAnim;
  int _trayGen = 0; // bumped on refill so tray pieces re-drag cleanly
  bool _clearing = false; // line-clear glow animation running
  final Set<int> _clearingCells = {};

  int get _level => _score ~/ 400 + 1;
  double get _levelProgress => (_score % 400) / 400;

  @override
  void initState() {
    super.initState();
    _bgAnim = AnimationController(
        vsync: this, duration: const Duration(seconds: 7))
      ..repeat(reverse: true);
    _loadPrefs();
    _startMusic();
  }

  @override
  void dispose() {
    _bgAnim.dispose();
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
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
    });
    if (_musicOn) _music.play();
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('best', _best);
    await prefs.setInt('points', _points);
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
    if (!_soundOn) return;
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

  // Progressive difficulty: each level, small easy pieces get rarer and
  // big awkward pieces (long bars, 2x3 / 3x2 blocks, 3x3 square) get
  // more common. Weights are per shape in kShapes order, by level tier.
  // The ramp is spread over 10 levels (it used to max out at level 6,
  // which ended most runs at level 5-6); level 10+ is the hardest.
  static const List<List<int>> _shapeWeightsByLevel = [
    // L1: gentle - mostly 1-4 cells, no 3x3
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 0],
    // L2
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 1],
    // L3
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 1],
    // L4
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 2],
    // L5
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 2],
    // L6
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 3],
    // L7
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 3],
    // L8
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 4],
    // L9
    [1, 2, 2, 3, 3, 4, 6, 6, 6, 6, 6, 6, 6, 5, 5, 4],
    // L10+: hardest - big pieces dominate, singles almost gone
    [1, 1, 1, 2, 2, 3, 6, 6, 6, 7, 7, 7, 7, 5, 5, 5],
  ];

  Piece _randomPiece() {
    final tier = min(_level - 1, _shapeWeightsByLevel.length - 1);
    final weights = _shapeWeightsByLevel[tier];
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

  void _newGame() {
    setState(() {
      _board = List.generate(n, (_) => List.filled(n, null));
      _score = 0; _combo = 1; _lines = 0; _moves = 0;
      _tray = _newTray(); // level 1 pieces for a fresh game
      _trayGen++;
      _clearing = false;
      _clearingCells.clear();
      _selected = null;
      _bombMode = false;
      _adBusy = false;
      _secondChanceUsed = false;
      _ending = false;
      _snapshot = null;
      _screen = Screen.game;
      _gameStart = DateTime.now();
    });
    _playSfx('click');
    Backend.instance.log('game_start');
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
        if (d < bestDist) { bestDist = d; best = Point(c, r); }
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
      'score': _score, 'combo': _combo, 'lines': _lines, 'moves': _moves,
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
      _dragIndex = null; _hoverRow = null; _hoverCol = null;
      _moves++;
      _score += piece.cells.length * 10;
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
        _combo = 1;
        if (_tray.every((p) => p == null)) {
          _tray = _newTray();
          _trayGen++;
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
        _score += cleared * 100 * _combo;
        _combo++;
        if (_tray.every((p) => p == null)) {
          _tray = _newTray();
          _trayGen++;
        }
        if (_score > _best) _best = _score;
      });
      _playSfx('clear'); // vanish sound
      _afterMove(oldLevel);
    });
  }

  void _afterMove(int oldLevel) {
    _savePrefs();
    if (_level > oldLevel) {
      _playSfx('levelup');
      Backend.instance.log('level_up', {'level': _level, 'score': _score});
    }
    // Interstitial ad every 10 levels (reaching level 10, 20, 30...),
    // then continue the same game. No interstitial at game over.
    if (crossedInterstitialLevel(oldLevel, _level) &&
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
        _trayGen++;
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
    Backend.instance.log('game_end', {
      'score': _score, 'level': _level, 'lines': _lines,
      'moves': _moves, 'seconds': seconds,
    });
    // Straight to the end screen: interstitials now show every 10
    // levels during play, not at game over. Second Chance (rewarded)
    // is still offered on the end screen.
    if (mounted) setState(() => _screen = Screen.end);
  }

  // Every power-up use requires watching one rewarded ad. There are no
  // free counts: [apply] runs only after the reward is earned and the
  // ad closes; if no ad is ready or it is skipped, nothing is applied.
  void _powerUpWithAd(String name, VoidCallback apply) {
    if (_adBusy || _clearing || _screen != Screen.game) return;
    _adBusy = true;
    Ads.instance.showRewarded(
      onReward: () {
        _adBusy = false;
        if (mounted) apply();
      },
      onUnavailable: () {
        _adBusy = false;
        if (mounted) _toast('Ad not ready yet — $name not used');
      },
    );
  }

  void _tapBomb() {
    if (_bombMode) {
      // Already paid for with an ad; tapping again just cancels aiming.
      setState(() => _bombMode = false);
      return;
    }
    _powerUpWithAd('Bomb', () {
      setState(() { _bombMode = true; _selected = null; });
      _toast('Tap the board to blast 3x3');
    });
  }

  void _useBomb(int row, int col) {
    if (!_bombMode) return; // bomb mode is only entered after the ad
    _saveSnapshot();
    setState(() {
      for (var r = row - 1; r <= row + 1; r++) {
        for (var c = col - 1; c <= col + 1; c++) {
          if (r >= 0 && r < n && c >= 0 && c < n) _board[r][c] = null;
        }
      }
      _bombMode = false; _score += 30;
    });
    _playSfx('bomb');
    _checkGameOver();
  }

  void _useShuffle() {
    _powerUpWithAd('Shuffle', () {
      setState(() {
        _tray = _newTray();
        _trayGen++;
        _selected = null;
      });
      _playSfx('click');
      _checkGameOver();
    });
  }

  void _useUndo() {
    if (_clearing) return;
    if (_snapshot == null) { _toast('Nothing to undo'); return; }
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
        _selected = null; _snapshot = null;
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
    _adBusy = true;
    Ads.instance.showRewarded(
      onReward: () {
        _adBusy = false;
        if (!mounted) return;
        final index = pickSpinIndex(_rng);
        setState(() {
          _spinning = true;
          _pendingWin = kSpinPoints[index];
          _spinMessage = null;
          _wheelTurns = spinTargetTurns(_wheelTurns, index);
        });
        _playSfx('click');
      },
      onUnavailable: () {
        _adBusy = false;
        if (mounted) _toast('Ad not ready yet — try again in a moment');
      },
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
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() {
          for (var r = n - 2; r < n; r++) {
            for (var c = 0; c < n; c++) { _board[r][c] = null; }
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
      onUnavailable: () {
        if (mounted) _toast('Ad not ready yet, try again in a moment');
      },
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Widget _glossyCell(Color color, double size) {
    return Container(
      width: size, height: size,
      margin: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [
            Color.lerp(color, Colors.white, 0.35)!,
            color,
            Color.lerp(color, Colors.black, 0.22)!,
          ],
        ),
        boxShadow: [BoxShadow(color: color.withOpacity(0.45), blurRadius: 4, offset: const Offset(0, 2))],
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
            left: c.x * cell, top: c.y * cell,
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
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Colors.white, Color(0xFFE7E2FF)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.7)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Column(children: [
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Color(0xFF6B6390))),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (child, anim) =>
                ScaleTransition(scale: anim, child: child),
            child: Text(value,
                key: ValueKey(value),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: valueColor)),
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
    if (_musicOn) { _music.play(); } else { _music.pause(); }
    _savePrefs();
  }

  Widget _homeScreen() {
    return Column(children: [
      const Spacer(),
      // Premium logo mark: glossy 2x2 prism blocks with a star.
      AnimatedBuilder(
        animation: _bgAnim,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, -6 * _bgAnim.value),
          child: child,
        ),
        child: Stack(alignment: Alignment.center, children: [
          Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              _glossyCell(kColors[0], 40), _glossyCell(kColors[1], 40),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              _glossyCell(kColors[4], 40), _glossyCell(kColors[3], 40),
            ]),
          ]),
          const Icon(Icons.star, size: 34, color: Colors.white),
        ]),
      ),
      const SizedBox(height: 12),
      ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          colors: [Color(0xFFFF5C5C), Color(0xFFFFAA28), Color(0xFFFFDC3C), Color(0xFF46D26E), Color(0xFF32AAFF), Color(0xFFAA64FF)],
        ).createShader(bounds),
        child: const Text('PRISM POP!',
            style: TextStyle(fontSize: 46, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 1)),
      ),
      const Text('Drag blocks - Fill a line - Pop it!', style: TextStyle(color: Colors.white70, fontSize: 15)),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
        child: Text('Best Score: $_best   ⭐ $_points pts', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 26),
      ElevatedButton(
        onPressed: _newGame,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF46D26E),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          elevation: 8,
        ),
        child: const Text('PLAY', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 14),
      ElevatedButton.icon(
        onPressed: _openSpin,
        icon: const Icon(Icons.casino),
        label: const Text('Spin & Win Points', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFFFAA28),
          foregroundColor: const Color(0xFF241B57),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          elevation: 8,
        ),
      ),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _toggleButton(_musicOn ? Icons.music_note : Icons.music_off, 'Music', _toggleMusic),
        const SizedBox(width: 12),
        _toggleButton(_soundOn ? Icons.volume_up : Icons.volume_off, 'Sound', _toggleSound),
      ]),
      const Spacer(),
      const BannerAdBox(),
      const SizedBox(height: 8),
    ]);
  }

  bool _isGhostCell(int r, int c) {
    if (_dragIndex == null || _hoverRow == null || _hoverCol == null) return false;
    final piece = _tray[_dragIndex!];
    if (piece == null) return false;
    return piece.cells.any((cell) => _hoverRow! + cell.y == r && _hoverCol! + cell.x == c);
  }

  bool _ghostValid() {
    if (_dragIndex == null || _hoverRow == null || _hoverCol == null) return false;
    final piece = _tray[_dragIndex!];
    return piece != null && _canPlace(piece, _hoverRow!, _hoverCol!);
  }

  // Power-up button: each use costs one rewarded ad (AD badge).
  Widget _powerButton(String label, IconData icon, Color color,
      bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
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
            boxShadow: [BoxShadow(color: color.withOpacity(active ? 0.65 : 0.35), blurRadius: 12, offset: const Offset(0, 4))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [
                      Color.lerp(color, Colors.white, 0.45)!,
                      color,
                      Color.lerp(color, Colors.black, 0.2)!,
                    ],
                  ),
                  boxShadow: [BoxShadow(color: color.withOpacity(0.6), blurRadius: 8, offset: const Offset(0, 3))],
                ),
                child: Icon(icon, size: 19, color: Colors.white),
              ),
              Positioned(
                right: -9, top: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFDC3C),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF241B57), width: 1.2),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.play_arrow, size: 10, color: Color(0xFF241B57)),
                    Text('AD',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF241B57))),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 5),
            Text(label,
                style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 0.4,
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
    final accent = piece == null ? const Color(0xFF46D26E) : kColors[piece.color];
    final boxW = boardSize / 3 - 12;
    // Fit every shape inside its box, including 4-wide and 3x3 pieces.
    final trayCell = piece == null
        ? cell * 0.62
        : min(cell * 0.62, min((boxW - 14) / piece.width, 74 / piece.height));
    return GestureDetector(
      onTap: () {
        if (piece != null) {
          setState(() {
            _selected = selected ? null : i;
            _bombMode = false;
          });
          _playSfx('click');
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 96,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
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
                      border: Border.all(color: const Color(0xFF46D26E), width: 2),
                    ),
                    child: const Icon(Icons.check, size: 24, color: Color(0xFF46D26E)),
                  )
                : Draggable<int>(
                    // Fresh key per tray generation: a refilled piece is a
                    // brand-new draggable, so it can always be dragged
                    // again (no stale drag state from the previous piece).
                    key: ValueKey('tray-$i-$_trayGen'),
                    data: i,
                    onDragStarted: () => setState(() {
                      _dragIndex = i;
                      _selected = i;
                      _bombMode = false;
                    }),
                    onDraggableCanceled: (_, __) => setState(() {
                      _dragIndex = null; _hoverRow = null; _hoverCol = null;
                    }),
                    // Centre the full-size piece under the finger so the
                    // ghost preview lines up with where it will land.
                    dragAnchorStrategy: (draggable, context, position) =>
                        Offset(piece.width * cell / 2, piece.height * cell / 2),
                    feedback: Material(
                      color: Colors.transparent,
                      child: Transform.scale(
                        scale: 1.06,
                        child: _pieceWidget(piece, cell),
                      ),
                    ),
                    childWhenDragging: Opacity(
                        opacity: 0.30, child: _pieceWidget(piece, trayCell)),
                    onDragEnd: (_) => setState(() {
                      _dragIndex = null; _hoverRow = null; _hoverCol = null;
                    }),
                    child: _pieceWidget(piece, trayCell),
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _gameScreen(double boardSize) {
    final cell = boardSize / n;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Row(children: [
          const Text('PRISM POP!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
          const Spacer(),
          IconButton(onPressed: _openSpin, icon: const Icon(Icons.casino, color: Color(0xFFFFDC3C))),
          IconButton(onPressed: () => setState(() => _screen = Screen.home), icon: const Icon(Icons.home, color: Colors.white)),
          IconButton(onPressed: _toggleMusic, icon: Icon(_musicOn ? Icons.music_note : Icons.music_off, color: Colors.white)),
          IconButton(onPressed: _toggleSound, icon: Icon(_soundOn ? Icons.volume_up : Icons.volume_off, color: Colors.white)),
          IconButton(onPressed: _newGame, icon: const Icon(Icons.refresh, color: Colors.white)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(children: [
          _statCard('SCORE', '$_score', const Color(0xFFFF5C5C)),
          _statCard('BEST', '$_best', const Color(0xFF241B57)),
          _statCard('COMBO', 'x$_combo', const Color(0xFFFFAA28)),
          _statCard('LEVEL', '$_level', const Color(0xFF32AAFF)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: _levelProgress, minHeight: 8,
            backgroundColor: Colors.white24,
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF46D26E)),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Container(
        width: boardSize + 12, height: boardSize + 12,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(colors: [
            Color(0xFFFF5C5C), Color(0xFFFFAA28), Color(0xFFFFDC3C),
            Color(0xFF46D26E), Color(0xFF32AAFF), Color(0xFFAA64FF),
          ]),
        ),
        child: Container(
          decoration: BoxDecoration(color: const Color(0xFF342A6E), borderRadius: BorderRadius.circular(18)),
          child: DragTarget<int>(
            onMove: (details) {
              final targetBox = _boardKey.currentContext?.findRenderObject() as RenderBox?;
              final piece = _tray[details.data];
              if (targetBox == null || piece == null) return;
              final snapped = _snap(piece, targetBox.globalToLocal(details.offset), cell);
              if (_dragIndex != details.data || _hoverRow != snapped.y || _hoverCol != snapped.x) {
                setState(() {
                  _dragIndex = details.data;
                  _hoverRow = snapped.y;
                  _hoverCol = snapped.x;
                });
              }
            },
            onLeave: (_) => setState(() {
              _dragIndex = null; _hoverRow = null; _hoverCol = null;
            }),
            onAcceptWithDetails: (details) {
              final targetBox = _boardKey.currentContext?.findRenderObject() as RenderBox?;
              final piece = _tray[details.data];
              setState(() {
                _dragIndex = null; _hoverRow = null; _hoverCol = null;
              });
              if (targetBox == null || piece == null) return;
              final snapped = _snap(piece, targetBox.globalToLocal(details.offset), cell);
              _place(details.data, snapped.y, snapped.x);
            },
            builder: (context, candidate, rejected) {
              // Gold glow on lines this placement would complete.
              final hoverPiece =
                  _dragIndex == null ? null : _tray[_dragIndex!];
              final glow = (hoverPiece != null &&
                      _hoverRow != null &&
                      _ghostValid())
                  ? _wouldClear(hoverPiece, _hoverRow!, _hoverCol!)
                  : (rows: <int>{}, cols: <int>{});
              return SizedBox(
                key: _boardKey, width: boardSize, height: boardSize,
                child: GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: n),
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
                                decoration: BoxDecoration(color: const Color(0xFF453A85), borderRadius: BorderRadius.circular(8)),
                              )
                            : _glossyCell(kColors[value], cell - 3),
                        if (glow.rows.contains(r) || glow.cols.contains(c))
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            margin: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFDC3C).withOpacity(0.45),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFFFFDC3C), width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFFFDC3C)
                                      .withOpacity(0.8),
                                  blurRadius: 10,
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
                              border: Border.all(color: Colors.white, width: 2.5),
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
                        if (_isGhostCell(r, c))
                          Container(
                            margin: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: (_ghostValid()
                                      ? const Color(0xFF46D26E)
                                      : const Color(0xFFFF5C5C))
                                  .withOpacity(0.55),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                      ]),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          for (var i = 0; i < 3; i++) Expanded(child: _trayBox(i, boardSize, cell)),
        ]),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          _powerButton('Bomb', Icons.bolt, const Color(0xFFFF5C5C), _bombMode, _tapBomb),
          _powerButton('Shuffle', Icons.shuffle, const Color(0xFF32AAFF), false, _useShuffle),
          _powerButton('Undo', Icons.undo, const Color(0xFFAA64FF), false, _useUndo),
        ]),
      ),
      const Spacer(),
      const BannerAdBox(),
      const SizedBox(height: 6),
    ]);
  }

  Widget _spinScreen() {
    final size = min(MediaQuery.of(context).size.width - 64, 320.0);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Row(children: [
          IconButton(
            onPressed: _spinning
                ? null
                : () => setState(() => _screen = _spinReturn),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
          const Text('SPIN & WIN', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(color: const Color(0xFFFFDC3C), borderRadius: BorderRadius.circular(18)),
            child: Text('⭐ $_points pts', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF241B57))),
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
            width: size, height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 6),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 24, offset: const Offset(0, 10))],
            ),
            child: CustomPaint(painter: _WheelPainter()),
          ),
        ),
        const Positioned(
          top: -14,
          child: Icon(Icons.arrow_drop_down, size: 52, color: Color(0xFFFFDC3C)),
        ),
        Positioned(
          top: size / 2 - 30,
          child: Container(
            width: 60, height: 60,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: const Icon(Icons.star, size: 34, color: Color(0xFFFFAA28)),
          ),
        ),
      ]),
      const SizedBox(height: 26),
      SizedBox(
        height: 30,
        child: Text(
          _spinning ? 'Spinning…' : (_spinMessage ?? 'Watch an ad, spin, win points!'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          elevation: 8,
        ),
      ),
      const Spacer(),
      const BannerAdBox(),
      const SizedBox(height: 8),
    ]);
  }

  Widget _endRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF6B6390))),
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF241B57))),
      ]),
    );
  }

  Widget _endScreen() {
    final stars = _score >= 2000 ? 3 : (_score >= 800 ? 2 : 1);
    return Column(children: [
      const Spacer(),
      const Icon(Icons.emoji_events, size: 76, color: Color(0xFFFFDC3C)),
      Text('★' * stars + '☆' * (3 - stars), style: const TextStyle(fontSize: 44, color: Color(0xFFFFDC3C))),
      const Text('Game Over!', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900, color: Colors.white)),
      const SizedBox(height: 14),
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          _endRow('Score', '$_score'),
          _endRow('Best', '$_best'),
          _endRow('Level', '$_level'),
          _endRow('Lines popped', '$_lines'),
          _endRow('Moves', '$_moves'),
        ]),
      ),
      const SizedBox(height: 20),
      if (!_secondChanceUsed)
        ElevatedButton.icon(
          onPressed: _secondChance,
          icon: const Icon(Icons.play_circle_fill),
          label: const Text('Watch ad: Second Chance'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFFF5CA8),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          ),
        ),
      const SizedBox(height: 12),
      ElevatedButton(
        onPressed: _newGame,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF46D26E),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        ),
        child: const Text('Play Again', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _toggleButton(Icons.casino, 'Spin & Win', _openSpin),
        const SizedBox(width: 12),
        _toggleButton(Icons.home, 'Home', () => setState(() => _screen = Screen.home)),
      ]),
      const Spacer(),
      const BannerAdBox(),
      const SizedBox(height: 8),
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
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFF4A2E8A), Color(0xFF241B57), Color(0xFF120B33)],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: _bgAnim,
          builder: (context, _) {
            final t = _bgAnim.value;
            final w = MediaQuery.of(context).size.width;
            final h = MediaQuery.of(context).size.height;
            Widget orb(double x, double y, double size, Color color) =>
                Positioned(
                  left: x * w, top: y * h,
                  child: Container(
                    width: size, height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        color.withOpacity(0.35), Colors.transparent,
                      ]),
                    ),
                  ),
                );
            Widget block(double x, double y, double size, int color, double phase) =>
                Positioned(
                  left: x * w,
                  top: y * h + 14 * sin((t + phase) * 2 * pi),
                  child: Transform.rotate(
                    angle: 0.25 * sin((t + phase) * 2 * pi),
                    child: Opacity(
                        opacity: 0.35, child: _glossyCell(kColors[color], size)),
                  ),
                );
            return Stack(children: [
              orb(-0.25 + 0.08 * t, -0.08, 340, const Color(0xFFAA64FF)),
              orb(0.65 - 0.06 * t, 0.55, 380, const Color(0xFF32AAFF)),
              orb(0.15, 0.78 - 0.05 * t, 300, const Color(0xFFFF5CA8)),
              block(0.06, 0.10, 30, 0, 0.0),
              block(0.86, 0.16, 24, 2, 0.3),
              block(0.78, 0.72, 34, 3, 0.55),
              block(0.10, 0.82, 22, 4, 0.8),
              block(0.90, 0.45, 18, 5, 0.15),
              block(0.03, 0.48, 18, 6, 0.65),
            ]);
          },
        ),
        SafeArea(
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
                Screen.home => _homeScreen(),
                Screen.game => _gameScreen(boardSize),
                Screen.end => _endScreen(),
                Screen.spin => _spinScreen(),
              },
            ),
          ),
        ),
      ]),
    );
  }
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
      canvas.drawArc(rect, start, seg, true,
          Paint()..color = kColors[i % kColors.length]);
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
