// Bubble Tea Sort UI: splash, home, how-to-play, level select,
// more-games, pour-sort cafe board, win/lose end popups.
// Peach-cream cafe theme: coral + teal + tapioca brown, glossy cups
// with straws and pearls, floating bubbles, confetti on win.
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
import 'push.dart';
import 'tea.dart';

const _ink = Color(0xFF123B3C);
const _teal = Color(0xFF0E8C7F);
const _coral = Color(0xFFFF6B6B);
const _cream = Color(0xFFFFF7EC);
const _brown = Color(0xFF5B3427);
const _gold = Color(0xFFF2A93B);

/// Glossy flavour colours, kFlavourNames order.
const _flavourColors = <Color>[
  Color(0xFF9B6DD6), // Taro
  Color(0xFF58B368), // Matcha
  Color(0xFFFF6FA5), // Strawberry
  Color(0xFFFFA726), // Mango
  Color(0xFF4D96FF), // Blueberry
  Color(0xFFC98A5A), // Milk Tea
];
const _flavourIcons = <IconData>[
  Icons.local_drink,
  Icons.eco,
  Icons.favorite,
  Icons.wb_sunny,
  Icons.circle,
  Icons.coffee,
];

enum _Screen { splash, home, howTo, levels, moreGames, playing }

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
  int _unlockedLevel = 1;
  int _bestScore = 0;
  int _coins = 0;
  Map<int, int> _stars = {};

  // --- current game ---
  int _level = 1;
  List<List<int>> _cups = [];
  int _moveLimit = 0;
  int _minMoves = 0;
  int _movesUsed = 0;
  int _score = 0;
  int? _selected;
  int? _hintFrom;
  int? _hintTo;
  int? _wrongCup;
  int? _pourTarget;
  int? _justSealed;
  final List<List<List<int>>> _undoStack = [];
  bool _extraCupUsed = false;
  bool _secondChanceUsed = false;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _adBusy = false;
  String _loseReason = '';
  int _earnedStars = 0;
  int _earnedCoins = 0;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  late final AnimationController _boardAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _popAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));

  int get _movesLeft => max(0, _moveLimit - _movesUsed);
  int get _sealedCount => _cups.where(isCupDone).length;
  int get _flavourTotal => _cups.expand((c) => c).toSet().length;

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
    final rawStars = prefs.getString('stars');
    final stars = <int, int>{};
    if (rawStars != null) {
      try {
        (jsonDecode(rawStars) as Map<String, dynamic>).forEach((k, v) {
          stars[int.parse(k)] = (v as num).toInt();
        });
      } catch (_) {}
    }
    setState(() {
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
      _bestScore = prefs.getInt('best_score') ?? 0;
      _unlockedLevel = prefs.getInt('unlocked_level') ?? 1;
      _coins = prefs.getInt('coins') ?? 0;
      _stars = stars;
      _selectedLevel = _unlockedLevel;
    });
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _unlockedLevel});
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.30);
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setBool('music', _musicOn);
    await prefs.setBool('sound', _soundOn);
    await prefs.setInt('best_score', _bestScore);
    await prefs.setInt('unlocked_level', _unlockedLevel);
    await prefs.setInt('coins', _coins);
    await prefs.setString('stars',
        jsonEncode({for (final e in _stars.entries) '${e.key}': e.value}));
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
      duration: const Duration(milliseconds: 1900),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 64),
    ));
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    // Interstitial every 10 levels, before the board appears.
    if (level % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _beginLevel(level);
      });
    } else {
      _beginLevel(level);
    }
  }

  void _beginLevel(int level) {
    final spec = levelFor(level);
    setState(() {
      _screen = _Screen.playing;
      _level = level;
      _selectedLevel = level;
      _cups = copyCups(spec.cups);
      _moveLimit = spec.moveLimit;
      _minMoves = spec.minMoves;
      _movesUsed = 0;
      _score = 0;
      _selected = null;
      _hintFrom = null;
      _hintTo = null;
      _wrongCup = null;
      _pourTarget = null;
      _justSealed = null;
      _undoStack.clear();
      _extraCupUsed = false;
      _secondChanceUsed = false;
      _ended = false;
      _won = false;
      _paused = false;
      _loseReason = '';
      _earnedStars = 0;
      _earnedCoins = 0;
    });
    _boardAnim.forward(from: 0);
    Backend.instance.log('game_start', {'level': level});
  }

  void _tapCup(int index) {
    if (_ended || _paused || _adBusy) return;
    final selected = _selected;
    if (selected == null) {
      if (_cups[index].isEmpty) return;
      if (isCupDone(_cups[index])) {
        _toast('This cup is sealed!');
        return;
      }
      setState(() {
        _selected = index;
        _hintFrom = null;
        _hintTo = null;
      });
      _playSfx('select');
      return;
    }
    if (selected == index) {
      setState(() => _selected = null);
      _playSfx('click');
      return;
    }
    final moved = pourCount(_cups, selected, index);
    if (moved == 0) {
      setState(() => _wrongCup = index);
      _playSfx('wrong');
      _toast(_cups[index].length >= kCapacity
          ? 'That cup is full!'
          : 'Only the same flavour can go on top!');
      Future.delayed(const Duration(milliseconds: 420), () {
        if (mounted) setState(() => _wrongCup = null);
      });
      return;
    }
    _undoStack.add(copyCups(_cups));
    final sealedBefore = _sealedCount;
    applyPour(_cups, selected, index);
    final sealedNow = isCupDone(_cups[index]);
    setState(() {
      _movesUsed++;
      _score += moved * 10;
      _selected = null;
      _hintFrom = null;
      _hintTo = null;
      _pourTarget = index;
      _justSealed = sealedNow ? index : null;
      if (sealedNow && _sealedCount > sealedBefore) _score += 150;
    });
    _popAnim.forward(from: 0);
    _playSfx(sealedNow ? 'match' : 'pour');
    if (sealedNow) {
      _toast('${kFlavourNames[_cups[index].first]} cup sealed!');
    }
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) {
        setState(() {
          _pourTarget = null;
          _justSealed = null;
        });
      }
    });
    _checkEnd();
  }

  void _checkEnd() {
    if (isSolved(_cups)) {
      _finish(won: true);
    } else if (_movesLeft <= 0) {
      _finish(won: false, reason: 'Out of moves!');
    } else if (isDeadEnd(_cups)) {
      _finish(won: false, reason: 'No pours left — the teas are stuck!');
    }
  }

  void _finish({required bool won, String reason = ''}) {
    var stars = 0;
    var coins = 0;
    if (won) {
      _score += _movesLeft * 20 + _level * 5;
      stars = _movesUsed <= _minMoves + 4
          ? 3
          : _movesUsed <= _minMoves + 10
              ? 2
              : 1;
      coins = 20 + stars * 10;
      _coins += coins;
      if ((_stars[_level] ?? 0) < stars) _stars[_level] = stars;
      if (_unlockedLevel < _level + 1) _unlockedLevel = _level + 1;
      if (_score > _bestScore) _bestScore = _score;
    }
    setState(() {
      _ended = true;
      _won = won;
      _loseReason = reason;
      _earnedStars = stars;
      _earnedCoins = coins;
      _selected = null;
    });
    _playSfx(won ? 'win' : 'lose');
    if (won) {
      _confettiAnim.forward(from: 0);
      Backend.instance.log('level_up', {'level': _level, 'score': _score});
    }
    Backend.instance.log(
        'game_end', {'level': _level, 'score': _score, 'won': won ? 1 : 0});
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _unlockedLevel});
    _savePrefs();
  }

  void _undo() {
    if (_undoStack.isEmpty || _adBusy) return;
    setState(() {
      _cups = _undoStack.removeLast();
      if (_movesUsed > 0) _movesUsed--;
      _score = max(0, _score - 5);
      _selected = null;
      _hintFrom = null;
      _hintTo = null;
      _ended = false;
      _won = false;
    });
    _playSfx('undo');
  }

  Future<void> _rewarded(VoidCallback onReward) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        onReward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad is not ready yet — check internet and try again.');
      },
    );
  }

  void _hint() {
    _rewarded(() {
      final hint = hintPour(_cups);
      if (hint == null) {
        _toast('No solving pour found — try Undo or Extra Cup.');
        return;
      }
      setState(() {
        _hintFrom = hint.from;
        _hintTo = hint.to;
        _selected = hint.from;
      });
      _playSfx('hint');
      _toast(
          'Pour ${kFlavourNames[_cups[hint.from].last]} into the glowing cup!');
    });
  }

  void _extraCup() {
    if (_extraCupUsed) {
      _toast('Extra Cup already used this level.');
      return;
    }
    _rewarded(() {
      setState(() {
        _cups = [..._cups, <int>[]];
        _extraCupUsed = true;
        _moveLimit += 10;
        _ended = false;
        _won = false;
      });
      _playSfx('levelup');
      _toast('Extra empty cup + 10 moves!');
    });
  }

  void _secondChance() {
    if (_secondChanceUsed) return;
    _rewarded(() {
      setState(() {
        if (!_extraCupUsed) {
          _cups = [..._cups, <int>[]];
          _extraCupUsed = true;
        }
        _moveLimit += 15;
        _secondChanceUsed = true;
        _ended = false;
        _won = false;
      });
      _playSfx('levelup');
      _toast('Second chance: +15 moves! Keep pouring!');
    });
  }

  Future<void> _openMoreGames() async {
    setState(() {
      _screen = _Screen.moreGames;
      _moreGamesLoading = true;
    });
    _playSfx('click');
    final cached = await MoreGamesService.instance.cached();
    if (mounted) setState(() => _moreGames = cached);
    final fresh = await MoreGamesService.instance.refresh();
    if (mounted) {
      setState(() {
        _moreGames = fresh;
        _moreGamesLoading = false;
      });
    }
  }

  Future<void> _openStore(MoreGame game) async {
    _playSfx('click');
    Backend.instance.log('more_games_tap', {'game': game.name});
    final uri = Uri.parse(game.storeUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) _toast('Could not open Play Store.');
    } catch (_) {
      if (mounted) _toast('Could not open Play Store.');
    }
  }

  void _goHome() {
    setState(() {
      _screen = _Screen.home;
      _paused = false;
      _ended = false;
    });
    _playSfx('click');
  }

  void _onBack() {
    if (_paused) {
      setState(() => _paused = false);
    } else if (_screen == _Screen.playing) {
      setState(() => _paused = true);
    } else if (_screen != _Screen.home && _screen != _Screen.splash) {
      setState(() => _screen = _Screen.home);
    }
  }

  // ---------------- shared UI pieces ----------------

  Widget _background({required Widget child}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFE8D6), Color(0xFFFFDCEB), Color(0xFFD3F2E8)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _pulseAnim,
              builder: (_, __) => CustomPaint(
                painter: _BubblePainter(_pulseAnim.value),
              ),
            ),
          ),
          SafeArea(child: child),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, {Color color = _teal}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.85),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: _brown.withOpacity(0.15),
              blurRadius: 6,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {Color color = _coral, double fontSize = 22}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color.lerp(color, Colors.white, 0.25)!, color],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                  color: color.withOpacity(0.45),
                  blurRadius: 14,
                  offset: const Offset(0, 6)),
            ],
            border: Border.all(color: Colors.white.withOpacity(0.7), width: 2),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: fontSize + 4),
            const SizedBox(width: 10),
            Text(label,
                style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 0.5)),
          ]),
        ),
      ),
    );
  }

  Widget _roundToggle(IconData onIcon, IconData offIcon, bool on, String label,
      VoidCallback onTap) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Material(
        color: on ? _teal : Colors.white.withOpacity(0.7),
        shape: const CircleBorder(),
        elevation: 4,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(on ? onIcon : offIcon,
                color: on ? Colors.white : _ink.withOpacity(0.5), size: 26),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(label,
          style: const TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
    ]);
  }

  Widget _topBar(String title, {VoidCallback? onBack}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(children: [
        Material(
          color: Colors.white.withOpacity(0.9),
          shape: const CircleBorder(),
          elevation: 3,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onBack ?? _onBack,
            child: const SizedBox(
                width: 48,
                height: 48,
                child: Icon(Icons.arrow_back_rounded, color: _ink)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(title,
              style: const TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w900, color: _ink)),
        ),
        _pill(Icons.monetization_on, '$_coins', color: _gold),
      ]),
    );
  }

  // ---------------- screens ----------------

  Widget _splash() {
    return _background(
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, child) => Transform.scale(
                scale: 1 + _pulseAnim.value * 0.05, child: child),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(44),
              child: Image.asset('assets/logo.png', width: 190, height: 190),
            ),
          ),
          const SizedBox(height: 22),
          const Text('Bubble Tea Sort',
              style: TextStyle(
                  fontSize: 36, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 6),
          const Text('Pour • Sort • Sip!',
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: _teal)),
          const SizedBox(height: 26),
          const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(color: _coral, strokeWidth: 4)),
        ]),
      ),
    );
  }

  Widget _home() {
    return _background(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _pill(Icons.monetization_on, '$_coins', color: _gold),
            _pill(Icons.emoji_events, 'Best $_bestScore', color: _coral),
          ]),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(children: [
              const SizedBox(height: 14),
              AnimatedBuilder(
                animation: _pulseAnim,
                builder: (_, child) => Transform.translate(
                    offset: Offset(0, -6 * _pulseAnim.value), child: child),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(40),
                  child:
                      Image.asset('assets/logo.png', width: 168, height: 168),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Bubble Tea Sort',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 34, fontWeight: FontWeight.w900, color: _ink)),
              const SizedBox(height: 4),
              const Text('Sort every flavour into its own cup!',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600, color: _teal)),
              const SizedBox(height: 20),
              AnimatedBuilder(
                animation: _pulseAnim,
                builder: (_, child) => Transform.scale(
                    scale: 1 + _pulseAnim.value * 0.035, child: child),
                child: _bigButton(
                    'PLAY  •  Level $_selectedLevel', Icons.play_arrow_rounded,
                    () {
                  _playSfx('click');
                  _startLevel(_selectedLevel);
                }, fontSize: 24),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  _bigButton('Levels', Icons.grid_view_rounded, () {
                    _playSfx('click');
                    setState(() => _screen = _Screen.levels);
                  }, color: _teal, fontSize: 17),
                  _bigButton('How to Play', Icons.help_rounded, () {
                    _playSfx('click');
                    setState(() => _screen = _Screen.howTo);
                  }, color: _gold, fontSize: 17),
                  _bigButton('More Games', Icons.sports_esports_rounded,
                      _openMoreGames,
                      color: const Color(0xFF9B6DD6), fontSize: 17),
                ],
              ),
              const SizedBox(height: 22),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _roundToggle(Icons.music_note_rounded, Icons.music_off_rounded,
                    _musicOn, 'Music', _toggleMusic),
                const SizedBox(width: 28),
                _roundToggle(Icons.volume_up_rounded, Icons.volume_off_rounded,
                    _soundOn, 'Sound', _toggleSound),
              ]),
              const SizedBox(height: 16),
            ]),
          ),
        ),
        const BannerAdBox(),
      ]),
    );
  }

  Widget _howTo() {
    Widget step(int n, IconData icon, String title, String body, Color color) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.88),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
                color: _brown.withOpacity(0.14),
                blurRadius: 10,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Row(children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  Color.lerp(color, Colors.white, 0.3)!,
                  color,
                ]),
                shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$n. $title',
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w900, color: _ink)),
              const SizedBox(height: 3),
              Text(body,
                  style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      color: _ink.withOpacity(0.75))),
            ]),
          ),
        ]),
      );
    }

    return _background(
      child: Column(children: [
        _topBar('How to Play'),
        Expanded(
          child: SingleChildScrollView(
            child: Column(children: [
              const SizedBox(height: 8),
              step(
                  1,
                  Icons.touch_app_rounded,
                  'Tap a cup',
                  'Tap any cup to lift it. The top flavour is ready to pour.',
                  _coral),
              step(
                  2,
                  Icons.local_drink_rounded,
                  'Tap to pour',
                  'Tap another cup. Tea pours only into an empty cup or onto the same flavour.',
                  _teal),
              step(
                  3,
                  Icons.auto_awesome_rounded,
                  'Seal every flavour',
                  'Fill a cup with 4 layers of one flavour to seal it. Seal all flavours to win!',
                  const Color(0xFF9B6DD6)),
              step(
                  4,
                  Icons.timer_rounded,
                  'Mind your moves',
                  'Moves are limited. Use Undo, a Hint, or an Extra Cup when you get stuck.',
                  _gold),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (var i = 0; i < kFlavourNames.length; i++)
                    _pill(_flavourIcons[i], kFlavourNames[i],
                        color: _flavourColors[i]),
                ],
              ),
              const SizedBox(height: 20),
              _bigButton('Start Pouring!', Icons.play_arrow_rounded, () {
                _playSfx('click');
                _startLevel(_selectedLevel);
              }),
              const SizedBox(height: 20),
            ]),
          ),
        ),
        const BannerAdBox(),
      ]),
    );
  }

  Widget _levels() {
    const total = 90;
    return _background(
      child: Column(children: [
        _topBar('Select Level'),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.82,
            ),
            itemCount: total,
            itemBuilder: (_, i) {
              final level = i + 1;
              final unlocked = level <= _unlockedLevel;
              final stars = _stars[level] ?? 0;
              final color = _flavourColors[i % _flavourColors.length];
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: unlocked
                      ? () {
                          _playSfx('click');
                          _startLevel(level);
                        }
                      : () => _toast('Finish level ${level - 1} to unlock!'),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: unlocked
                          ? LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color.lerp(color, Colors.white, 0.35)!,
                                color,
                              ],
                            )
                          : null,
                      color: unlocked ? null : Colors.white.withOpacity(0.45),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: Colors.white.withOpacity(0.8), width: 2),
                      boxShadow: unlocked
                          ? [
                              BoxShadow(
                                  color: color.withOpacity(0.4),
                                  blurRadius: 8,
                                  offset: const Offset(0, 4)),
                            ]
                          : null,
                    ),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (unlocked)
                            Text('$level',
                                style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white))
                          else
                            Icon(Icons.lock_rounded,
                                color: _ink.withOpacity(0.4), size: 24),
                          const SizedBox(height: 3),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var s = 0; s < 3; s++)
                                  Icon(Icons.star_rounded,
                                      size: 13,
                                      color: s < stars
                                          ? const Color(0xFFFFD54F)
                                          : Colors.white.withOpacity(0.45)),
                              ]),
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
  }

  Widget _moreGamesScreen() {
    return _background(
      child: Column(children: [
        _topBar('More Games'),
        if (_moreGamesLoading)
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(color: _teal, strokeWidth: 3)),
          ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.78,
            ),
            itemCount: _moreGames.length,
            itemBuilder: (_, i) {
              final game = _moreGames[i];
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => _openStore(game),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.9),
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                            color: _brown.withOpacity(0.15),
                            blurRadius: 9,
                            offset: const Offset(0, 4)),
                      ],
                    ),
                    child: Column(children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset(
                            game.logoAsset,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: game.colors),
                              ),
                              child: Icon(moreGameSymbol(game),
                                  color: Colors.white, size: 44),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(game.name,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14,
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
  }

  // ---------------- playing ----------------

  Widget _powerButton(IconData icon, String label, VoidCallback onTap,
      {bool rewarded = false, bool enabled = true}) {
    return Material(
      color: enabled ? Colors.white.withOpacity(0.92) : Colors.white38,
      borderRadius: BorderRadius.circular(18),
      elevation: enabled ? 4 : 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minWidth: 72, minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Icon(icon,
                  color: enabled ? _teal : _ink.withOpacity(0.35), size: 26),
              if (rewarded)
                const Positioned(
                  right: -14,
                  top: -8,
                  child: Icon(Icons.play_circle_fill_rounded,
                      color: _coral, size: 16),
                ),
            ]),
            const SizedBox(height: 3),
            Text(label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: enabled ? _ink : _ink.withOpacity(0.4))),
          ]),
        ),
      ),
    );
  }

  Widget _cupWidget(int index, double width) {
    final cup = _cups[index];
    final done = isCupDone(cup);
    final selected = _selected == index;
    final hinted = _hintFrom == index || _hintTo == index;
    final wrong = _wrongCup == index;
    final height = width * 1.55;
    return GestureDetector(
      onTap: () => _tapCup(index),
      child: AnimatedBuilder(
        animation: _pulseAnim,
        builder: (_, child) {
          var dx = 0.0;
          if (wrong) dx = sin(_pulseAnim.value * pi * 6) * 5;
          final lift = selected ? -14.0 : 0.0;
          final glow = hinted ? 0.55 + _pulseAnim.value * 0.45 : 0.0;
          return Transform.translate(
            offset: Offset(dx, lift),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  if (selected || hinted)
                    BoxShadow(
                        color: (hinted ? _gold : _coral)
                            .withOpacity(selected ? 0.55 : glow),
                        blurRadius: 22,
                        spreadRadius: 3),
                ],
              ),
              child: child,
            ),
          );
        },
        child: SizedBox(
          width: width,
          height: height,
          child: CustomPaint(
            painter: _CupPainter(
              cup: cup,
              done: done,
              selected: selected,
              splash: _pourTarget == index,
              sealedPop: _justSealed == index,
            ),
          ),
        ),
      ),
    );
  }

  Widget _playing() {
    final cupCount = _cups.length;
    return _background(
      child: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: Row(children: [
              Material(
                color: Colors.white.withOpacity(0.9),
                shape: const CircleBorder(),
                elevation: 3,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    _playSfx('click');
                    setState(() => _paused = true);
                  },
                  child: const SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(Icons.pause_rounded, color: _ink)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Level $_level',
                          style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: _ink)),
                      Text('Sealed $_sealedCount / $_flavourTotal flavours',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: _ink.withOpacity(0.65))),
                    ]),
              ),
              _pill(Icons.swap_horiz_rounded, '$_movesLeft moves',
                  color: _movesLeft <= 5 ? _coral : _teal),
              const SizedBox(width: 8),
              _pill(Icons.star_rounded, '$_score', color: _gold),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: _flavourTotal == 0 ? 0 : _sealedCount / _flavourTotal,
                minHeight: 10,
                backgroundColor: Colors.white.withOpacity(0.65),
                valueColor: const AlwaysStoppedAnimation(_teal),
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final perRow = cupCount <= 5 ? cupCount : (cupCount + 1) ~/ 2;
              final cupWidth =
                  min(92.0, (constraints.maxWidth - 32) / perRow - 12);
              return SingleChildScrollView(
                child: AnimatedBuilder(
                  animation: _boardAnim,
                  builder: (_, child) => Opacity(
                    opacity: Curves.easeOut.transform(_boardAnim.value),
                    child: Transform.translate(
                        offset: Offset(0, 26 * (1 - _boardAnim.value)),
                        child: child),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 20,
                      alignment: WrapAlignment.center,
                      children: [
                        for (var i = 0; i < cupCount; i++)
                          _cupWidget(i, cupWidth),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _powerButton(Icons.undo_rounded, 'Undo', _undo,
                    enabled: _undoStack.isNotEmpty),
                _powerButton(Icons.lightbulb_rounded, 'Hint', _hint,
                    rewarded: true),
                _powerButton(Icons.local_drink_rounded, 'Extra Cup', _extraCup,
                    rewarded: true, enabled: !_extraCupUsed),
                _powerButton(Icons.refresh_rounded, 'Restart', () {
                  _playSfx('click');
                  _beginLevel(_level);
                }),
              ],
            ),
          ),
          const BannerAdBox(),
        ]),
        if (_paused) _pausePopup(),
        if (_ended) _endPopup(),
        if (_adBusy) _adLoading(),
      ]),
    );
  }

  Widget _overlayCard({required Widget child}) {
    return Container(
      color: _ink.withOpacity(0.45),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.7, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
          decoration: BoxDecoration(
            color: _cream,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                  color: _brown.withOpacity(0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 10)),
            ],
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _pausePopup() {
    return _overlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Paused',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _roundToggle(Icons.music_note_rounded, Icons.music_off_rounded,
              _musicOn, 'Music', _toggleMusic),
          const SizedBox(width: 28),
          _roundToggle(Icons.volume_up_rounded, Icons.volume_off_rounded,
              _soundOn, 'Sound', _toggleSound),
        ]),
        const SizedBox(height: 20),
        _bigButton('Resume', Icons.play_arrow_rounded, () {
          _playSfx('click');
          setState(() => _paused = false);
        }, color: _teal),
        const SizedBox(height: 12),
        _bigButton('Restart Level', Icons.refresh_rounded, () {
          _playSfx('click');
          _beginLevel(_level);
        }, color: _gold, fontSize: 18),
        const SizedBox(height: 12),
        _bigButton('Home', Icons.home_rounded, _goHome,
            color: _coral, fontSize: 18),
      ]),
    );
  }

  Widget _endPopup() {
    if (_won) {
      return Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _confettiAnim,
              builder: (_, __) =>
                  CustomPaint(painter: _ConfettiPainter(_confettiAnim.value)),
            ),
          ),
        ),
        _overlayCard(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Level Complete!',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var s = 0; s < 3; s++)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 350 + s * 180),
                  curve: Curves.easeOutBack,
                  builder: (_, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Icon(Icons.star_rounded,
                      size: s == 1 ? 58 : 46,
                      color: s < _earnedStars
                          ? const Color(0xFFFFC93C)
                          : _ink.withOpacity(0.15)),
                ),
            ]),
            const SizedBox(height: 12),
            Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _pill(Icons.star_rounded, 'Score $_score', color: _gold),
                  _pill(Icons.monetization_on, '+$_earnedCoins coins',
                      color: _gold),
                  _pill(Icons.swap_horiz_rounded, '$_movesUsed moves',
                      color: _teal),
                ]),
            const SizedBox(height: 20),
            _bigButton('Next Level', Icons.arrow_forward_rounded, () {
              _playSfx('click');
              _startLevel(_level + 1);
            }),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _bigButton('Replay', Icons.refresh_rounded, () {
                _playSfx('click');
                _beginLevel(_level);
              }, color: _teal, fontSize: 17),
              const SizedBox(width: 12),
              _bigButton('Home', Icons.home_rounded, _goHome,
                  color: _gold, fontSize: 17),
            ]),
          ]),
        ),
      ]);
    }
    return _overlayCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.local_drink_rounded, size: 56, color: _coral),
        const SizedBox(height: 10),
        const Text('Out of Tea!',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
        const SizedBox(height: 8),
        Text(_loseReason,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 16, color: _ink.withOpacity(0.75), height: 1.3)),
        const SizedBox(height: 18),
        if (!_secondChanceUsed) ...[
          _bigButton('Second Chance +15', Icons.play_circle_fill_rounded,
              _secondChance,
              fontSize: 19),
          const SizedBox(height: 12),
        ],
        if (_undoStack.isNotEmpty) ...[
          _bigButton('Undo Last Pour', Icons.undo_rounded, _undo,
              color: _teal, fontSize: 18),
          const SizedBox(height: 12),
        ],
        _bigButton('Try Again', Icons.refresh_rounded, () {
          _playSfx('click');
          _beginLevel(_level);
        }, color: _gold, fontSize: 18),
        const SizedBox(height: 12),
        _bigButton('Home', Icons.home_rounded, _goHome,
            color: _coral, fontSize: 18),
      ]),
    );
  }

  Widget _adLoading() {
    return Container(
      color: _ink.withOpacity(0.4),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
        decoration: BoxDecoration(
            color: _cream, borderRadius: BorderRadius.circular(24)),
        child: const Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: _coral),
          SizedBox(height: 14),
          Text('Loading ad…',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget screen = switch (_screen) {
      _Screen.splash => _splash(),
      _Screen.home => _home(),
      _Screen.howTo => _howTo(),
      _Screen.levels => _levels(),
      _Screen.moreGames => _moreGamesScreen(),
      _Screen.playing => _playing(),
    };
    return PopScope(
      canPop: _screen == _Screen.home || _screen == _Screen.splash,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(body: screen),
    );
  }
}

/// Glossy bubble-tea cup: trapezoid glass, flavoured layers with
/// tapioca pearls, striped straw, sealed lid + check when done.
class _CupPainter extends CustomPainter {
  _CupPainter({
    required this.cup,
    required this.done,
    required this.selected,
    required this.splash,
    required this.sealedPop,
  });
  final List<int> cup;
  final bool done;
  final bool selected;
  final bool splash;
  final bool sealedPop;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final topY = h * 0.16;
    final bottomY = h * 0.97;
    final topHalf = w * 0.46;
    final bottomHalf = w * 0.34;
    final cx = w / 2;

    // Soft ground shadow.
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(cx, bottomY + 2), width: w * 0.78, height: 12),
      Paint()..color = _brown.withOpacity(0.18),
    );

    Path glassPath(double inset) {
      final t = topHalf - inset;
      final b = bottomHalf - inset * 0.8;
      final y0 = topY + inset;
      final y1 = bottomY - inset;
      return Path()
        ..moveTo(cx - t, y0)
        ..lineTo(cx - b, y1 - 10)
        ..quadraticBezierTo(cx - b, y1, cx - b + 10, y1)
        ..lineTo(cx + b - 10, y1)
        ..quadraticBezierTo(cx + b, y1, cx + b, y1 - 10)
        ..lineTo(cx + t, y0)
        ..close();
    }

    // Straw behind the lid, tilted.
    final strawPaint = Paint()
      ..color = _coral
      ..strokeWidth = w * 0.11
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx + w * 0.30, h * 0.02),
        Offset(cx + w * 0.10, topY + h * 0.10), strawPaint);
    final stripePaint = Paint()
      ..color = Colors.white.withOpacity(0.85)
      ..strokeWidth = w * 0.035
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx + w * 0.265, h * 0.045),
        Offset(cx + w * 0.20, topY - h * 0.015), stripePaint);

    // Glass body.
    canvas.drawPath(
      glassPath(0),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(0.75),
            Colors.white.withOpacity(0.30),
          ],
        ).createShader(Rect.fromLTWH(0, topY, w, h - topY)),
    );

    // Tea layers, clipped inside the glass.
    canvas.save();
    canvas.clipPath(glassPath(3));
    final layerH = (bottomY - topY - 8) / kCapacity;
    for (var i = 0; i < cup.length; i++) {
      final flavour = cup[i];
      final color = _flavourColors[flavour];
      final layerBottom = bottomY - 4 - i * layerH;
      final layerTop = layerBottom - layerH;
      final rect = Rect.fromLTRB(0, layerTop, w, layerBottom + 1);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(color, Colors.white, 0.35)!, color],
          ).createShader(rect),
      );
      // Wavy surface on the top layer.
      if (i == cup.length - 1) {
        final wave = Path()..moveTo(0, layerTop + 3);
        for (var x = 0.0; x <= w; x += 6) {
          wave.lineTo(x, layerTop + 3 + sin(x / w * pi * 3) * 2.2);
        }
        wave
          ..lineTo(w, layerTop + 9)
          ..lineTo(0, layerTop + 9)
          ..close();
        canvas.drawPath(wave, Paint()..color = Colors.white.withOpacity(0.35));
      }
      // Tapioca pearls resting in each layer.
      final pearlPaint = Paint()..color = _brown.withOpacity(0.88);
      final pearlR = w * 0.055;
      final rng = Random(flavour * 31 + i * 7 + cup.length);
      for (var p = 0; p < 4; p++) {
        final px = cx + (rng.nextDouble() - 0.5) * w * 0.52;
        final py = layerBottom - pearlR - rng.nextDouble() * layerH * 0.35;
        canvas.drawCircle(Offset(px, py), pearlR, pearlPaint);
        canvas.drawCircle(Offset(px - pearlR * 0.35, py - pearlR * 0.35),
            pearlR * 0.32, Paint()..color = Colors.white.withOpacity(0.5));
      }
      // Flavour icon badge for colour-blind clarity.
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(_flavourIcons[flavour].codePoint),
          style: TextStyle(
            fontSize: layerH * 0.52,
            fontFamily: _flavourIcons[flavour].fontFamily,
            color: Colors.white.withOpacity(0.85),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas,
          Offset(cx - tp.width / 2, layerTop + (layerH - tp.height) / 2));
    }
    // Gloss streak.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - topHalf * 0.72, topY + 8, w * 0.10, h * 0.62),
          const Radius.circular(8)),
      Paint()..color = Colors.white.withOpacity(0.35),
    );
    canvas.restore();

    // Glass outline + rim.
    canvas.drawPath(
      glassPath(0),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 3.4 : 2.4
        ..color = selected ? _coral : Colors.white.withOpacity(0.95),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - topHalf - 3, topY - 7, cx + topHalf + 3, topY + 5),
          const Radius.circular(7)),
      Paint()..color = done ? _teal : Colors.white.withOpacity(0.9),
    );

    if (done) {
      // Sealed lid badge with a check.
      final badgeC = Offset(cx, topY - h * 0.055);
      canvas.drawCircle(
          badgeC, w * (sealedPop ? 0.24 : 0.20), Paint()..color = _teal);
      canvas.drawCircle(
          badgeC,
          w * (sealedPop ? 0.24 : 0.20),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Colors.white);
      final check = Path()
        ..moveTo(badgeC.dx - w * 0.10, badgeC.dy)
        ..lineTo(badgeC.dx - w * 0.03, badgeC.dy + w * 0.08)
        ..lineTo(badgeC.dx + w * 0.11, badgeC.dy - w * 0.09);
      canvas.drawPath(
          check,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = Colors.white);
    }

    if (splash) {
      // Pour splash droplets above the rim.
      final dropPaint = Paint()..color = _teal.withOpacity(0.75);
      final rng = Random(99);
      for (var i = 0; i < 9; i++) {
        final angle = pi * (0.15 + rng.nextDouble() * 0.7);
        final dist = w * (0.32 + rng.nextDouble() * 0.30);
        canvas.drawCircle(
          Offset(cx + cos(angle) * dist, topY - sin(angle) * dist * 0.7),
          2.5 + rng.nextDouble() * 3.5,
          dropPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CupPainter old) =>
      old.cup.toString() != cup.toString() ||
      old.done != done ||
      old.selected != selected ||
      old.splash != splash ||
      old.sealedPop != sealedPop;
}

/// Gentle floating bubbles behind every screen.
class _BubblePainter extends CustomPainter {
  _BubblePainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(42);
    for (var i = 0; i < 26; i++) {
      final x = rng.nextDouble() * size.width;
      final baseY = rng.nextDouble() * size.height;
      final r = 6 + rng.nextDouble() * 26;
      final y = baseY - sin((t + i * 0.13) * pi) * 14;
      final color = _flavourColors[i % _flavourColors.length];
      canvas.drawCircle(
          Offset(x, y), r, Paint()..color = color.withOpacity(0.10));
      canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = Colors.white.withOpacity(0.35));
      canvas.drawCircle(Offset(x - r * 0.35, y - r * 0.35), r * 0.22,
          Paint()..color = Colors.white.withOpacity(0.45));
    }
  }

  @override
  bool shouldRepaint(_BubblePainter old) => old.t != t;
}

/// Win confetti: falling flavour-coloured pieces.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final rng = Random(7);
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final y = ((rng.nextDouble() + t * speed) % 1.15) * size.height;
      final color = _flavourColors[i % _flavourColors.length];
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate((t * 6 + i) % (pi * 2));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(-5, -3, 10, 6), const Radius.circular(2)),
        Paint()..color = color.withOpacity(0.9),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
