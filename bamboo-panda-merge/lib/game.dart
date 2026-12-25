// Bamboo Panda Merge UI: splash, home, how-to-play, more-games,
// bamboo-forest merge board, panda orders, win/lose end screens.
// Green / cream / charcoal theme, glossy bamboo stalks, panda mascot,
// staggered entrance, merge pop + sparkles, confetti.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'bamboo.dart';
import 'more_games.dart';
import 'push.dart';

const _cream = Color(0xFFFFF6E3);
const _mint = Color(0xFFE3F2D8);
const _deep = Color(0xFF263238);
const _emerald = Color(0xFF43A047);
const _gold = Color(0xFFF2B33D);

/// Glossy bamboo colours per tier (1..8, bamboo.dart kTierNames order).
const _tierColors = <Color>[
  Color(0xFFC5E1A5), Color(0xFFAED581), Color(0xFF81C784), Color(0xFF66BB6A),
  Color(0xFF43A047), Color(0xFF2E7D32), Color(0xFFFFB300), Color(0xFFFF8F00),
];
const _tierIcons = <IconData>[
  Icons.spa, Icons.eco, Icons.grass, Icons.forest,
  Icons.shopping_basket, Icons.restaurant, Icons.celebration, Icons.workspace_premium,
];
const _customers = ['Bao', 'Mei', 'Podo', 'Lulu', 'Kiki', 'Tao'];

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
  int _coins = 0;

  // --- current game ---
  BambooBoard? _board;
  final Random _rng = Random();
  int _level = 1;
  int _score = 0;
  int _combo = 0;
  DateTime? _lastMergeAt;
  List<({int tier, bool done})> _orders = [];
  int _energy = 0;
  int _totalEnergy = 1;
  (int, int)? _selected;
  bool _removeMode = false;
  (int, int)? _mergingCell;
  (int, int)? _spawnedCell;
  (int, int)? _wrongCell;
  bool _resolving = false;
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  final List<({int id, String text, int row, int col})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _popAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420));
  late final AnimationController _spawnAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));

  int get _delivered => _orders.where((o) => o.done).length;
  List<int> get _remainingOrders =>
      [for (final o in _orders) if (!o.done) o.tier];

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
    // the music toggle is on.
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
    _boardAnim.dispose();
    _pulseAnim.dispose();
    _confettiAnim.dispose();
    _popAnim.dispose();
    _spawnAnim.dispose();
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
      _coins = prefs.getInt('coins') ?? 0;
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
    await prefs.setInt('coins', _coins);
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

  void _toast(String msg) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 1800),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 64),
    ));
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    final spec = levelSpec(level);
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _board = buildBoard(level);
      _score = 0;
      _combo = 0;
      _lastMergeAt = null;
      _orders = [for (final t in spec.orders) (tier: t, done: false)];
      _energy = spec.energy;
      _totalEnergy = spec.energy;
      _selected = null;
      _removeMode = false;
      _mergingCell = null;
      _spawnedCell = null;
      _wrongCell = null;
      _resolving = false;
      _ended = false;
      _won = false;
      _loseReason = '';
      _secondChanceUsed = false;
      _popups.clear();
    });
    _boardAnim.forward(from: 0);
    _playSfx('levelup');
    Backend.instance.log('game_start', {'level': level});
  }

  void _lose(String reason) {
    if (_ended) return;
    setState(() {
      _ended = true;
      _won = false;
      _loseReason = reason;
      _selected = null;
      _removeMode = false;
    });
    _playSfx('lose');
    Backend.instance
        .log('game_end', {'level': _level, 'score': _score, 'result': 'lose'});
  }

  void _win() {
    final bonus = _energy * 20;
    final coinGain = 20 + _level * 2;
    setState(() {
      _score += bonus;
      _coins += coinGain;
      _ended = true;
      _won = true;
      _selected = null;
      _removeMode = false;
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

  /// After any board/energy change: win first, then the fair
  /// stuck check (never a loss while a merge or delivery is open).
  void _afterChange() {
    if (_ended) return;
    if (_remainingOrders.isEmpty) {
      _win();
      return;
    }
    final board = _board!;
    if (isStuck(board, _remainingOrders, _energy)) {
      _lose(board.isFull
          ? 'Board full, ar merge korar moto pair nai!'
          : 'Energy shesh, ar panda order er bamboo banano jacche na!');
    }
  }

  void _addPopup(String text, (int, int) cell) {
    final id = _popupSeq++;
    setState(
        () => _popups.add((id: id, text: text, row: cell.$1, col: cell.$2)));
    Future.delayed(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _popups.removeWhere((p) => p.id == id));
    });
  }

  void _spawn() {
    final board = _board;
    if (board == null || _ended || _adBusy || _resolving) return;
    if (board.isFull) {
      // Full board: no energy charged, no unfair loss.
      _playSfx('wrong');
      _toast('Board full! Age merge kore jayga khali korun.');
      return;
    }
    if (_energy <= 0) {
      _playSfx('wrong');
      _toast('Energy shesh! Merge/deliver korun, ba +10 Energy power-up nin.');
      return;
    }
    final tier = spawnTier(_level, _rng);
    final cell = spawnBamboo(board, tier, _rng);
    if (cell == null) return;
    setState(() {
      _energy--;
      _spawnedCell = cell;
      _selected = null;
    });
    _spawnAnim.forward(from: 0);
    _playSfx('shoot');
    _afterChange();
  }

  void _tapCell((int, int) cell) {
    final board = _board;
    if (board == null || _ended || _adBusy || _resolving) return;
    final tier = board.cells[cell.$1][cell.$2];
    if (_removeMode) {
      if (tier == 0) {
        _toast('Remove korte ekta bamboo te tap korun.');
        return;
      }
      setState(() {
        board.cells[cell.$1][cell.$2] = 0;
        _removeMode = false;
        _selected = null;
      });
      _playSfx('bomb');
      _toast('${kTierNames[tier - 1]} remove hoyeche.');
      _afterChange();
      return;
    }
    final selected = _selected;
    if (selected == null) {
      if (tier > 0) {
        setState(() => _selected = cell);
        _playSfx('select');
      }
      return;
    }
    if (selected == cell) {
      setState(() => _selected = null);
      return;
    }
    _attemptMergeOrMove(selected, cell);
  }

  void _attemptMergeOrMove((int, int) from, (int, int) to) {
    final board = _board!;
    if (_ended || _adBusy || _resolving || from == to) return;
    final (outcome, resultTier) = mergeOrMove(board, from, to);
    switch (outcome) {
      case MergeOutcome.merged:
        setState(() {
          _selected = null;
          _mergingCell = to;
          _resolving = true;
        });
        _popAnim.forward(from: 0);
        _playSfx('match');
        // Score/combo bank AFTER the merge pop animation.
        Future.delayed(const Duration(milliseconds: 430), () {
          if (!mounted || _ended) return;
          final now = DateTime.now();
          final sinceLast = _lastMergeAt == null
              ? 99.0
              : now.difference(_lastMergeAt!).inMilliseconds / 1000.0;
          final combo = _combo == 0 ? 1 : nextCombo(_combo, sinceLast);
          _lastMergeAt = now;
          final gained = mergeScore(resultTier, combo);
          setState(() {
            _combo = combo;
            _score += gained;
            _mergingCell = null;
            _resolving = false;
          });
          _addPopup(combo > 1 ? '+$gained  COMBO x$combo' : '+$gained', to);
          _afterChange();
        });
      case MergeOutcome.moved:
        setState(() => _selected = null);
        _playSfx('select');
      case MergeOutcome.wrongTier:
        // Wrong pair: feedback only, nothing lost. Selection moves
        // to the tapped bamboo so the player can keep flowing.
        setState(() {
          _wrongCell = to;
          _selected = board.cells[to.$1][to.$2] > 0 ? to : null;
        });
        _playSfx('wrong');
        _toast('Merge hobe na — same tier er bamboo lagbe!');
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) setState(() => _wrongCell = null);
        });
      case MergeOutcome.maxTier:
        _playSfx('wrong');
        _toast('Golden Feast shobcheye boro — ar merge hobe na!');
      case MergeOutcome.emptySource:
        setState(() => _selected = null);
    }
  }

  void _deliver(int orderIndex) {
    final board = _board;
    if (board == null || _ended || _adBusy || _resolving) return;
    final order = _orders[orderIndex];
    if (order.done) return;
    final cell = deliverOrder(board, order.tier);
    if (cell == null) {
      _playSfx('wrong');
      _toast(
          'Age ${kTierNames[order.tier - 1]} (tier ${order.tier}) banan — merge kore boro korun!');
      return;
    }
    final gained = deliverScore(order.tier, _combo);
    setState(() {
      _orders[orderIndex] = (tier: order.tier, done: true);
      _score += gained;
      _selected = null;
    });
    _playSfx('rainbow');
    _addPopup('+$gained  Delivered!', cell);
    Backend.instance
        .log('order_delivered', {'level': _level, 'tier': order.tier});
    _afterChange();
  }

  // ---------------- power-ups (rewarded TEST ads) ----------------

  void _powerUp(String kind) {
    final board = _board;
    if (board == null || _ended || _adBusy || _resolving) return;
    // Pre-checks so an ad is never wasted on an impossible power-up.
    if (kind == 'extra' && board.isFull) {
      _playSfx('wrong');
      _toast('Board full! Age merge kore jayga khali korun.');
      return;
    }
    if (kind == 'remove' && board.itemCount == 0) {
      _toast('Board e bamboo nai remove korar moto.');
      return;
    }
    if (kind == 'shuffle' && board.itemCount < 2) {
      _toast('Shuffle korte kompokkhe 2 ta bamboo lagbe.');
      return;
    }
    _playSfx('click');
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        Backend.instance.log('powerup', {'kind': kind, 'level': _level});
        switch (kind) {
          case 'extra':
            final tier = _level >= 10 ? 3 : 2;
            final cell = spawnBamboo(board, tier, _rng);
            if (cell != null) {
              setState(() => _spawnedCell = cell);
              _spawnAnim.forward(from: 0);
            }
            _playSfx('hint');
            _toast('Extra ${kTierNames[tier - 1]} free peyechen!');
          case 'remove':
            setState(() {
              _removeMode = true;
              _selected = null;
            });
            _playSfx('hint');
            _toast('Remove mode: je bamboo remove korben, shetay tap korun.');
          case 'shuffle':
            final nudged = shuffleBoard(board, _rng);
            setState(() => _selected = null);
            _playSfx('shuffle');
            _toast(nudged
                ? 'Shuffle hoyeche — ekta merge pair baniye deya hoyeche!'
                : 'Bamboo shuffle hoyeche!');
          case 'energy':
            setState(() {
              _energy += 10;
              _totalEnergy += 10;
            });
            _playSfx('hint');
            _toast('+10 Energy!');
        }
        _afterChange();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun.');
      },
    );
  }

  void _secondChance() {
    if (_adBusy || _secondChanceUsed) return;
    setState(() => _adBusy = true);
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        final board = _board!;
        clearLowest(board, 4);
        setState(() {
          _adBusy = false;
          _secondChanceUsed = true;
          _ended = false;
          _won = false;
          _energy += 10;
          _totalEnergy += 10;
          _selected = null;
          _removeMode = false;
        });
        _playSfx('levelup');
        Backend.instance.log('second_chance', {'level': _level});
        _toast('Second chance! +10 energy, kichu jayga khali hoyeche.');
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad load hoyni — internet on kore abar tap korun.');
      },
    );
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_cream, _mint, Color(0xFFB9E8C6)],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                  child: CustomPaint(painter: _BackdropPainter())),
              Column(
                children: [
                  Expanded(child: _buildScreen()),
                  const BannerAdBox(),
                ],
              ),
              if (_adBusy) _adOverlay(),
              if (_ended && _screen == _Screen.playing) _endOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScreen() {
    return switch (_screen) {
      _Screen.splash => _splash(),
      _Screen.home => _home(),
      _Screen.howTo => _howTo(),
      _Screen.moreGames => _moreGames(),
      _Screen.playing => _playing(),
    };
  }

  Widget _logo({double width = 230}) {
    return Image.asset('assets/logo.png',
        width: width, height: width, fit: BoxFit.contain);
  }

  Widget _splash() {
    return GestureDetector(
      onTap: () => setState(() => _screen = _Screen.home),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: _logo(width: 250),
            ),
            const SizedBox(height: 8),
            const Text('BAMBOO PANDA MERGE',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                    color: _deep)),
            const Text('Merge • Grow • Feed Panda!',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _emerald)),
            const SizedBox(height: 26),
            const SizedBox(
              width: 120,
              child: LinearProgressIndicator(
                  color: _emerald, backgroundColor: Colors.white54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.88),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.5), width: 1.5),
        boxShadow: const [
          BoxShadow(
              color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(text,
            style:
                const TextStyle(fontWeight: FontWeight.w800, color: _deep)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, List<Color> colors,
      VoidCallback onTap,
      {String? sub}) {
    return GestureDetector(
      onTap: () {
        _playSfx('click');
        onTap();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.45),
                blurRadius: 14,
                offset: const Offset(0, 6))
          ],
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.28),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white70, width: 1.5),
            ),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        fontStyle: FontStyle.italic,
                        color: Colors.white)),
                if (sub != null)
                  Text(sub,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.white, size: 30),
        ]),
      ),
    );
  }

  Widget _toggle(String label, IconData icon, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.white54,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
                color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? icon : Icons.volume_off,
              size: 20, color: on ? _emerald : Colors.grey),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: on ? _deep : Colors.grey)),
        ]),
      ),
    );
  }

  Widget _home() {
    final spec = levelSpec(_selectedLevel);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _pill(Icons.emoji_events, 'Best: $_bestScore', _gold),
              _pill(Icons.monetization_on, '$_coins', _gold),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, child) => Transform.scale(
                scale: 1 + _pulseAnim.value * 0.025, child: child),
            child: _logo(width: 190),
          ),
          const Text('BAMBOO PANDA MERGE',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 33,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                  color: _deep)),
          const Text('MERGE  •  GROW  •  FEED PANDA!',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                  color: _emerald)),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.92),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 10,
                    offset: Offset(0, 4))
              ],
            ),
            child: Column(children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: _selectedLevel > 1
                        ? () => setState(() => _selectedLevel--)
                        : null,
                    icon: const Icon(Icons.remove_circle, color: _emerald),
                  ),
                  Column(children: [
                    Text('Level $_selectedLevel',
                        style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: _deep)),
                    Text(
                        '${spec.orders.length} panda orders • ${spec.energy} energy',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: _emerald)),
                  ]),
                  IconButton(
                    onPressed: () => setState(() => _selectedLevel++),
                    icon: const Icon(Icons.add_circle, color: _gold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final tier in spec.orders)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _BambooWidget(tier: tier, size: 40),
                    ),
                ],
              ),
            ]),
          ),
          const SizedBox(height: 14),
          _bigButton('PLAY', Icons.play_arrow,
              const [Color(0xFF2ED3A6), _emerald],
              () => _startLevel(_selectedLevel),
              sub: 'Level $_selectedLevel — merge kore panda ke khawan!'),
          const SizedBox(height: 12),
          _bigButton('More Games', Icons.sports_esports,
              const [Color(0xFFFFC94D), Color(0xFFF08A1D)],
              () => setState(() => _screen = _Screen.moreGames),
              sub: 'Amader baki game gulo dekhen'),
          const SizedBox(height: 12),
          _bigButton('How to Play', Icons.help_outline,
              const [Color(0xFF5CC8FF), Color(0xFF2E7DE0)],
              () => setState(() => _screen = _Screen.howTo)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _toggle('Music', Icons.music_note, _musicOn, _toggleMusic),
              const SizedBox(width: 12),
              _toggle('Sound', Icons.volume_up, _soundOn, _toggleSound),
            ],
          ),
        ],
      ),
    );
  }

  Widget _howTo() {
    const rows = [
      (
        Icons.touch_app,
        'Same tier er 2 ta bamboo tap ba drag kore merge korun — boro tier hobe! Sprout theke Golden Feast, mot 8 ta tier.'
      ),
      (
        Icons.people,
        'Panda ra order dey. Order er bamboo board e thakle card e tap kore panda ke khawan. Shob order holei level complete!'
      ),
      (
        Icons.bolt,
        'Grow Bamboo button e tap korle 1 energy diye notun bamboo gojay. Energy shesh howar age panda order gulo shesh korun.'
      ),
      (
        Icons.local_fire_department,
        'Taratarai porpor merge korle COMBO multiplier bare — score o beshi!'
      ),
      (
        Icons.card_giftcard,
        'Extra Item, Remove, Shuffle ar +10 Energy power-up rewarded test ad diye unlock hoy.'
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(
        children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _screen = _Screen.home),
              icon: const Icon(Icons.arrow_back, color: _deep),
            ),
            const Text('How to Play',
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: _deep)),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              children: [
                for (final (icon, text) in rows)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.94),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(children: [
                      CircleAvatar(
                          backgroundColor: _mint,
                          child: Icon(icon, color: _emerald)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(text,
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: _deep))),
                    ]),
                  ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.94),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var tier = 1; tier <= kMaxTier; tier++)
                        Column(mainAxisSize: MainAxisSize.min, children: [
                          _BambooWidget(tier: tier, size: 44),
                          Text('T$tier',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _deep)),
                        ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _bigButton('PLAY', Icons.play_arrow,
              const [Color(0xFF2ED3A6), _emerald],
              () => _startLevel(_selectedLevel)),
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
                IconButton(
                  onPressed: () => setState(() => _screen = _Screen.home),
                  icon: const Icon(Icons.arrow_back, color: _deep),
                ),
                const Text('More Games',
                    style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: _deep)),
                const Spacer(),
                _pill(
                    Icons.sports_esports, '${games.length} games', _emerald),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.82,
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
        final uri = Uri.parse(game.storeUrl);
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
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
                      offset: const Offset(0, 5))
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 6,
                    left: 10,
                    right: 10,
                    child: Container(
                      height: 22,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Center(
                    child: Icon(moreGameSymbol(game),
                        size: 46, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(game.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: _deep)),
        ],
      ),
    );
  }

  Widget _playing() {
    final board = _board!;
    final progress = _orders.isEmpty
        ? 0.0
        : (_delivered / _orders.length).clamp(0.0, 1.0).toDouble();
    final energyFrac = (_energy / _totalEnergy).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => setState(() {
                  _screen = _Screen.home;
                  _ended = false;
                  _selected = null;
                  _removeMode = false;
                }),
                icon: const Icon(Icons.home, color: _deep),
              ),
              _pill(Icons.star, '$_score', _gold),
              const Spacer(),
              _pill(Icons.flag, 'Level $_level', _emerald),
              const Spacer(),
              _pill(
                  Icons.bolt, '$_energy', _energy <= 3 ? Colors.red : _gold),
            ],
          ),
          const SizedBox(height: 4),
          _ordersRow(board),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 12,
                  color: _emerald,
                  backgroundColor: Colors.white70,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('$_delivered/${_orders.length} orders',
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: _deep)),
            if (_combo > 1) ...[
              const SizedBox(width: 8),
              _pill(Icons.local_fire_department, 'COMBO x$_combo', _gold),
            ],
          ]),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: energyFrac,
              minHeight: 6,
              color: _energy <= 3 ? Colors.red : _gold,
              backgroundColor: Colors.white54,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _boardArea(board)),
          const SizedBox(height: 8),
          _spawnButton(board),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _powerButton(Icons.add_circle, 'Extra Item', 'extra'),
              _powerButton(Icons.delete_outline, 'Remove', 'remove',
                  active: _removeMode),
              _powerButton(Icons.shuffle, 'Shuffle', 'shuffle'),
              _powerButton(Icons.bolt, '+10 Energy', 'energy'),
            ],
          ),
          const Text('Power-ups: rewarded TEST ad',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _deep)),
        ],
      ),
    );
  }

  Widget _ordersRow(BambooBoard board) {
    return Row(
      children: [
        for (var i = 0; i < _orders.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _orderCard(i, board)),
        ],
      ],
    );
  }

  Widget _orderCard(int index, BambooBoard board) {
    final order = _orders[index];
    final ready = !order.done && board.hasTier(order.tier);
    return GestureDetector(
      onTap: () => _deliver(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: order.done
                ? const [Color(0xFFB9E8C6), Color(0xFF7FD6A4)]
                : ready
                    ? const [Color(0xFFFFE3A3), _gold]
                    : const [Colors.white, Color(0xFFEAF7EE)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: ready ? Colors.white : _mint, width: 2),
          boxShadow: [
            BoxShadow(
                color: (ready ? _gold : Colors.black)
                    .withOpacity(ready ? 0.55 : 0.12),
                blurRadius: ready ? 14 : 6,
                offset: const Offset(0, 4))
          ],
        ),
        child: Column(children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _PandaFace(size: 22),
              const SizedBox(width: 4),
              Flexible(
                child: Text(_customers[index % _customers.length],
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: _deep)),
              ),
            ],
          ),
          const SizedBox(height: 3),
          _BambooWidget(tier: order.tier, size: 42),
          Text(kTierNames[order.tier - 1],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: _deep)),
          Text(
            order.done
                ? 'Fed ✓'
                : (ready ? 'Tap: Feed Panda!' : 'Tier ${order.tier} lagbe'),
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: order.done || ready ? _deep : _emerald),
          ),
        ]),
      ),
    );
  }

  Widget _spawnButton(BambooBoard board) {
    final canGrow = _energy > 0 && !board.isFull;
    return GestureDetector(
      onTap: _spawn,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: canGrow
                  ? const [Color(0xFF2ED3A6), _emerald]
                  : const [Color(0xFFB9CFC2), Color(0xFF8FA89A)]),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
                color: _emerald.withOpacity(canGrow ? 0.45 : 0.15),
                blurRadius: 14,
                offset: const Offset(0, 6))
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.eco, color: Colors.white, size: 28),
            const SizedBox(width: 10),
            Text(
              board.isFull
                  ? 'Board Full — Merge Korun!'
                  : 'Grow Bamboo  •  1 Energy',
              style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  color: Colors.white),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.3),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.bolt, size: 16, color: Colors.white),
                Text('$_energy',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, color: Colors.white)),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _powerButton(IconData icon, String label, String kind,
      {bool active = false}) {
    return GestureDetector(
      onTap: () => _powerUp(kind),
      child: Container(
        width: 78,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: active
                  ? const [Color(0xFFFFE3A3), _gold]
                  : const [Colors.white, Color(0xFFEAF7EE)]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? Colors.white : _mint, width: 2),
          boxShadow: const [
            BoxShadow(
                color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
          ],
        ),
        child: Column(children: [
          Icon(icon, color: _emerald, size: 24),
          Text(label,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _deep)),
          const Text('▶ AD',
              style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  color: _gold)),
        ]),
      ),
    );
  }

  Widget _boardArea(BambooBoard board) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell =
            min(constraints.maxWidth / kCols, constraints.maxHeight / kRows);
        final w = cell * kCols;
        final h = cell * kRows;
        return Center(
          child: Container(
            width: w + 16,
            height: h + 16,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xE6FFFFFF), Color(0xCCB9E8C6)],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                    color: _deep.withOpacity(0.25),
                    blurRadius: 18,
                    offset: const Offset(0, 8))
              ],
            ),
            child: AnimatedBuilder(
              animation: _boardAnim,
              builder: (_, child) => Opacity(
                opacity: _boardAnim.value.clamp(0.0, 1.0),
                child: Transform.scale(
                    scale: 0.92 + 0.08 * _boardAnim.value, child: child),
              ),
              child: Stack(
              children: [
                for (var r = 0; r < kRows; r++)
                  for (var c = 0; c < kCols; c++)
                    Positioned(
                      left: c * cell,
                      top: r * cell,
                      width: cell,
                      height: cell,
                      child: _cell(board, r, c, cell),
                    ),
                if (_mergingCell != null)
                  Positioned(
                    left: _mergingCell!.$2 * cell,
                    top: _mergingCell!.$1 * cell,
                    width: cell,
                    height: cell,
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _popAnim,
                        builder: (_, __) => CustomPaint(
                            painter: _SparklePainter(_popAnim.value)),
                      ),
                    ),
                  ),
                for (final p in _popups)
                  Positioned(
                    left: p.col * cell - 30,
                    top: p.row * cell - 6,
                    width: cell + 60,
                    child: IgnorePointer(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 900),
                        builder: (_, t, child) => Transform.translate(
                          offset: Offset(0, -26 * t),
                          child: Opacity(
                              opacity: (1 - t).clamp(0.0, 1.0), child: child),
                        ),
                        child: Text(p.text,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: _deep,
                              shadows: [
                                Shadow(color: Colors.white, blurRadius: 6)
                              ],
                            )),
                      ),
                    ),
                  ),
              ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _cell(BambooBoard board, int r, int c, double cell) {
    final tier = board.cells[r][c];
    final isSelected = _selected == (r, c);
    final isWrong = _wrongCell == (r, c);
    final checker = (r + c).isEven;
    Widget gem = const SizedBox.shrink();
    if (tier > 0) {
      gem = _BambooWidget(tier: tier, size: cell * 0.92);
      if (_mergingCell == (r, c)) {
        gem = AnimatedBuilder(
          animation: _popAnim,
          builder: (_, child) => Transform.scale(
              scale: 1 + Curves.elasticOut.transform(_popAnim.value) * 0.35,
              child: child),
          child: gem,
        );
      } else if (_spawnedCell == (r, c)) {
        gem = AnimatedBuilder(
          animation: _spawnAnim,
          builder: (_, child) => Transform.scale(
              scale:
                  Curves.easeOutBack.transform(_spawnAnim.value).clamp(0.0, 1.2),
              child: child),
          child: gem,
        );
      } else if (isSelected) {
        gem = AnimatedBuilder(
          animation: _pulseAnim,
          builder: (_, child) => Transform.scale(
              scale: 1.06 + _pulseAnim.value * 0.05, child: child),
          child: gem,
        );
      }
      gem = Draggable<(int, int)>(
        data: (r, c),
        feedback: Material(
          color: Colors.transparent,
          child: _BambooWidget(tier: tier, size: cell * 1.02),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: gem),
        child: gem,
      );
    }
    return DragTarget<(int, int)>(
      onWillAcceptWithDetails: (d) => d.data != (r, c),
      onAcceptWithDetails: (d) => _attemptMergeOrMove(d.data, (r, c)),
      builder: (context, candidates, rejected) {
        final hovering = candidates.isNotEmpty;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _tapCell((r, c)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: isWrong
                  ? const Color(0xFFFFD9D9)
                  : hovering
                      ? const Color(0xFFFFE3A3)
                      : checker
                          ? Colors.white.withOpacity(0.75)
                          : _mint.withOpacity(0.8),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isWrong
                    ? Colors.red
                    : isSelected
                        ? _gold
                        : (_removeMode && tier > 0)
                            ? Colors.redAccent
                            : Colors.white,
                width: isSelected || isWrong ? 3 : 1.5,
              ),
            ),
            child: Center(child: gem),
          ),
        );
      },
    );
  }

  Widget _adOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black54,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 14),
              Text('Test ad load hocche...',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _endOverlay() {
    final energyFrac = _energy / _totalEnergy;
    final stars =
        !_won ? 0 : (energyFrac > 0.4 ? 3 : (energyFrac > 0.15 ? 2 : 1));
    return Positioned.fill(
      child: Container(
        color: Colors.black45,
        child: Stack(
          children: [
            if (_won)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _confettiAnim,
                  builder: (_, __) => CustomPaint(
                      painter: _ConfettiPainter(_confettiAnim.value)),
                ),
              ),
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Colors.white, Color(0xFFEAF7EE)]),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(
                        color: Colors.black26,
                        blurRadius: 24,
                        offset: Offset(0, 10))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_won ? Icons.emoji_events : Icons.heart_broken,
                        size: 58, color: _won ? _gold : _emerald),
                    const SizedBox(height: 6),
                    Text(_won ? 'Level $_level Complete!' : 'Oh no!',
                        style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            color: _deep)),
                    if (_won)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Icon(Icons.star,
                                size: 38,
                                color: i < stars ? _gold : Colors.grey[300]),
                        ],
                      )
                    else
                      Text(_loseReason,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, color: _deep)),
                    const SizedBox(height: 10),
                    Text(
                        'Score: $_score   •   Orders: $_delivered/${_orders.length}',
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: _deep)),
                    Text('Best: $_bestScore   •   Coins: $_coins',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: _emerald)),
                    const SizedBox(height: 18),
                    if (_won)
                      _bigButton('NEXT LEVEL', Icons.skip_next,
                          const [Color(0xFF2ED3A6), _emerald], _nextLevel)
                    else if (!_secondChanceUsed) ...[
                      _bigButton('Second Chance ▶ AD', Icons.favorite,
                          const [Color(0xFFFFC94D), Color(0xFFF08A1D)],
                          _secondChance,
                          sub: '+10 energy, jayga khali hobe'),
                      const SizedBox(height: 10),
                      _bigButton('Try Again', Icons.replay,
                          const [Color(0xFF2ED3A6), _emerald],
                          () => _startLevel(_level)),
                    ] else
                      _bigButton('Try Again', Icons.replay,
                          const [Color(0xFF2ED3A6), _emerald],
                          () => _startLevel(_level)),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _ended = false;
                            _screen = _Screen.home;
                          }),
                          icon: const Icon(Icons.home, color: _deep),
                          label: const Text('Home',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _deep)),
                        ),
                        if (_won)
                          TextButton.icon(
                            onPressed: () => _startLevel(_level),
                            icon: const Icon(Icons.replay, color: _deep),
                            label: const Text('Replay',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: _deep)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Glossy bamboo stalk bundle with tier icon + tier pips.
class _BambooWidget extends StatelessWidget {
  const _BambooWidget({required this.tier, required this.size});
  final int tier;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BambooPainter(tier),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(_tierIcons[tier - 1],
                  size: size * 0.34, color: Colors.white),
              const SizedBox(height: 1),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < tier; i++)
                    Container(
                      width: size * 0.07,
                      height: size * 0.07,
                      margin:
                          EdgeInsets.symmetric(horizontal: size * 0.012),
                      decoration: const BoxDecoration(
                          color: Colors.white, shape: BoxShape.circle),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BambooPainter extends CustomPainter {
  _BambooPainter(this.tier);
  final int tier;
  @override
  void paint(Canvas canvas, Size size) {
    final base = _tierColors[tier - 1];
    final w = size.width, h = size.height;
    // shadow
    canvas.drawOval(Rect.fromCenter(center: Offset(w/2, h*0.93), width: w*0.8, height: h*0.12), Paint()..color = Colors.black.withOpacity(0.18));
    // three glossy stalks, taller with tier
    final stalks = tier == 1 ? [0.5] : (tier <= 3 ? [0.36, 0.64] : [0.24, 0.5, 0.76]);
    for (var i = 0; i < stalks.length; i++) {
      final cx = w * stalks[i];
      final top = h * (0.16 - (i == stalks.length ~/ 2 ? 0.06 : 0.0) - tier * 0.006);
      final sw = w * (tier >= 7 ? 0.24 : 0.20);
      final rect = RRect.fromRectAndRadius(Rect.fromLTRB(cx - sw/2, top, cx + sw/2, h*0.92), Radius.circular(sw*0.45));
      canvas.drawRRect(rect, Paint()..shader = LinearGradient(colors: [Color.lerp(base, Colors.white, 0.6)!, base, Color.lerp(base, Colors.black, 0.28)!]).createShader(rect.outerRect));
      // nodes
      final node = Paint()..color = Colors.white.withOpacity(0.75)..strokeWidth = h*0.025..strokeCap = StrokeCap.round;
      for (var n = 1; n <= 3; n++) {
        final y = top + (h*0.92 - top) * n / 4;
        canvas.drawLine(Offset(cx - sw/2, y), Offset(cx + sw/2, y), node);
      }
      // gloss
      canvas.drawLine(Offset(cx - sw*0.22, top + h*0.06), Offset(cx - sw*0.22, h*0.86), Paint()..color = Colors.white.withOpacity(0.55)..strokeWidth = sw*0.22..strokeCap = StrokeCap.round);
      // leaf
      canvas.save(); canvas.translate(cx, top); canvas.rotate(i.isEven ? -0.7 : 0.7);
      canvas.drawOval(Rect.fromCenter(center: Offset(w*0.12, -h*0.03), width: w*0.26, height: h*0.10), Paint()..color = Color.lerp(base, Colors.white, 0.25)!);
      canvas.restore();
    }
    if (tier >= 6) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w*0.06, h*0.05, w*0.88, h*0.88), Radius.circular(w*0.18)), Paint()..color = _gold.withOpacity(0.9)..style = PaintingStyle.stroke..strokeWidth = w*0.04);
    }
  }
  @override
  bool shouldRepaint(covariant _BambooPainter oldDelegate) => oldDelegate.tier != tier;
}

class _PandaFace extends StatelessWidget {
  const _PandaFace({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _PandaPainter()));
}

class _PandaPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final black = Paint()..color = const Color(0xFF263238);
    canvas.drawCircle(Offset(w*0.22, h*0.24), w*0.20, black);
    canvas.drawCircle(Offset(w*0.78, h*0.24), w*0.20, black);
    canvas.drawOval(Rect.fromCenter(center: Offset(w/2, h*0.55), width: w*0.92, height: h*0.84), Paint()..color = Colors.white);
    canvas.drawOval(Rect.fromCenter(center: Offset(w/2, h*0.55), width: w*0.92, height: h*0.84), Paint()..color = Colors.black12..style = PaintingStyle.stroke..strokeWidth = 1);
    for (final dx in [0.34, 0.66]) {
      canvas.save(); canvas.translate(w*dx, h*0.50); canvas.rotate(dx < 0.5 ? 0.5 : -0.5);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: w*0.24, height: h*0.34), black); canvas.restore();
      canvas.drawCircle(Offset(w*dx, h*0.50), w*0.055, Paint()..color = Colors.white);
    }
    canvas.drawOval(Rect.fromCenter(center: Offset(w/2, h*0.68), width: w*0.18, height: h*0.11), black);
    canvas.drawArc(Rect.fromCenter(center: Offset(w/2, h*0.72), width: w*0.34, height: h*0.24), 0.3, 2.5, false, Paint()..color = black.color..style = PaintingStyle.stroke..strokeWidth = w*0.045..strokeCap = StrokeCap.round);
    for (final dx in [0.20, 0.80]) {
      canvas.drawCircle(Offset(w*dx, h*0.68), w*0.09, Paint()..color = const Color(0xFFFFB6C1).withOpacity(0.8));
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SparklePainter extends CustomPainter {
  _SparklePainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = _gold.withOpacity((1 - t).clamp(0.0, 1.0))
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * pi / 4 + t * 0.8;
      final from =
          centre + Offset(cos(a), sin(a)) * size.width * (0.22 + t * 0.25);
      final to =
          centre + Offset(cos(a), sin(a)) * size.width * (0.34 + t * 0.3);
      canvas.drawLine(from, to, paint);
    }
    canvas.drawCircle(
        centre,
        size.width * 0.4 * t,
        Paint()
          ..color = Colors.white.withOpacity((0.5 * (1 - t)).clamp(0.0, 1.0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(covariant _SparklePainter oldDelegate) =>
      oldDelegate.t != t;
}

/// Bamboo-forest backdrop: tall stalks, leaves, sparkles.
class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(11);
    // tall bamboo stalks at the edges
    for (var i = 0; i < 9; i++) {
      final left = i < 5;
      final x = left ? 8.0 + i * 16 : size.width - 8.0 - (i - 5) * 16;
      final sw = 9.0 + (i % 3) * 3;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x - sw/2, -20, sw, size.height + 40), Radius.circular(sw/2));
      canvas.drawRRect(rect, Paint()..color = _emerald.withOpacity(0.16 + (i % 3) * 0.05));
      for (var y = 40.0; y < size.height; y += 92) {
        canvas.drawLine(Offset(x - sw/2, y + (i % 4) * 13), Offset(x + sw/2, y + (i % 4) * 13), Paint()..color = Colors.white.withOpacity(0.35)..strokeWidth = 3);
      }
    }
    for (var i = 0; i < 26; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      canvas.save(); canvas.translate(x, y); canvas.rotate(rng.nextDouble() * pi);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 26, height: 11), Paint()..color = _emerald.withOpacity(0.15));
      canvas.restore();
      canvas.drawCircle(Offset(x + 14, y - 10), 2.5, Paint()..color = _gold.withOpacity(0.5));
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(23);
    const colors = [
      _emerald,
      _gold,
      Color(0xFF22C3D6),
      Color(0xFFFF4D6D),
      Color(0xFF9B6BFF),
      Colors.white
    ];
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.5 + rng.nextDouble() * 0.7;
      final y = ((rng.nextDouble() + t * speed) % 1.15) * size.height;
      final w = 6 + rng.nextDouble() * 7;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rng.nextDouble() * pi + t * 4);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: w, height: w * 0.55),
              const Radius.circular(2)),
          Paint()..color = colors[i % colors.length].withOpacity(0.9));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.t != t;
}
