// Pixel Reef UI: splash, home, how-to-play, more-games, conveyor
// shooter board, win/lose end screens. Navy / cyan / coral deep-sea
// theme, glossy murky pixels, staggered entrance, glow, bubbles.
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
import 'reef.dart';

const _navy = Color(0xFF041E3A);
const _deepSea = Color(0xFF07345E);
const _cyan = Color(0xFF22C8E8);
const _coral = Color(0xFFFF7A59);
const _gold = Color(0xFFFFC440);
const _foam = Color(0xFFE8FBFF);

/// Murky cover colours (shooter colours), glossy and distinct.
const _murky = <Color>[
  Color(0xFFFF6B57), // coral red
  Color(0xFF22C8E8), // cyan
  Color(0xFFFFC93C), // sunny yellow
  Color(0xFF9B6BFF), // violet
  Color(0xFF2ED68A), // mint
  Color(0xFFFF6FAE), // pink
];
const _murkyNames = ['Coral', 'Cyan', 'Sunny', 'Violet', 'Mint', 'Pink'];

/// Revealed reef-picture palette (Pic indices from reef.dart).
const _picture = <Color>[
  Color(0xFF0B4A7A), // deep water
  Color(0xFF1280B8), // mid water
  Color(0xFF4FC8E8), // light water
  Color(0xFFF0D6A0), // sand
  Color(0xFFFF6B8A), // coral pink
  Color(0xFFFF7A59), // coral orange
  Color(0xFF20BE82), // seaweed
  Color(0xFFFFC940), // fish yellow
  Color(0xFF1FA8C9), // fish teal
  Color(0xFFE8FBFF), // bubble / belly
  Color(0xFFAA64FF), // purple
  Color(0xFFFF5C5C), // star red
  Color(0xFF178A5C), // turtle green
  Color(0xFFFFE8C8), // shell cream
  Color(0xFF082038), // ink (eyes)
];

const _sceneNames = [
  'Tropical Fish',
  'Sea Turtle',
  'Starfish',
  'Seahorse',
  'Jellyfish',
  'Whale',
];

enum _Screen { splash, home, howTo, moreGames, playing }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  bool _musicOn = true;
  bool _soundOn = true;
  bool _inForeground = true;
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  int _selectedLevel = 1;
  int _bestScore = 0;
  int _bestLevel = 1;

  // --- current game ---
  Board? _board;
  List<int> _queue = [];
  int _level = 1;
  int _score = 0;
  int _combo = 0;
  DateTime? _lastClearAt;
  int _hearts = 3;
  int _secondsLeft = 0;
  int _totalSeconds = 1;
  bool _rainbow = false;
  Set<int> _hintCells = {};
  Set<int> _clearing = {};
  Set<int> _shakeCells = {};
  Offset? _fireTarget; // in cell coordinates, for the projectile
  int _fireSeq = 0;
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  Timer? _timer;
  final List<({int id, String text, double x, double y})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _shakeAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 320));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);
  late final AnimationController _beltAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat();
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));

  int? get _front => _queue.isEmpty ? null : _queue.first;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.instance.foregroundMessage.addListener(_onPush);
    _loadPrefs();
    Future.delayed(const Duration(milliseconds: 1900), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
      }
    });
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    if (msg == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(pushToastText(
          title: msg.notification?.title,
          body: msg.notification?.body,
          data: msg.data)),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Background/inactive: music AND sfx stop. Resume music only if
    // the music toggle is on. Timer pauses too (fair play).
    if (state == AppLifecycleState.resumed) {
      _inForeground = true;
      if (_musicOn) _music.play();
    } else {
      _inForeground = false;
      _music.pause();
      for (final p in _sfxPool) {
        p.pause();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _timer?.cancel();
    _boardAnim.dispose();
    _shakeAnim.dispose();
    _pulseAnim.dispose();
    _beltAnim.dispose();
    _confettiAnim.dispose();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    if (!mounted) return;
    setState(() {
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
      _bestScore = prefs.getInt('best_score') ?? 0;
      _bestLevel = prefs.getInt('best_level') ?? 1;
      _selectedLevel = _bestLevel;
    });
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _bestLevel});
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setBool('music', _musicOn);
    await prefs.setBool('sound', _soundOn);
    await prefs.setInt('best_score', _bestScore);
    await prefs.setInt('best_level', _bestLevel);
  }

  void _playSfx(String name) {
    if (!_soundOn || !_inForeground) return;
    final player = _sfxPool[_sfxNext++ % _sfxPool.length];
    () async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.setVolume(0.95);
        await player.play();
      } catch (_) {}
    }();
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

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        p.pause();
      }
    } else {
      _playSfx('click');
    }
    _savePrefs();
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    final board = buildBoard(level);
    _timer?.cancel();
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _board = board;
      _queue = List.of(board.queue);
      _score = 0;
      _combo = 0;
      _lastClearAt = null;
      _hearts = 3;
      _secondsLeft = board.seconds;
      _totalSeconds = board.seconds;
      _rainbow = false;
      _hintCells = {};
      _clearing = {};
      _shakeCells = {};
      _fireTarget = null;
      _ended = false;
      _won = false;
      _loseReason = '';
      _secondChanceUsed = false;
      _popups.clear();
    });
    _boardAnim.forward(from: 0);
    _playSfx('levelup');
    Backend.instance.log('game_start', {'level': level});
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _ended || !_inForeground || _adBusy) return;
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 5 && _secondsLeft > 0) _playSfx('click');
      if (_secondsLeft <= 0) _lose('Time up! The water went murky again.');
    });
  }

  void _lose(String reason) {
    if (_ended) return;
    setState(() {
      _ended = true;
      _won = false;
      _loseReason = reason;
    });
    _playSfx('lose');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
  }

  void _win() {
    final bonus = _secondsLeft * 10 + _hearts * 250;
    setState(() {
      _score += bonus;
      _ended = true;
      _won = true;
    });
    if (_score > _bestScore) _bestScore = _score;
    if (_level + 1 > _bestLevel) _bestLevel = _level + 1;
    _savePrefs();
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _bestLevel});
    _confettiAnim.forward(from: 0);
    _playSfx('win');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'win'});
    Backend.instance.log('level_up', {'level': _level + 1});
  }

  void _nextLevel() {
    _playSfx('click');
    final next = _level + 1;
    // Interstitial every 10 levels (after clearing 10, 20, 30...).
    if (_level % 10 == 0) {
      setState(() => _adBusy = true);
      Ads.instance.showInterstitial(() {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  void _onCellTap(int index) {
    final board = _board;
    if (board == null || _ended || _adBusy || _clearing.isNotEmpty) return;
    final cell = board.cells[index];
    if (cell.cleared) return;
    final front = _front;
    if (front == null) return;
    final group =
        floodGroup(board.cells, board.spec.cols, board.spec.rows, index);
    if (group.isEmpty) return;
    if (_rainbow || cell.murky == front) {
      _fire(group);
    } else {
      // Wrong colour for the front shooter: shake, lose a heart.
      setState(() {
        _combo = 0;
        _hearts--;
        _shakeCells = group.toSet();
      });
      _shakeAnim.forward(from: 0);
      _playSfx('wrong');
      if (_hearts <= 0) {
        _lose('Out of hearts! Wrong-colour shots cost a heart.');
      } else {
        _toast(
            'Wrong colour! The ${_murkyNames[front]} shooter needs ${_murkyNames[front]} pixels. ❤️-1');
      }
    }
  }

  void _fire(List<int> group) {
    final board = _board!;
    final cols = board.spec.cols;
    final cx =
        group.map((i) => i % cols).reduce((a, b) => a + b) / group.length;
    final cy =
        group.map((i) => i ~/ cols).reduce((a, b) => a + b) / group.length;
    setState(() {
      _clearing = group.toSet();
      _hintCells = {};
      _fireTarget = Offset(cx + 0.5, cy + 0.5);
      _fireSeq++;
    });
    _playSfx('shoot');
    // Score and combo land AFTER the clear animation, with a popup.
    Future.delayed(const Duration(milliseconds: 460), () {
      if (!mounted || _ended) return;
      final now = DateTime.now();
      final sinceLast = _lastClearAt == null
          ? 99.0
          : now.difference(_lastClearAt!).inMilliseconds / 1000.0;
      final combo = _combo == 0 ? 1 : nextCombo(_combo, sinceLast);
      _lastClearAt = now;
      final gained = comboScore(group.length, combo);
      setState(() {
        for (final i in group) {
          board.cells[i].cleared = true;
        }
        if (_queue.isNotEmpty) _queue.removeAt(0);
        _rainbow = false;
        _clearing = {};
        _fireTarget = null;
        _combo = combo;
        _score += gained;
        _popups.add((
          id: _popupSeq++,
          text: combo > 1 ? '+$gained  COMBO x$combo' : '+$gained',
          x: cx,
          y: cy,
        ));
      });
      _playSfx('match');
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) {
          setState(() => _popups.removeWhere((p) => p.id < _popupSeq - 2));
        }
      });
      if (board.remaining <= 0) _win();
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 1600),
      behavior: SnackBarBehavior.floating,
      backgroundColor: _deepSea,
    ));
  }

  /// Rewarded TEST ad power-ups: hint / rainbow / recolor / +30s.
  void _powerUp(String kind) {
    final board = _board;
    if (board == null || _ended || _adBusy || _clearing.isNotEmpty) return;
    if (kind == 'rainbow' && _rainbow) {
      _toast('Rainbow shooter already loaded!');
      return;
    }
    if (kind == 'recolor' &&
        (_front == null || recolorTarget(board.cells, _front!) < 0)) {
      _toast('Only one colour left — nothing to recolor.');
      return;
    }
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('powerup', {'kind': kind, 'level': _level});
        switch (kind) {
          case 'hint':
            final groups =
                allGroups(board.cells, board.spec.cols, board.spec.rows)
                    .where((g) => _rainbow || g.$1 == _front)
                    .toList()
                  ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
            if (groups.isEmpty) {
              _toast('No group for this shooter.');
            } else {
              setState(() => _hintCells = groups.first.$2.toSet());
              _playSfx('hint');
              _toast('Tap the glowing group!');
            }
          case 'rainbow':
            setState(() => _rainbow = true);
            _playSfx('rainbow');
            _toast('Rainbow shooter! Tap ANY colour group.');
          case 'recolor':
            final front = _front!;
            final target = recolorTarget(board.cells, front);
            setState(() {
              for (final c in board.cells) {
                if (!c.cleared && c.murky == target) c.murky = front;
              }
              // Rebuild the belt from the groups now on the board,
              // keeping the front shooter first (still playable).
              _queue = queueFromGroups(
                  allGroups(board.cells, board.spec.cols, board.spec.rows),
                  Random(),
                  frontFirst: front);
              _hintCells = {};
            });
            _boardAnim.forward(from: 0);
            _playSfx('shuffle');
            _toast(
                'Recolored! All ${_murkyNames[target]} pixels are now ${_murkyNames[front]}.');
          case 'time':
            setState(() {
              _secondsLeft += 30;
              _totalSeconds += 30;
            });
            _playSfx('hint');
            _toast('+30 seconds!');
        }
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad not ready — check internet and try again.');
      },
    );
  }

  void _secondChance() {
    if (_secondChanceUsed || _adBusy) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() {
          _adBusy = false;
          _secondChanceUsed = true;
          _ended = false;
          _hearts = max(_hearts, 2);
          _secondsLeft += 45;
          _totalSeconds += 45;
        });
        _playSfx('levelup');
        _toast('Second chance! +45s, hearts restored.');
        Backend.instance.log('second_chance', {'level': _level});
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad not ready — check internet and try again.');
      },
    );
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const _SeaBackground(),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: switch (_screen) {
                    _Screen.splash => _splash(),
                    _Screen.home => _home(),
                    _Screen.howTo => _howTo(),
                    _Screen.moreGames => _moreGames(),
                    _Screen.playing => _gameScreen(),
                  },
                ),
                // Fixed banner: reserved space, never blocks play.
                const BannerAdBox(),
              ],
            ),
          ),
          if (_adBusy)
            Container(
              color: Colors.black54,
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: _gold),
                    SizedBox(height: 14),
                    Text('Loading TEST ad…',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _logo(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: [
          BoxShadow(
              color: _cyan.withOpacity(0.45),
              blurRadius: 34,
              spreadRadius: 2,
              offset: const Offset(0, 12)),
          BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 18,
              offset: const Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset('assets/logo.png', fit: BoxFit.cover),
      ),
    );
  }

  Widget _title(double fontSize) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [Color(0xFFDFF9FF), _cyan, _gold, _coral],
      ).createShader(r),
      child: Text(
        'Pixel Reef',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          letterSpacing: 0.5,
          shadows: const [Shadow(color: Colors.black45, blurRadius: 8)],
        ),
      ),
    );
  }

  Widget _splash() {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Opacity(
          opacity: v.clamp(0, 1),
          child: Transform.scale(scale: 0.7 + 0.3 * v, child: child),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _logo(190),
            const SizedBox(height: 26),
            _title(42),
            const SizedBox(height: 8),
            const Text('Clear the murk, reveal the reef 🐠',
                style: TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 30),
            const SizedBox(
              width: 130,
              child: LinearProgressIndicator(
                color: _cyan,
                backgroundColor: Colors.white24,
                minHeight: 6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _glossyButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    List<Color> colors = const [_coral, Color(0xFFE7546B)],
    double fontSize = 20,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.5),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.55),
                blurRadius: 22,
                offset: const Offset(0, 9)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: fontSize + 6),
            const SizedBox(width: 10),
            Text(label,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4)),
          ],
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.3)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: _gold, size: 18),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _togglePill(IconData onIcon, IconData offIcon, String label, bool on,
      VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: on
                  ? const [Color(0xFF1293B8), _deepSea]
                  : const [Color(0xFF546E7A), Color(0xFF37474F)]),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withOpacity(0.4)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 10,
                offset: const Offset(0, 4))
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? onIcon : offIcon, color: Colors.white, size: 20),
          const SizedBox(width: 7),
          Text('$label ${on ? 'ON' : 'OFF'}',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }

  Widget _home() {
    final spec = specForLevel(_selectedLevel);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutBack,
            builder: (_, v, child) =>
                Transform.scale(scale: 0.8 + 0.2 * v.clamp(0, 1), child: child),
            child: _logo(158),
          ),
          const SizedBox(height: 16),
          _title(40),
          const SizedBox(height: 6),
          const Text(
              'Match the shooter colour • clear groups • reveal the reef 🐠',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 14.5)),
          const SizedBox(height: 16),
          Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                _chip(Icons.emoji_events, 'Best $_bestScore'),
                _chip(Icons.flag, 'Level $_bestLevel'),
              ]),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withOpacity(0.3)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _stepBtn(Icons.remove, () {
                if (_selectedLevel > 1) {
                  setState(() => _selectedLevel--);
                  _playSfx('click');
                }
              }),
              SizedBox(
                width: 118,
                child: Text('LEVEL $_selectedLevel',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900)),
              ),
              _stepBtn(Icons.add, () {
                setState(() => _selectedLevel++);
                _playSfx('click');
              }),
            ]),
          ),
          const SizedBox(height: 8),
          Text(
            '${_sceneNames[spec.scene]} picture • ${spec.cols}×${spec.rows} pixels • '
            '${spec.colors} colours • ~${spec.seconds}s',
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 20),
          _glossyButton(
            label: 'PLAY',
            icon: Icons.play_arrow_rounded,
            fontSize: 26,
            onTap: () => _startLevel(_selectedLevel),
          ),
          const SizedBox(height: 18),
          Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _glossyButton(
                  label: 'How to Play',
                  icon: Icons.menu_book_rounded,
                  fontSize: 16,
                  colors: const [Color(0xFF1293B8), _deepSea],
                  onTap: () {
                    _playSfx('click');
                    setState(() => _screen = _Screen.howTo);
                  },
                ),
                _glossyButton(
                  label: 'More Games',
                  icon: Icons.grid_view_rounded,
                  fontSize: 16,
                  colors: const [Color(0xFFFFB300), _coral],
                  onTap: () {
                    _playSfx('click');
                    Backend.instance.log('more_games_open');
                    setState(() => _screen = _Screen.moreGames);
                  },
                ),
              ]),
          const SizedBox(height: 18),
          // Separate Music / Sound toggles (independent).
          Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _togglePill(Icons.music_note, Icons.music_off, 'Music',
                    _musicOn, _toggleMusic),
                _togglePill(Icons.volume_up, Icons.volume_off, 'Sound',
                    _soundOn, _toggleSound),
              ]),
          const SizedBox(height: 20),
          const Text('v1.0.0 • TEST ads (no income yet)',
              style: TextStyle(color: Colors.white38, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [_cyan, Color(0xFF1466D6)]),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 26),
      ),
    );
  }

  Widget _pageHeader(String title, VoidCallback back) {
    return Row(children: [
      IconButton(
        onPressed: back,
        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        style: IconButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.15)),
      ),
      const SizedBox(width: 12),
      Text(title,
          style: const TextStyle(
              color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
    ]);
  }

  Widget _howTo() {
    final rows = <(String, String, String)>[
      (
        '🎯',
        'Watch the front shooter',
        'Shooters ride the conveyor belt under the picture. The big front shooter can only clear pixels of its own colour.'
      ),
      (
        '👆',
        'Tap a matching colour group',
        'Tap a connected group of murky pixels in the shooter colour — it clears and reveals the reef picture underneath.'
      ),
      (
        '❤️',
        'Wrong colour = lose a heart',
        'Tapping a different colour shakes the group and costs one of your 3 hearts.'
      ),
      (
        '🔥',
        'Combo for quick clears',
        'Clear the next group within 4 seconds to grow the combo and score more per pixel.'
      ),
      (
        '⏰',
        'Beat the timer',
        'Reveal the whole picture before time runs out. Pictures get bigger with more colours — unlimited levels!'
      ),
      (
        '🎁',
        'Power-ups via ads',
        'Hint, Rainbow Shooter, Recolor and +30s each use one rewarded TEST ad. Lose? One second chance per level.'
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      children: [
        _pageHeader('How to Play', () {
          _playSfx('click');
          setState(() => _screen = _Screen.home);
        }),
        const SizedBox(height: 18),
        for (var i = 0; i < rows.length; i++)
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 350 + i * 110),
            curve: Curves.easeOut,
            builder: (_, v, child) => Opacity(
              opacity: v.clamp(0, 1),
              child: Transform.translate(
                  offset: Offset(0, 18 * (1 - v.clamp(0, 1))), child: child),
            ),
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  Colors.white.withOpacity(0.16),
                  Colors.white.withOpacity(0.07),
                ]),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withOpacity(0.25)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_cyan, _deepSea]),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _cyan, width: 2),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 4))
                      ],
                    ),
                    child:
                        Text(rows[i].$1, style: const TextStyle(fontSize: 28)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rows[i].$2,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text(rows[i].$3,
                            style: const TextStyle(
                                color: Colors.white70, height: 1.35)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        Center(
          child: _glossyButton(
            label: 'PLAY NOW',
            icon: Icons.play_arrow_rounded,
            onTap: () => _startLevel(_selectedLevel),
          ),
        ),
      ],
    );
  }

  Widget _moreGames() {
    return _MoreGamesPage(
      onBack: () {
        _playSfx('click');
        setState(() => _screen = _Screen.home);
      },
      onTapGame: (game) async {
        _playSfx('click');
        Backend.instance.log(
            'more_game_tap', {'game': game.name, 'package': game.packageId});
        final uri = Uri.parse(game.storeUrl);
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {
          _toast('Could not open the store link.');
        }
      },
    );
  }

  Widget _gameScreen() {
    final board = _board;
    if (board == null) return const SizedBox.shrink();
    final spec = board.spec;
    final timeFrac = _totalSeconds == 0
        ? 0.0
        : (_secondsLeft / _totalSeconds).clamp(0.0, 1.0);
    final progress = spec.pixels == 0 ? 0.0 : board.clearedCount / spec.pixels;
    final mm = (_secondsLeft ~/ 60).toString().padLeft(2, '0');
    final ss = (_secondsLeft % 60).toString().padLeft(2, '0');
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      _playSfx('click');
                      _timer?.cancel();
                      setState(() => _screen = _Screen.home);
                    },
                    icon: const Icon(Icons.home_rounded, color: Colors.white),
                    style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withOpacity(0.15)),
                  ),
                  const SizedBox(width: 8),
                  _chip(Icons.flag, 'Lv $_level'),
                  const Spacer(),
                  _chip(Icons.star_rounded, '$_score'),
                  const SizedBox(width: 8),
                  Row(children: [
                    for (var i = 0; i < 3; i++)
                      Icon(
                        i < _hearts
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: i < _hearts
                            ? const Color(0xFFFF6FAE)
                            : Colors.white38,
                        size: 24,
                      ),
                  ]),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 2),
              child: Row(children: [
                Icon(Icons.timer_rounded,
                    color: _secondsLeft <= 30 ? Colors.redAccent : _gold,
                    size: 20),
                const SizedBox(width: 6),
                Text('$mm:$ss',
                    style: TextStyle(
                        color: _secondsLeft <= 30
                            ? Colors.redAccent
                            : Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 16)),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: timeFrac,
                      minHeight: 10,
                      color: _secondsLeft <= 30 ? Colors.redAccent : _gold,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text('${(progress * 100).round()}% revealed',
                    style: const TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.w800)),
                if (_combo > 1) ...[
                  const SizedBox(width: 10),
                  _chip(Icons.local_fire_department_rounded, 'x$_combo'),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                  color: _cyan,
                  backgroundColor: Colors.white12,
                ),
              ),
            ),
            Expanded(child: Center(child: _boardWidget(board))),
            _conveyor(),
            // Power-ups (rewarded TEST ad each).
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _powerBtn(Icons.lightbulb_rounded, 'Hint', 'hint'),
                  _powerBtn(Icons.auto_awesome_rounded, 'Rainbow', 'rainbow'),
                  _powerBtn(Icons.palette_rounded, 'Recolor', 'recolor'),
                  _powerBtn(Icons.more_time_rounded, '+30s', 'time'),
                ],
              ),
            ),
          ],
        ),
        if (_ended) _endOverlay(),
      ],
    );
  }

  Widget _powerBtn(IconData icon, String label, String kind) {
    final active = kind == 'rainbow' && _rainbow;
    return GestureDetector(
      onTap: () => _powerUp(kind),
      child: Container(
        width: 78,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: active
                  ? const [Color(0xFFFF6FAE), Color(0xFF9B6BFF), _cyan]
                  : const [Color(0xFF1293B8), _deepSea],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: active ? _gold : Colors.white.withOpacity(0.45),
              width: active ? 2.5 : 1),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.35),
                blurRadius: 10,
                offset: const Offset(0, 5))
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: _gold, size: 26),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13)),
          const Text('▶ TEST ad',
              style: TextStyle(color: Colors.white60, fontSize: 10)),
        ]),
      ),
    );
  }

  /// Conveyor belt of shooters: big front cannon + next orbs.
  Widget _conveyor() {
    final front = _front;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 0),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xFF0A3D66), Color(0xFF052544)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _cyan.withOpacity(0.45), width: 1.5),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.4),
              blurRadius: 14,
              offset: const Offset(0, 6))
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // Front shooter cannon.
              AnimatedBuilder(
                animation: _pulseAnim,
                builder: (_, __) => Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    gradient: _rainbow
                        ? const LinearGradient(colors: [
                            Color(0xFFFF6B57),
                            _gold,
                            Color(0xFF2ED68A),
                            _cyan,
                            Color(0xFF9B6BFF),
                          ])
                        : LinearGradient(colors: [
                            Color.lerp(_murky[front ?? 0], Colors.white, 0.35)!,
                            _murky[front ?? 0],
                          ]),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [
                      BoxShadow(
                          color: (_rainbow ? _gold : _murky[front ?? 0])
                              .withOpacity(0.55 + 0.35 * _pulseAnim.value),
                          blurRadius: 18,
                          spreadRadius: 1),
                    ],
                  ),
                  child: const Icon(Icons.arrow_upward_rounded,
                      color: Colors.white,
                      size: 32,
                      shadows: [Shadow(color: Colors.black45, blurRadius: 6)]),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _rainbow
                          ? 'RAINBOW shooter — tap ANY group!'
                          : front == null
                              ? 'Picture revealed!'
                              : '${_murkyNames[front]} shooter — tap ${_murkyNames[front]} pixels',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 6),
                    // Next shooters on the belt.
                    Row(children: [
                      for (var i = 1; i < min(_queue.length, 6); i++)
                        Container(
                          width: 30,
                          height: 30,
                          margin: const EdgeInsets.only(right: 7),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              Color.lerp(
                                  _murky[_queue[i]], Colors.white, 0.35)!,
                              _murky[_queue[i]],
                            ]),
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: Colors.white.withOpacity(0.75),
                                width: 2),
                          ),
                        ),
                      if (_queue.length > 6)
                        Text('+${_queue.length - 6}',
                            style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w900)),
                    ]),
                  ],
                ),
              ),
              _chip(Icons.bubble_chart_rounded, '${_queue.length} left'),
            ],
          ),
          const SizedBox(height: 8),
          // Animated belt stripes.
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 12,
              width: double.infinity,
              child: AnimatedBuilder(
                animation: _beltAnim,
                builder: (_, __) =>
                    CustomPaint(painter: _BeltPainter(_beltAnim.value)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _boardWidget(Board board) {
    final spec = board.spec;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = min((constraints.maxWidth - 28) / spec.cols,
            (constraints.maxHeight - 16) / spec.rows);
        final boardW = cell * spec.cols;
        final boardH = cell * spec.rows;
        return Container(
          width: boardW + 16,
          height: boardH + 16,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [Color(0xFF0E5A8A), Color(0xFF06325E)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _cyan.withOpacity(0.5), width: 2),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(0.45),
                  blurRadius: 20,
                  offset: const Offset(0, 10))
            ],
          ),
          child: AnimatedBuilder(
            animation: Listenable.merge([_boardAnim, _shakeAnim, _pulseAnim]),
            builder: (context, _) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < board.cells.length; i++)
                    _cellWidget(board, i, cell),
                  // Projectile from the belt to the tapped group.
                  if (_fireTarget != null)
                    TweenAnimationBuilder<double>(
                      key: ValueKey('fire-$_fireSeq'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOut,
                      builder: (_, v, __) {
                        final startX = boardW / 2;
                        final startY = boardH + 26;
                        final tx = _fireTarget!.dx * cell;
                        final ty = _fireTarget!.dy * cell;
                        return Positioned(
                          left: startX + (tx - startX) * v - 11,
                          top: startY + (ty - startY) * v - 11,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              gradient: RadialGradient(colors: [
                                Colors.white,
                                _rainbow ? _gold : _murky[_front ?? 0],
                              ]),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                    color: _cyan.withOpacity(0.8),
                                    blurRadius: 14,
                                    spreadRadius: 2)
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  for (final p in _popups)
                    Positioned(
                      left: (p.x + 0.5) * cell - 60,
                      top: p.y * cell - 14,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey('popup-${p.id}'),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 900),
                        builder: (_, v, child) => Opacity(
                          opacity: (1 - v).clamp(0, 1),
                          child: Transform.translate(
                              offset: Offset(0, -34 * v), child: child),
                        ),
                        child: Container(
                          width: 120,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            gradient:
                                const LinearGradient(colors: [_gold, _coral]),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(p.text,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15)),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _cellWidget(Board board, int i, double cell) {
    final spec = board.spec;
    final c = board.cells[i];
    final x = i % spec.cols;
    final y = i ~/ spec.cols;
    final delay = ((x + y) % 16) / 16 * 0.45;
    final enter = ((_boardAnim.value - delay) / (1 - delay)).clamp(0.0, 1.0);
    final enterScale = Curves.easeOutBack.transform(enter);
    final shakeOffset = _shakeCells.contains(i)
        ? sin(_shakeAnim.value * pi * 5) * 4 * (1 - _shakeAnim.value)
        : 0.0;
    final hinted = _hintCells.contains(i);
    final clearing = _clearing.contains(i);

    Widget face;
    if (c.cleared) {
      // Revealed picture pixel: full-bleed, forms the reef image.
      face = Container(
        decoration: BoxDecoration(
          color: _picture[c.picture % _picture.length],
          border: Border.all(color: Colors.white.withOpacity(0.10), width: 0.5),
        ),
      );
    } else {
      final base = _murky[c.murky % _murky.length];
      face = Container(
        margin: const EdgeInsets.all(1.6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color.lerp(base, Colors.white, 0.38)!,
              base,
              Color.lerp(base, _navy, 0.28)!,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(cell * 0.26),
          border: Border.all(
            color: hinted ? _gold : Colors.white.withOpacity(0.55),
            width: hinted ? 3 : 1.2,
          ),
          boxShadow: [
            if (hinted)
              BoxShadow(
                color: _gold.withOpacity(0.5 + 0.45 * _pulseAnim.value),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            BoxShadow(
                color: Colors.black.withOpacity(0.30),
                blurRadius: 4,
                offset: const Offset(0, 2)),
          ],
        ),
        child: Stack(children: [
          // Gloss highlight.
          Positioned(
            left: cell * 0.14,
            top: cell * 0.08,
            child: Container(
              width: cell * 0.36,
              height: cell * 0.22,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.55),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          // Murk speckle (so covered pixels read as "murky").
          Positioned(
            right: cell * 0.16,
            bottom: cell * 0.14,
            child: Container(
              width: cell * 0.16,
              height: cell * 0.16,
              decoration: BoxDecoration(
                color: _navy.withOpacity(0.35),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ]),
      );
    }

    return Positioned(
      left: x * cell + shakeOffset,
      top: y * cell,
      width: cell,
      height: cell,
      child: GestureDetector(
        onTap: () => _onCellTap(i),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('cell-$i-$clearing-${c.cleared}'),
          tween: Tween(begin: 1, end: clearing ? 0 : 1),
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInBack,
          builder: (_, v, child) => Opacity(
            opacity: (v * enter).clamp(0, 1),
            child: Transform.scale(
              scale: enterScale *
                  (clearing ? v.clamp(0.0, 1.0) : 1.0) *
                  (hinted ? 1.0 + 0.07 * _pulseAnim.value : 1.0),
              child: child,
            ),
          ),
          child: face,
        ),
      ),
    );
  }

  Widget _endOverlay() {
    final stars = !_won
        ? 0
        : _hearts >= 3
            ? 3
            : _hearts == 2
                ? 2
                : 1;
    return Container(
      color: Colors.black.withOpacity(0.55),
      child: Stack(
        children: [
          if (_won)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _confettiAnim,
                builder: (_, __) =>
                    CustomPaint(painter: _ConfettiPainter(_confettiAnim.value)),
              ),
            ),
          Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 550),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Transform.scale(
                  scale: 0.75 + 0.25 * v.clamp(0, 1),
                  child: Opacity(opacity: v.clamp(0, 1), child: child)),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 30),
                padding: const EdgeInsets.fromLTRB(26, 24, 26, 22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0E5A8A), Color(0xFF052544)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: _gold.withOpacity(0.65), width: 2),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.5),
                        blurRadius: 30,
                        offset: const Offset(0, 14))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_won ? '🐠' : '🌊',
                        style: const TextStyle(fontSize: 58)),
                    const SizedBox(height: 6),
                    Text(
                      _won
                          ? 'Level $_level Reef Revealed!'
                          : 'Level $_level Murky Waters',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 27,
                          fontWeight: FontWeight.w900),
                    ),
                    if (_won) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: Duration(milliseconds: 400 + i * 220),
                              curve: Curves.elasticOut,
                              builder: (_, v, child) => Transform.scale(
                                  scale: v.clamp(0, 1.2), child: child),
                              child: Icon(
                                i < stars
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: i < stars ? _gold : Colors.white38,
                                size: 46,
                              ),
                            ),
                        ],
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      Text(_loseReason,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white70, height: 1.35)),
                    ],
                    const SizedBox(height: 14),
                    _chip(Icons.star_rounded, 'Score $_score'),
                    const SizedBox(height: 20),
                    if (!_won && !_secondChanceUsed) ...[
                      _glossyButton(
                        label: 'Second Chance (TEST ad)',
                        icon: Icons.replay_circle_filled_rounded,
                        fontSize: 17,
                        colors: const [Color(0xFFFFB300), _coral],
                        onTap: _secondChance,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        if (_won)
                          _glossyButton(
                            label: 'Next Level',
                            icon: Icons.arrow_forward_rounded,
                            fontSize: 18,
                            onTap: _nextLevel,
                          )
                        else
                          _glossyButton(
                            label: 'Retry',
                            icon: Icons.refresh_rounded,
                            fontSize: 18,
                            onTap: () => _startLevel(_level),
                          ),
                        _glossyButton(
                          label: 'Home',
                          icon: Icons.home_rounded,
                          fontSize: 18,
                          colors: const [Color(0xFF1293B8), _deepSea],
                          onTap: () {
                            _playSfx('click');
                            _timer?.cancel();
                            setState(() => _screen = _Screen.home);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// More Games: 50 glossy app boxes (research list), remote Firestore
/// `more_games` merged over the bundled fallback, tap opens the
/// Play Store listing com.sajib.<slug_underscore>.
class _MoreGamesPage extends StatefulWidget {
  const _MoreGamesPage({required this.onBack, required this.onTapGame});
  final VoidCallback onBack;
  final void Function(MoreGame game) onTapGame;
  @override
  State<_MoreGamesPage> createState() => _MoreGamesPageState();
}

class _MoreGamesPageState extends State<_MoreGamesPage> {
  List<MoreGame> _games = kMoreGames; // the bundled 50

  @override
  void initState() {
    super.initState();
    () async {
      final cached = await MoreGamesService.instance.cached();
      if (mounted) setState(() => _games = cached);
      final fresh = await MoreGamesService.instance.refresh();
      if (mounted) setState(() => _games = fresh);
    }();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Row(children: [
            IconButton(
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.15)),
            ),
            const SizedBox(width: 12),
            const Text('More Games',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900)),
            const Spacer(),
            _countChip('${_games.length} games'),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 14,
              mainAxisSpacing: 16,
              childAspectRatio: 0.78,
            ),
            itemCount: _games.length,
            itemBuilder: (context, i) {
              final game = _games[i];
              final isThis = game.packageId == 'com.sajib.pixel_reef';
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 300 + (i % 12) * 55),
                curve: Curves.easeOutBack,
                builder: (_, v, child) => Opacity(
                  opacity: v.clamp(0, 1),
                  child: Transform.scale(
                      scale: 0.8 + 0.2 * v.clamp(0, 1), child: child),
                ),
                child: GestureDetector(
                  onTap: () => widget.onTapGame(game),
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: game.colors,
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: isThis
                                    ? _gold
                                    : Colors.white.withOpacity(0.5),
                                width: isThis ? 3 : 1.5),
                            boxShadow: [
                              BoxShadow(
                                  color: game.colors.last.withOpacity(0.55),
                                  blurRadius: 14,
                                  offset: const Offset(0, 7))
                            ],
                          ),
                          child: Stack(
                            children: [
                              // Distinct professional logo per game:
                              // unique symbol + gradient + pattern
                              // (rays / bubbles / rings / stripes /
                              // dots / stars by position), glossy
                              // medallion, no emoji, no initials.
                              Positioned.fill(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(24),
                                  child: CustomPaint(
                                      painter: _LogoPatternPainter(i % 6)),
                                ),
                              ),
                              Positioned(
                                left: 8,
                                top: 6,
                                child: Container(
                                  width: 34,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.4),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                              Center(
                                child: Container(
                                  width: 66,
                                  height: 66,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white.withOpacity(0.38),
                                        Colors.white.withOpacity(0.10),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: Colors.white.withOpacity(0.75),
                                        width: 2),
                                    boxShadow: [
                                      BoxShadow(
                                          color: Colors.black.withOpacity(0.28),
                                          blurRadius: 10,
                                          offset: const Offset(0, 5))
                                    ],
                                  ),
                                  child: Icon(moreGameSymbol(game),
                                      color: Colors.white,
                                      size: 40,
                                      shadows: const [
                                        Shadow(
                                            color: Colors.black45,
                                            blurRadius: 8,
                                            offset: Offset(0, 3))
                                      ]),
                                ),
                              ),
                              if (isThis)
                                Positioned(
                                  right: 6,
                                  top: 6,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _gold,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text('YOU',
                                        style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFF5D4037))),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        game.name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            height: 1.1),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _countChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.3)),
      ),
      child: Text(text,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w800)),
    );
  }
}

/// Decorative logo pattern variants so every More Games box has a
/// distinct professional logo: 0 rays, 1 bubbles, 2 rings,
/// 3 stripes, 4 dots, 5 stars.
class _LogoPatternPainter extends CustomPainter {
  _LogoPatternPainter(this.variant);
  final int variant;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withOpacity(0.16);
    final cx = size.width / 2, cy = size.height / 2;
    switch (variant) {
      case 0:
        for (var i = 0; i < 12; i++) {
          final a = i * pi / 6;
          canvas.drawLine(
              Offset(cx, cy),
              Offset(cx + cos(a) * size.width, cy + sin(a) * size.height),
              paint..strokeWidth = 7);
        }
      case 1:
        final rng = Random(5);
        paint.style = PaintingStyle.stroke;
        paint.strokeWidth = 2.4;
        for (var i = 0; i < 10; i++) {
          canvas.drawCircle(
              Offset(rng.nextDouble() * size.width,
                  rng.nextDouble() * size.height),
              4 + rng.nextDouble() * 9,
              paint);
        }
      case 2:
        paint.style = PaintingStyle.stroke;
        paint.strokeWidth = 5;
        for (var r = 18.0; r < size.width; r += 22) {
          canvas.drawCircle(Offset(cx, cy), r, paint);
        }
      case 3:
        paint.strokeWidth = 9;
        for (var x = -size.height; x < size.width; x += 30) {
          canvas.drawLine(
              Offset(x, size.height), Offset(x + size.height, 0), paint);
        }
      case 4:
        for (var y = 12.0; y < size.height; y += 24) {
          for (var x = 12.0; x < size.width; x += 24) {
            canvas.drawCircle(Offset(x, y), 4.5, paint);
          }
        }
      default:
        final rng = Random(9);
        for (var i = 0; i < 9; i++) {
          final x = rng.nextDouble() * size.width;
          final y = rng.nextDouble() * size.height;
          const r = 7.0;
          final path = Path()
            ..moveTo(x, y - r)
            ..lineTo(x + r * 0.25, y - r * 0.25)
            ..lineTo(x + r, y)
            ..lineTo(x + r * 0.25, y + r * 0.25)
            ..lineTo(x, y + r)
            ..lineTo(x - r * 0.25, y + r * 0.25)
            ..lineTo(x - r, y)
            ..lineTo(x - r * 0.25, y - r * 0.25)
            ..close();
          canvas.drawPath(path, paint);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _LogoPatternPainter old) =>
      old.variant != variant;
}

class _SeaBackground extends StatelessWidget {
  const _SeaBackground();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0E5A8A), _deepSea, _navy],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: CustomPaint(painter: _SeaPainter(), size: Size.infinite),
    );
  }
}

class _SeaPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // God-rays.
    final ray = Paint()..color = _cyan.withOpacity(0.07);
    for (var i = 0; i < 4; i++) {
      final x = size.width * (0.08 + i * 0.24);
      final path = Path()
        ..moveTo(x, 0)
        ..lineTo(x + size.width * 0.09, 0)
        ..lineTo(x + size.width * 0.30, size.height * 0.8)
        ..lineTo(x + size.width * 0.10, size.height * 0.8)
        ..close();
      canvas.drawPath(path, ray);
    }
    // Bubbles.
    final rng = Random(11);
    final bubble = Paint()
      ..color = _foam.withOpacity(0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final glow = Paint()..color = _gold.withOpacity(0.08);
    for (var i = 0; i < 42; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 3 + rng.nextDouble() * 13;
      canvas.drawCircle(Offset(x, y), r, i % 5 == 0 ? glow : bubble);
    }
    canvas.drawCircle(Offset(size.width / 2, -size.height * 0.12),
        size.width * 0.75, Paint()..color = _cyan.withOpacity(0.12));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BeltPainter extends CustomPainter {
  _BeltPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xFF03182E));
    final stripe = Paint()..color = _cyan.withOpacity(0.55);
    const w = 26.0;
    final offset = (t * w * 2) % (w * 2);
    for (var x = -w * 2 + offset; x < size.width; x += w * 2) {
      final path = Path()
        ..moveTo(x, size.height)
        ..lineTo(x + w * 0.6, 0)
        ..lineTo(x + w * 1.1, 0)
        ..lineTo(x + w * 0.5, size.height)
        ..close();
      canvas.drawPath(path, stripe);
    }
  }

  @override
  bool shouldRepaint(covariant _BeltPainter old) => old.t != t;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(42);
    const colors = [_cyan, _gold, _coral, Color(0xFF2ED68A), Colors.white];
    for (var i = 0; i < 110; i++) {
      final x0 = rng.nextDouble() * size.width;
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final y = ((rng.nextDouble() + t * speed) % 1.15) * size.height;
      final sway = sin((t * 6) + i) * 16;
      final paint = Paint()..color = colors[i % colors.length].withOpacity(0.9);
      canvas.save();
      canvas.translate(x0 + sway, y);
      canvas.rotate(t * 7 + i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(-5, -3, 10, 6), const Radius.circular(2)),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}
