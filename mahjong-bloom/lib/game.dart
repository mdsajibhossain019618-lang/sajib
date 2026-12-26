// Mahjong Bloom UI: splash, home, how-to-play, more-games, layered
// mahjong board, win/lose end screens. Ivory / jade / rose-gold
// garden theme, glossy tiles, staggered entrance, glow, particles.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'mahjong.dart';
import 'more_games.dart';
import 'push.dart';

const _jade = Color(0xFF0E7A5F);
const _deepJade = Color(0xFF07332E);
const _ivory = Color(0xFFFFF8E7);
const _roseGold = Color(0xFFE8917C);
const _pink = Color(0xFFF472A0);
const _gold = Color(0xFFFFC440);

const _faceColors = <Color>[
  Color(0xFFF472A0),
  Color(0xFFE7549B),
  Color(0xFFF59A00),
  Color(0xFFFF8FC2),
  Color(0xFF2FA84F),
  Color(0xFF0E8C5F),
  Color(0xFF7A5CFF),
  Color(0xFFF5A623),
  Color(0xFFFF8FA3),
  Color(0xFF8A4FFF),
  Color(0xFFE63950),
  Color(0xFFC2185B),
  Color(0xFF3D5AFE),
  Color(0xFFFFB300),
  Color(0xFF00B8D4),
  Color(0xFFFF8F00),
  Color(0xFFD64550),
  Color(0xFF26A69A),
  Color(0xFFFDD835),
  Color(0xFFFB8C00),
  Color(0xFF7CB342),
  Color(0xFF5E35B1),
  Color(0xFF43A047),
  Color(0xFFF48FB1),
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
  List<Tile> _tiles = [];
  LevelSpec? _spec;
  int _level = 1;
  int _score = 0;
  int _combo = 0;
  DateTime? _lastMatchAt;
  int _hearts = 3;
  int _secondsLeft = 0;
  int _pairsLeft = 0;
  int? _selectedId;
  Set<int> _hintIds = {};
  Set<int> _vanishing = {};
  final List<(int, int)> _history = []; // removed pairs, for Undo
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  bool _noMovesDialogOpen = false;
  Timer? _timer;
  final List<({int id, String text, double x, double y})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _shakeAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 320));
  int? _shakeId;
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));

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
      _tiles = board.tiles;
      _spec = board.spec;
      _score = 0;
      _combo = 0;
      _lastMatchAt = null;
      _hearts = 3;
      _secondsLeft = board.spec.seconds;
      _pairsLeft = board.spec.pairs;
      _selectedId = null;
      _hintIds = {};
      _vanishing = {};
      _history.clear();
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
      if (_secondsLeft <= 0) _lose('Time up! The garden gate closed.');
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

  void _shake(int id) {
    _shakeId = id;
    _shakeAnim.forward(from: 0);
  }

  void _onTileTap(Tile tile) {
    if (_ended || _adBusy || tile.removed || _vanishing.isNotEmpty) return;
    if (!isFree(tile, _tiles)) {
      _shake(tile.id);
      _playSfx('wrong');
      _toast('That tile is blocked — free tiles only!');
      return;
    }
    final selected = _selectedId == null
        ? null
        : _tiles.firstWhere((t) => t.id == _selectedId);
    if (selected == null) {
      setState(() {
        _selectedId = tile.id;
        _hintIds = {};
      });
      _playSfx('select');
      return;
    }
    if (selected.id == tile.id) {
      setState(() => _selectedId = null);
      _playSfx('click');
      return;
    }
    if (selected.face == tile.face) {
      _matchPair(selected, tile);
    } else {
      // Wrong match: lose a heart, combo resets.
      setState(() {
        _selectedId = null;
        _combo = 0;
        _hearts--;
      });
      _shake(tile.id);
      _shake(selected.id);
      _playSfx('wrong');
      if (_hearts <= 0) {
        _lose('Out of hearts! Wrong pairs cost a heart.');
      } else {
        _toast('Not a pair — heart lost!');
      }
    }
  }

  void _matchPair(Tile a, Tile b) {
    final now = DateTime.now();
    final sinceLast = _lastMatchAt == null
        ? 99.0
        : now.difference(_lastMatchAt!).inMilliseconds / 1000.0;
    final combo = _combo == 0 ? 1 : nextCombo(_combo, sinceLast);
    _lastMatchAt = now;
    setState(() {
      _selectedId = null;
      _hintIds = {};
      _combo = combo;
      _vanishing = {a.id, b.id};
    });
    _playSfx('match');
    // Score lands AFTER the vanish animation, with a popup.
    Future.delayed(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      final gained = comboScore(combo);
      setState(() {
        a.removed = true;
        b.removed = true;
        _vanishing = {};
        _history.add((a.id, b.id));
        _pairsLeft--;
        _score += gained;
        _popups.add((
          id: _popupSeq++,
          text: combo > 1 ? '+$gained  COMBO x$combo' : '+$gained',
          x: (a.pos.x + b.pos.x) / 2,
          y: (a.pos.y + b.pos.y) / 2,
        ));
      });
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) {
          setState(() => _popups.removeWhere((p) => p.id < _popupSeq - 2));
        }
      });
      if (_pairsLeft <= 0) {
        _win();
      } else if (availablePairs(_tiles).isEmpty) {
        _showNoMoves();
      }
    });
  }

  void _showNoMoves() {
    if (_noMovesDialogOpen || _ended) return;
    _noMovesDialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B4A3E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('No moves left 🌿',
            style: TextStyle(color: _ivory, fontWeight: FontWeight.w800)),
        content: const Text(
            'No free pair remains. Watch a short ad to shuffle the '
            'remaining tiles (the board stays solvable), or give up.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _noMovesDialogOpen = false;
              _lose('No moves left.');
            },
            child: const Text('Give up', style: TextStyle(color: _roseGold)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _pink),
            onPressed: () {
              Navigator.pop(ctx);
              _noMovesDialogOpen = false;
              _powerUp('shuffle');
            },
            child: const Text('Shuffle (ad)'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 1400),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF0B4A3E),
    ));
  }

  /// Rewarded TEST ad power-ups: hint / shuffle / undo / +30s.
  void _powerUp(String kind) {
    if (_ended || _adBusy) return;
    if (kind == 'undo' && _history.isEmpty) {
      _toast('Nothing to undo yet.');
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
            final pairs = availablePairs(_tiles);
            if (pairs.isEmpty) {
              _toast('No free pair — try Shuffle!');
            } else {
              setState(() => _hintIds = {pairs.first.$1.id, pairs.first.$2.id});
              _playSfx('hint');
            }
          case 'shuffle':
            setState(() {
              shuffleRemaining(_tiles, _spec?.faceKinds ?? 12, Random());
              _selectedId = null;
              _hintIds = {};
            });
            _boardAnim.forward(from: 0);
            _playSfx('shuffle');
            _toast('Shuffled — still solvable!');
          case 'undo':
            final (ai, bi) = _history.removeLast();
            setState(() {
              _tiles[ai].removed = false;
              _tiles[bi].removed = false;
              _pairsLeft++;
              _combo = 0;
            });
            _playSfx('select');
          case 'time':
            setState(() => _secondsLeft += 30);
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
        });
        _playSfx('levelup');
        _toast('Second chance! +45s, hearts restored.');
        Backend.instance.log('second_chance', {'level': _level});
        if (availablePairs(_tiles).isEmpty && _pairsLeft > 0) {
          _showNoMoves();
        }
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
          const _GardenBackground(),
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
                    Text('Loading ad…',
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
              color: _pink.withOpacity(0.45),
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
        colors: [Color(0xFFFFF3D6), _gold, _roseGold, _pink],
      ).createShader(r),
      child: Text(
        'Mahjong Bloom',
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
            const Text('Match the garden tiles 🌸',
                style: TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 30),
            const SizedBox(
              width: 130,
              child: LinearProgressIndicator(
                color: _gold,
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
    List<Color> colors = const [_pink, Color(0xFFC2185B)],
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
                  ? const [_jade, Color(0xFF12A37E)]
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
          const Text('Free tiles only • match pairs • bloom combo 🌸',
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
          // Level select / stepper (unlimited levels).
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
            '${specForLevel(_selectedLevel).pairs} pairs • '
            '${specForLevel(_selectedLevel).seconds}s • '
            '${specForLevel(_selectedLevel).faceKinds} tile kinds',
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
                  colors: const [Color(0xFF12A37E), _jade],
                  onTap: () {
                    _playSfx('click');
                    setState(() => _screen = _Screen.howTo);
                  },
                ),
                _glossyButton(
                  label: 'More Games',
                  icon: Icons.grid_view_rounded,
                  fontSize: 16,
                  colors: const [Color(0xFFFFB300), Color(0xFFFF7A59)],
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
          gradient: LinearGradient(colors: [_roseGold, _pink]),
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
        '🌸',
        'Tap two identical FREE tiles',
        'A tile is free when nothing sits on top of it and its left or right side is open.'
      ),
      (
        '🌑',
        'Blocked tiles are dimmed',
        'Covered or squeezed tiles shake when tapped — clear the tiles around them first.'
      ),
      (
        '❤️',
        'Wrong pair = lose a heart',
        'You have 3 hearts. Matching a different pair costs one.'
      ),
      (
        '🔥',
        'Combo for quick matches',
        'Match again within 4 seconds to grow the combo and score more.'
      ),
      (
        '⏰',
        'Beat the timer',
        'Clear every pair before time runs out. Levels get bigger and faster — unlimited!'
      ),
      (
        '🎁',
        'Power-ups via ads',
        'Hint, Shuffle, Undo and +30s each use one rewarded ad. Lose? One second chance per level.'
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
                    height: 68,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient:
                          const LinearGradient(colors: [Colors.white, _ivory]),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _roseGold, width: 2),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 4))
                      ],
                    ),
                    child:
                        Text(rows[i].$1, style: const TextStyle(fontSize: 30)),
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
    final spec = _spec;
    if (spec == null) return const SizedBox.shrink();
    final timeFrac =
        spec.seconds == 0 ? 0.0 : (_secondsLeft / spec.seconds).clamp(0.0, 1.0);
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
                        color: i < _hearts ? _pink : Colors.white38,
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
                Text('$_pairsLeft pairs',
                    style: const TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.w800)),
                if (_combo > 1) ...[
                  const SizedBox(width: 10),
                  _chip(Icons.local_fire_department_rounded, 'x$_combo'),
                ],
              ]),
            ),
            Expanded(child: Center(child: _board(spec))),
            // Power-ups (rewarded TEST ad each).
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _powerBtn(Icons.lightbulb_rounded, 'Hint', 'hint'),
                  _powerBtn(Icons.shuffle_rounded, 'Shuffle', 'shuffle'),
                  _powerBtn(Icons.undo_rounded, 'Undo', 'undo'),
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
    return GestureDetector(
      onTap: () => _powerUp(kind),
      child: Container(
        width: 76,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFF12A37E), _jade],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withOpacity(0.45)),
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
          const Text('▶ ad',
              style: TextStyle(color: Colors.white60, fontSize: 10)),
        ]),
      ),
    );
  }

  Widget _board(LevelSpec spec) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tileW = (constraints.maxWidth - 20) / spec.cols;
        final tileH = tileW * 1.26;
        final boardH = tileH * spec.rows + 18;
        final sorted = [..._tiles]..sort((a, b) {
            final byZ = a.pos.z.compareTo(b.pos.z);
            return byZ != 0 ? byZ : a.pos.y.compareTo(b.pos.y);
          });
        return SizedBox(
          width: constraints.maxWidth,
          height: min(boardH, constraints.maxHeight),
          child: AnimatedBuilder(
            animation: Listenable.merge([_boardAnim, _shakeAnim, _pulseAnim]),
            builder: (context, _) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final tile in sorted)
                    if (!tile.removed) _tileWidget(tile, tileW, tileH),
                  for (final p in _popups)
                    Positioned(
                      left: 10 + p.x * tileW - 40,
                      top: 8 + p.y * tileH - 14,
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            gradient:
                                const LinearGradient(colors: [_gold, _pink]),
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

  Widget _tileWidget(Tile tile, double tileW, double tileH) {
    final free = isFree(tile, _tiles);
    final selected = tile.id == _selectedId;
    final hinted = _hintIds.contains(tile.id);
    final vanishing = _vanishing.contains(tile.id);
    // Staggered entrance.
    final delay = (tile.id % 24) / 24 * 0.45;
    final enter = ((_boardAnim.value - delay) / (1 - delay)).clamp(0.0, 1.0);
    final enterScale = Curves.easeOutBack.transform(enter);
    final shakeOffset = tile.id == _shakeId
        ? sin(_shakeAnim.value * pi * 5) * 5 * (1 - _shakeAnim.value)
        : 0.0;
    final faceColor = _faceColors[tile.face % _faceColors.length];
    final left = 10 + tile.pos.x * tileW + tile.pos.z * 3.0 + shakeOffset;
    final top = 12 + tile.pos.y * tileH - tile.pos.z * 5.0;

    Widget face = Stack(
      children: [
        // Jade side / 3D edge.
        Positioned.fill(
          child: Transform.translate(
            offset: const Offset(3, 4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF12A37E), Color(0xFF0A5C46)]),
                borderRadius: BorderRadius.circular(tileW * 0.2),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Container(
            margin: const EdgeInsets.only(right: 3, bottom: 4),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: selected || hinted
                    ? const [Color(0xFFFFF3D6), Color(0xFFFFE3EC)]
                    : const [Colors.white, _ivory],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(tileW * 0.2),
              border: Border.all(
                color: selected
                    ? _pink
                    : hinted
                        ? _gold
                        : _roseGold.withOpacity(0.75),
                width: selected || hinted ? 3 : 1.6,
              ),
              boxShadow: [
                if (selected || hinted)
                  BoxShadow(
                    color: (selected ? _pink : _gold)
                        .withOpacity(0.45 + 0.4 * _pulseAnim.value),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                BoxShadow(
                    color: Colors.black.withOpacity(0.28),
                    blurRadius: 5,
                    offset: const Offset(0, 3)),
              ],
            ),
            child: Stack(
              children: [
                // Gloss sweep.
                Positioned(
                  left: tileW * 0.12,
                  top: 3,
                  child: Container(
                    width: tileW * 0.34,
                    height: tileH * 0.3,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    kFaces[tile.face % kFaces.length],
                    style: TextStyle(fontSize: tileW * 0.62),
                  ),
                ),
                // Suit dots (distinguish kinds at a glance).
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 3,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < (tile.face % 3) + 1; i++)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          decoration: BoxDecoration(
                              color: faceColor, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                ),
                if (!free)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B2E28).withOpacity(0.42),
                        borderRadius: BorderRadius.circular(tileW * 0.2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    return Positioned(
      left: left,
      top: top,
      width: tileW,
      height: tileH,
      child: GestureDetector(
        onTap: () => _onTileTap(tile),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('tile-${tile.id}-$vanishing'),
          tween: Tween(begin: 1, end: vanishing ? 0 : 1),
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeInBack,
          builder: (_, v, child) => Opacity(
            opacity: (v * enter).clamp(0, 1),
            child: Transform.scale(
              scale: (selected ? 1.07 : 1.0) * enterScale * v.clamp(0.0, 1.0),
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
                    colors: [Color(0xFF0E6B54), Color(0xFF083F36)],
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
                    Text(_won ? '🌸' : '🌧️',
                        style: const TextStyle(fontSize: 58)),
                    const SizedBox(height: 6),
                    Text(
                      _won ? 'Level $_level Bloomed!' : 'Level $_level Wilted',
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
                        label: 'Second Chance (ad)',
                        icon: Icons.replay_circle_filled_rounded,
                        fontSize: 17,
                        colors: const [Color(0xFFFFB300), Color(0xFFFF7A59)],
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
                          colors: const [Color(0xFF12A37E), _jade],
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
  List<MoreGame> _games =
      kMoreGames.where((g) => g.order >= 1).toList(); // the 50

  @override
  void initState() {
    super.initState();
    () async {
      final cached = await MoreGamesService.instance.cached();
      if (mounted) {
        setState(() => _games = cached.where((g) => g.order >= 1).toList());
      }
      final fresh = await MoreGamesService.instance.refresh();
      if (mounted) {
        setState(() => _games = fresh.where((g) => g.order >= 1).toList());
      }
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
              final isThis = game.packageId == 'com.sajib.mahjong_bloom';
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
                              // Gloss highlight.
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
                                child: Icon(moreGameSymbol(game),
                                    color: Colors.white,
                                    size: 46,
                                    shadows: const [
                                      Shadow(
                                          color: Colors.black38,
                                          blurRadius: 8,
                                          offset: Offset(0, 3))
                                    ]),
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

class _GardenBackground extends StatelessWidget {
  const _GardenBackground();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0B4A3E), _deepJade, Color(0xFF052622)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: CustomPaint(painter: _GardenPainter(), size: Size.infinite),
    );
  }
}

class _GardenPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    final petal = Paint()..color = _pink.withOpacity(0.13);
    final leaf = Paint()..color = const Color(0xFF2ECC8C).withOpacity(0.12);
    final glow = Paint()..color = _gold.withOpacity(0.10);
    for (var i = 0; i < 46; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 5 + rng.nextDouble() * 17;
      canvas.drawCircle(
          Offset(x, y),
          r,
          i % 3 == 0
              ? glow
              : i.isEven
                  ? petal
                  : leaf);
    }
    // Soft top glow.
    canvas.drawCircle(
        Offset(size.width / 2, -size.height * 0.12),
        size.width * 0.75,
        Paint()..color = const Color(0xFFFFD6AA).withOpacity(0.10));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(42);
    const colors = [_pink, _gold, Color(0xFF2ECC8C), _roseGold, Colors.white];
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
