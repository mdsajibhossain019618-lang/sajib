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

enum Screen { home, game, end }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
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
  int _bombs = 1, _shuffles = 1, _undos = 1;
  bool _secondChanceUsed = false;
  DateTime? _gameStart;
  Map<String, Object?>? _snapshot;
  bool _musicOn = true, _soundOn = true;
  final AudioPlayer _music = AudioPlayer();
  final AudioPlayer _sfx = AudioPlayer();

  int get _level => _score ~/ 400 + 1;
  double get _levelProgress => (_score % 400) / 400;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _startMusic();
  }

  @override
  void dispose() {
    _music.dispose();
    _sfx.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _best = prefs.getInt('best') ?? 0;
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
    });
    if (_musicOn) _music.play();
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('best', _best);
    await prefs.setBool('music', _musicOn);
    await prefs.setBool('sound', _soundOn);
  }

  Future<void> _startMusic() async {
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.55);
      if (_musicOn) await _music.play();
    } catch (_) {}
  }

  Future<void> _playSfx(String name) async {
    if (!_soundOn) return;
    try {
      await _sfx.setAsset('assets/audio/$name.wav');
      await _sfx.play();
    } catch (_) {}
  }

  // Progressive difficulty: each level, small easy pieces get rarer and
  // big awkward pieces (long bars, 2x3 / 3x2 blocks, 3x3 square) get
  // more common. Weights are per shape in kShapes order, by level tier.
  static const List<List<int>> _shapeWeightsByLevel = [
    // L1: gentle - mostly 1-4 cells, no 3x3
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 0],
    // L2
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 1],
    // L3
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 2],
    // L4
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 3],
    // L5
    [1, 2, 2, 3, 3, 4, 6, 6, 6, 6, 6, 6, 6, 5, 5, 4],
    // L6+: hardest - big pieces dominate, singles almost gone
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

  // New tray of 3. Harder levels deal bigger pieces, but at least one
  // piece always fits somewhere if any shape can, so a fresh tray never
  // ends the game unfairly.
  List<Piece?> _newTray() {
    final tray = <Piece?>[_randomPiece(), _randomPiece(), _randomPiece()];
    if (!tray.whereType<Piece>().any(_pieceFitsAnywhere)) {
      final fitting = kShapes
          .map((s) => Piece(s, _rng.nextInt(kColors.length)))
          .where(_pieceFitsAnywhere)
          .toList();
      if (fitting.isNotEmpty) {
        // Prefer the largest fitting shape, keeping the pressure on.
        fitting.sort((a, b) => b.cells.length.compareTo(a.cells.length));
        tray[2] = fitting.first;
      }
    }
    return tray;
  }

  void _newGame() {
    setState(() {
      _board = List.generate(n, (_) => List.filled(n, null));
      _score = 0; _combo = 1; _lines = 0; _moves = 0;
      _tray = _newTray(); // level 1 pieces for a fresh game
      _selected = null;
      _bombMode = false;
      _bombs = 1; _shuffles = 1; _undos = 1;
      _secondChanceUsed = false;
      _snapshot = null;
      _screen = Screen.game;
      _gameStart = DateTime.now();
    });
    _playSfx('click');
    Backend.instance.log('game_start');
  }

  bool _canPlace(Piece piece, int row, int col) {
    for (final c in piece.cells) {
      final r = row + c.y, cc = col + c.x;
      if (r < 0 || r >= n || cc < 0 || cc >= n) return false;
      if (_board[r][cc] != null) return false;
    }
    return true;
  }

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

  bool _pieceFitsAnywhere(Piece piece) {
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (_canPlace(piece, r, c)) return true;
      }
    }
    return false;
  }

  void _saveSnapshot() {
    _snapshot = {
      'board': _board.map((row) => List<int?>.from(row)).toList(),
      'tray': List<Piece?>.from(_tray),
      'score': _score, 'combo': _combo, 'lines': _lines, 'moves': _moves,
    };
  }

  void _place(int trayIndex, int row, int col) {
    final piece = _tray[trayIndex];
    if (piece == null || !_canPlace(piece, row, col)) {
      _playSfx('click');
      return;
    }
    _saveSnapshot();
    final oldLevel = _level;
    setState(() {
      for (final c in piece.cells) {
        _board[row + c.y][col + c.x] = piece.color;
      }
      _tray[trayIndex] = null;
      _selected = null;
      _dragIndex = null; _hoverRow = null; _hoverCol = null;
      _moves++;
      _score += piece.cells.length * 10;
      final fullRows = <int>[], fullCols = <int>[];
      for (var r = 0; r < n; r++) {
        if (_board[r].every((v) => v != null)) fullRows.add(r);
      }
      for (var c = 0; c < n; c++) {
        if (List.generate(n, (r) => _board[r][c]).every((v) => v != null)) {
          fullCols.add(c);
        }
      }
      final cleared = fullRows.length + fullCols.length;
      if (cleared > 0) {
        for (final r in fullRows) {
          for (var c = 0; c < n; c++) { _board[r][c] = null; }
        }
        for (final c in fullCols) {
          for (var r = 0; r < n; r++) { _board[r][c] = null; }
        }
        _lines += cleared;
        _score += cleared * 100 * _combo;
        _combo++;
        _playSfx('clear');
      } else {
        _combo = 1;
        _playSfx('place');
      }
      if (_tray.every((p) => p == null)) {
        _tray = _newTray();
      }
      if (_score > _best) _best = _score;
    });
    _savePrefs();
    if (_level > oldLevel) {
      _playSfx('levelup');
      Backend.instance.log('level_up', {'level': _level, 'score': _score});
    }
    _checkGameOver();
  }

  void _checkGameOver() {
    if (_tray.whereType<Piece>().any(_pieceFitsAnywhere)) return;
    if (_bombs > 0 || _shuffles > 0 || _undos > 0) {
      _toast('No moves! Use a power-up');
      return;
    }
    _gameOver();
  }

  void _gameOver() {
    _playSfx('gameover');
    final seconds = _gameStart == null
        ? 0
        : DateTime.now().difference(_gameStart!).inSeconds;
    Backend.instance.log('game_end', {
      'score': _score, 'level': _level, 'lines': _lines,
      'moves': _moves, 'seconds': seconds,
    });
    Ads.instance.showInterstitial(() {
      if (mounted) setState(() => _screen = Screen.end);
    });
  }

  void _useBomb(int row, int col) {
    if (_bombs <= 0) return;
    _saveSnapshot();
    setState(() {
      for (var r = row - 1; r <= row + 1; r++) {
        for (var c = col - 1; c <= col + 1; c++) {
          if (r >= 0 && r < n && c >= 0 && c < n) _board[r][c] = null;
        }
      }
      _bombs--; _bombMode = false; _score += 30;
    });
    _playSfx('bomb');
    _checkGameOver();
  }

  void _useShuffle() {
    if (_shuffles <= 0) { _toast('No shuffles left'); return; }
    setState(() {
      _tray = _newTray();
      _selected = null; _shuffles--;
    });
    _playSfx('click');
    _checkGameOver();
  }

  void _useUndo() {
    final s = _snapshot;
    if (_undos <= 0 || s == null) { _toast('Nothing to undo'); return; }
    setState(() {
      _board = (s['board'] as List).cast<List<int?>>();
      _tray = (s['tray'] as List).cast<Piece?>();
      _score = s['score'] as int;
      _combo = s['combo'] as int;
      _lines = s['lines'] as int;
      _moves = s['moves'] as int;
      _selected = null; _undos--; _snapshot = null;
    });
    _playSfx('click');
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
          _bombs++; _shuffles++;
          _screen = Screen.game;
        });
        _playSfx('levelup');
        _toast('Second chance! Keep popping');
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
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Color(0xFF6B6390))),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: valueColor)),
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
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 4; i++) _glossyCell(kColors[i], 34),
      ]),
      const SizedBox(height: 10),
      const Text('PRISM POP!', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 1)),
      const Text('Drag blocks - Fill a line - Pop it!', style: TextStyle(color: Colors.white70, fontSize: 15)),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
        child: Text('Best Score: $_best', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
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
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _toggleButton(_musicOn ? Icons.music_note : Icons.music_off, 'Music', _toggleMusic),
        const SizedBox(width: 12),
        _toggleButton(_soundOn ? Icons.volume_up : Icons.volume_off, 'Sound', () {
          setState(() => _soundOn = !_soundOn);
          _savePrefs();
          _playSfx('click');
        }),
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

  Widget _powerButton(String label, IconData icon, int count, Color color,
      bool active, VoidCallback onTap) {
    final enabled = count > 0;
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
                      Colors.white.withOpacity(enabled ? 0.20 : 0.08),
                      Colors.white.withOpacity(enabled ? 0.08 : 0.04),
                    ],
            ),
            border: Border.all(
              color: active ? Colors.white : color.withOpacity(enabled ? 0.75 : 0.25),
              width: active ? 2.2 : 1.4,
            ),
            boxShadow: enabled
                ? [BoxShadow(color: color.withOpacity(active ? 0.65 : 0.35), blurRadius: 12, offset: const Offset(0, 4))]
                : const [],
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
                    color: enabled ? const Color(0xFFFFDC3C) : Colors.white38,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF241B57), width: 1.2),
                  ),
                  child: Text('x$count',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF241B57))),
                ),
              ),
            ]),
            const SizedBox(height: 5),
            Text(label,
                style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 0.4,
                  color: Colors.white.withOpacity(enabled ? 1 : 0.45),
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
                    data: i,
                    // Centre the full-size piece under the finger so the
                    // ghost preview lines up with where it will land.
                    dragAnchorStrategy: (draggable, context, position) =>
                        Offset(piece.width * cell / 2, piece.height * cell / 2),
                    feedback: Material(
                      color: Colors.transparent,
                      child: _pieceWidget(piece, cell),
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
          IconButton(onPressed: () => setState(() => _screen = Screen.home), icon: const Icon(Icons.home, color: Colors.white)),
          IconButton(onPressed: _toggleMusic, icon: Icon(_musicOn ? Icons.music_note : Icons.music_off, color: Colors.white)),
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
          _powerButton('Bomb', Icons.bolt, _bombs, const Color(0xFFFF5C5C), _bombMode, () {
            if (_bombs > 0) {
              setState(() { _bombMode = !_bombMode; _selected = null; });
              _toast('Tap the board to blast 3x3');
            } else {
              _toast('No bombs left');
            }
          }),
          _powerButton('Shuffle', Icons.shuffle, _shuffles, const Color(0xFF32AAFF), false, _useShuffle),
          _powerButton('Undo', Icons.undo, _undos, const Color(0xFFAA64FF), false, _useUndo),
        ]),
      ),
      const Spacer(),
      const BannerAdBox(),
      const SizedBox(height: 6),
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
      _toggleButton(Icons.home, 'Home', () => setState(() => _screen = Screen.home)),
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
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFF3B2E7A), Color(0xFF241B57), Color(0xFF171038)],
          ),
        ),
        child: SafeArea(
          child: switch (_screen) {
            Screen.home => _homeScreen(),
            Screen.game => _gameScreen(boardSize),
            Screen.end => _endScreen(),
          },
        ),
      ),
    );
  }
}
