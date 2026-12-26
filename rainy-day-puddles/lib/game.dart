// Rainy Day Puddles UI: splash, home, how-to, level select,
// more-games, puddle board, win/lose/pause popups.
// Monsoon theme: deep teal-blue sky, animated rain, glossy puddles
// with ripple rings (ring count is drawn, not colour-only, so the
// game is readable for colour-blind players too).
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
import 'puddles.dart';
import 'push.dart';

const _ink = Color(0xFF0D2B45);
const _deep = Color(0xFF123E63);
const _sky = Color(0xFF2E86AB);
const _aqua = Color(0xFF3EC6D8);
const _foam = Color(0xFFEAF7FF);
const _sun = Color(0xFFFFC94D);
const _coral = Color(0xFFFF7A66);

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
  bool _musicReady = false;
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxNext = 0;

  int _selectedLevel = 1;
  int _unlockedLevel = 1;
  int _bestScore = 0;
  int _coins = 0;
  Map<int, int> _stars = {};

  int _level = 1;
  int _size = 4;
  List<int> _board = [];
  int _tapsLeft = 0;
  int _target = 0;
  int _splashes = 0;
  int _score = 0;
  int? _hintIndex;
  int? _idleIndex;
  int? _splashIndex;
  final List<(List<int>, int, int, int)> _undoStack = [];
  bool _secondChanceUsed = false;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _adBusy = false;
  int _earnedStars = 0;
  int _earnedCoins = 0;
  Timer? _idleTimer;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  late final AnimationController _rainAnim = AnimationController(
      vsync: this, duration: const Duration(seconds: 3))
    ..repeat();
  late final AnimationController _pulseAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  late final AnimationController _confettiAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _popAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));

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
    _idleTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    _rainAnim.dispose();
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
    try {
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
      PushService.instance.updateProfile(
          {'bestScore': _bestScore, 'bestLevel': _unlockedLevel});
    } catch (_) {}
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      _musicReady = true;
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setBool('music', _musicOn);
      await prefs.setBool('sound', _soundOn);
      await prefs.setInt('best_score', _bestScore);
      await prefs.setInt('unlocked_level', _unlockedLevel);
      await prefs.setInt('coins', _coins);
      await prefs.setString('stars',
          jsonEncode({for (final e in _stars.entries) '${e.key}': e.value}));
    } catch (_) {}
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
    if (_musicOn && _inForeground && _musicReady) {
      _music.play().catchError((_) {});
    } else {
      _music.pause().catchError((_) {});
    }
    _savePrefs();
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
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
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));
  }

  void _go(_Screen s) {
    _playSfx('click');
    setState(() => _screen = s);
    if (s == _Screen.moreGames) _loadMoreGames();
  }

  Future<void> _loadMoreGames() async {
    setState(() => _moreGamesLoading = true);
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

  void _startLevel(int level) {
    final cfg = levelConfig(level);
    setState(() {
      _level = level;
      _selectedLevel = level;
      _size = cfg.size;
      _board = List.of(cfg.board);
      _tapsLeft = cfg.taps;
      _target = cfg.target;
      _splashes = 0;
      _score = 0;
      _hintIndex = null;
      _idleIndex = null;
      _splashIndex = null;
      _undoStack.clear();
      _secondChanceUsed = false;
      _ended = false;
      _won = false;
      _paused = false;
      _screen = _Screen.playing;
    });
    _playSfx('select');
    Backend.instance.log('game_start', {'level': level});
    _armIdle();
  }

  void _armIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted || _ended || _paused || _screen != _Screen.playing) return;
      setState(() => _idleIndex = bestTap(_board, _size));
    });
  }

  void _tap(int index) {
    if (_ended || _paused || _adBusy || _tapsLeft <= 0) return;
    _undoStack.add((List.of(_board), _tapsLeft, _splashes, _score));
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    final splashed = tapPuddle(_board, _size, index);
    setState(() {
      _tapsLeft--;
      _splashes += splashed;
      _score += 10 + splashed * 60 + (splashed > 1 ? (splashed - 1) * 40 : 0);
      _hintIndex = null;
      _idleIndex = null;
      _splashIndex = splashed > 0 ? index : null;
    });
    _popAnim.forward(from: 0);
    _playSfx(splashed > 0 ? 'splash' : 'pop');
    if (_splashes >= _target || boardDry(_board)) {
      _win();
    } else if (_tapsLeft <= 0) {
      _lose();
    } else {
      _armIdle();
    }
  }

  void _undo() {
    if (_undoStack.isEmpty || _ended) return;
    final (board, taps, splashes, score) = _undoStack.removeLast();
    setState(() {
      _board = board;
      _tapsLeft = taps;
      _splashes = splashes;
      _score = score;
      _hintIndex = null;
      _idleIndex = null;
    });
    _playSfx('undo');
    _armIdle();
  }

  void _win() {
    _ended = true;
    _won = true;
    _earnedStars = _tapsLeft >= 4 ? 3 : (_tapsLeft >= 2 ? 2 : 1);
    _earnedCoins = 20 + _level * 2 + _tapsLeft * 5;
    _score += _tapsLeft * 25;
    setState(() {
      _coins += _earnedCoins;
      if (_score > _bestScore) _bestScore = _score;
      if ((_stars[_level] ?? 0) < _earnedStars) _stars[_level] = _earnedStars;
      if (_unlockedLevel < _level + 1) _unlockedLevel = _level + 1;
    });
    _savePrefs();
    _playSfx('win');
    _confettiAnim.forward(from: 0);
    Backend.instance.log('game_end',
        {'level': _level, 'won': true, 'score': _score, 'splashes': _splashes});
    Backend.instance.log('level_up', {'level': _level});
    PushService.instance
        .updateProfile({'bestScore': _bestScore, 'bestLevel': _unlockedLevel});
  }

  void _lose() {
    _ended = true;
    _won = false;
    if (_score > _bestScore) _bestScore = _score;
    _savePrefs();
    _playSfx('lose');
    Backend.instance.log('game_end',
        {'level': _level, 'won': false, 'score': _score, 'splashes': _splashes});
  }

  void _nextLevel() {
    final next = _level + 1;
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  Future<void> _rewarded(VoidCallback reward, String what) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    await Ads.instance.showRewarded(
      onReward: () {
        Backend.instance.log('ad_rewarded', {'what': what, 'level': _level});
        if (mounted) {
          setState(() => _adBusy = false);
          reward();
        }
      },
      onUnavailable: () {
        if (mounted) {
          setState(() => _adBusy = false);
          _toast('Ad ekhon ready na, ektu pore try korun');
        }
      },
    );
  }

  // ---------- shared widgets ----------
  Widget _btn(String label, IconData icon, VoidCallback onTap,
      {Color bg = _sky, Color fg = Colors.white, double fontSize = 20}) {
    return SizedBox(
      height: 56,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 24),
        label: Text(label,
            style: TextStyle(
                fontSize: fontSize, fontWeight: FontWeight.w800, color: fg)),
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          elevation: 6,
          shadowColor: Colors.black45,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          padding: const EdgeInsets.symmetric(horizontal: 22),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: _foam, fontWeight: FontWeight.w800, fontSize: 16)),
      ]),
    );
  }

  Widget _toggleRow() {
    Widget toggle(String label, IconData on, IconData off, bool value,
        VoidCallback tap) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          onPressed: tap,
          iconSize: 30,
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.14),
            foregroundColor: value ? _sun : Colors.white54,
            minimumSize: const Size(52, 52),
          ),
          icon: Icon(value ? on : off),
        ),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(
                color: _foam, fontSize: 13, fontWeight: FontWeight.w700)),
      ]);
    }

    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      toggle('Music', Icons.music_note, Icons.music_off, _musicOn,
          _toggleMusic),
      const SizedBox(width: 28),
      toggle('Sound', Icons.volume_up, Icons.volume_off, _soundOn,
          _toggleSound),
    ]);
  }

  Widget _logo(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset('assets/logo.png', fit: BoxFit.cover),
      ),
    );
  }

  // ---------- screens ----------
  Widget _splash() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        _logo(170),
        const SizedBox(height: 26),
        const Text('RAINY DAY',
            style: TextStyle(
                color: _foam,
                fontSize: 40,
                fontWeight: FontWeight.w900,
                letterSpacing: 3)),
        const Text('PUDDLES',
            style: TextStyle(
                color: _aqua,
                fontSize: 40,
                fontWeight: FontWeight.w900,
                letterSpacing: 8)),
        const SizedBox(height: 18),
        const Text('Tap • Ripple • Splash!',
            style: TextStyle(color: Colors.white70, fontSize: 17)),
      ]),
    );
  }

  Widget _home() {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _chip(Icons.monetization_on, '$_coins', _sun),
            _chip(Icons.umbrella, 'Lv $_unlockedLevel', _aqua),
            _chip(Icons.emoji_events, '$_bestScore', _coral),
          ]),
          const SizedBox(height: 26),
          ScaleTransition(
            scale: Tween(begin: 0.97, end: 1.03).animate(_pulseAnim),
            child: _logo(150),
          ),
          const SizedBox(height: 20),
          const Text('Rainy Day Puddles',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: _foam, fontSize: 32, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Text('Puddle-e tap korun, ripple splash chain banan!',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 16)),
          const SizedBox(height: 26),
          _btn('PLAY  Lv $_selectedLevel', Icons.play_arrow,
              () => _startLevel(_selectedLevel),
              bg: _coral, fontSize: 24),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _btn('Levels', Icons.grid_view, () => _go(_Screen.levels)),
            const SizedBox(width: 12),
            _btn('How to Play', Icons.help_outline, () => _go(_Screen.howTo),
                bg: _deep),
          ]),
          const SizedBox(height: 14),
          _btn('More Games', Icons.sports_esports, () => _go(_Screen.moreGames),
              bg: _deep),
          const SizedBox(height: 22),
          _toggleRow(),
        ]),
      ),
    );
  }

  Widget _howTo() {
    Widget row(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: _aqua, size: 28),
            const SizedBox(width: 14),
            Expanded(
                child: Text(text,
                    style: const TextStyle(color: _foam, fontSize: 17))),
          ]),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Text('How to Play',
              style: TextStyle(
                  color: _foam, fontSize: 30, fontWeight: FontWeight.w900)),
          const SizedBox(height: 18),
          row(Icons.touch_app,
              'Ekta puddle-e tap korle ekta ripple ring bare.'),
          row(Icons.water_drop,
              '4 ring hole puddle splash kore khali hoy, pasher puddle-gulo te ring jay — chain splash!'),
          row(Icons.flag,
              'Tap sesh howar age splash target puron korun.'),
          row(Icons.lightbulb,
              'Atke gele Hint, Undo, ba rewarded ad diye +3 tap nin.'),
          const Spacer(),
          _btn('PLAY', Icons.play_arrow, () => _startLevel(_selectedLevel),
              bg: _coral, fontSize: 22),
          const SizedBox(height: 12),
          _btn('Back', Icons.arrow_back, () => _go(_Screen.home), bg: _deep),
        ]),
      ),
    );
  }

  Widget _levels() {
    final count = max(60, _unlockedLevel + 12);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Column(children: [
          Row(children: [
            IconButton(
                onPressed: () => _go(_Screen.home),
                icon: const Icon(Icons.arrow_back, color: _foam, size: 28)),
            const Text('Levels',
                style: TextStyle(
                    color: _foam, fontSize: 28, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12),
              itemCount: count,
              itemBuilder: (_, i) {
                final level = i + 1;
                final locked = level > _unlockedLevel;
                final stars = _stars[level] ?? 0;
                return InkWell(
                  onTap: locked ? null : () => _startLevel(level),
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: locked
                          ? const [Color(0xFF33506B), Color(0xFF22394F)]
                          : const [_sky, _aqua]),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                            color: Colors.black38,
                            blurRadius: 6,
                            offset: Offset(0, 3))
                      ],
                    ),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (locked)
                            const Icon(Icons.lock,
                                color: Colors.white54, size: 22)
                          else
                            Text('$level',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900)),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var s = 0; s < 3; s++)
                                  Icon(Icons.star,
                                      size: 12,
                                      color: s < stars
                                          ? _sun
                                          : Colors.white24),
                              ]),
                        ]),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _moreGamesScreen() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
        child: Column(children: [
          Row(children: [
            IconButton(
                onPressed: () => _go(_Screen.home),
                icon: const Icon(Icons.arrow_back, color: _foam, size: 28)),
            const Text('More Games',
                style: TextStyle(
                    color: _foam, fontSize: 28, fontWeight: FontWeight.w900)),
            const Spacer(),
            if (_moreGamesLoading)
              const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: _aqua)),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.78),
              itemCount: _moreGames.length,
              itemBuilder: (_, i) {
                final game = _moreGames[i];
                return InkWell(
                  onTap: () async {
                    _playSfx('click');
                    try {
                      await launchUrl(Uri.parse(game.storeUrl),
                          mode: LaunchMode.externalApplication);
                    } catch (_) {
                      _toast('Play Store khula jay ni');
                    }
                  },
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Column(children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset(game.logoAsset,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                    color: game.colors.first,
                                    child: Icon(moreGameSymbol(game),
                                        color: Colors.white, size: 44),
                                  )),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(game.name,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: _foam,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _playing() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Column(children: [
          Row(children: [
            IconButton(
                onPressed: () => setState(() => _paused = true),
                icon: const Icon(Icons.pause_circle_filled,
                    color: _foam, size: 34)),
            _chip(Icons.umbrella, 'Level $_level', _aqua),
            const Spacer(),
            _chip(Icons.star, '$_score', _sun),
          ]),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _chip(Icons.touch_app, 'Tap $_tapsLeft', _coral),
            _chip(Icons.water_drop, 'Splash $_splashes / $_target', _aqua),
            _chip(Icons.monetization_on, '$_coins', _sun),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _target == 0 ? 0 : min(1.0, _splashes / _target),
              minHeight: 12,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation(_aqua),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(child: Center(child: _boardWidget())),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _toolBtn(Icons.undo, 'Undo', _undo),
            _toolBtn(Icons.lightbulb, 'Hint', () {
              _rewarded(() {
                setState(() => _hintIndex = bestTap(_board, _size));
                _playSfx('hint');
              }, 'hint');
            }),
            _toolBtn(Icons.add_circle, '+3 Tap', () {
              _rewarded(() {
                setState(() {
                  _tapsLeft += 3;
                  if (_ended && !_won) {
                    _ended = false;
                    _secondChanceUsed = true;
                  }
                });
                _playSfx('coin');
                _armIdle();
              }, 'extra_taps');
            }),
            _toolBtn(Icons.refresh, 'Restart', () => _startLevel(_level)),
          ]),
        ]),
      ),
    );
  }

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        onPressed: onTap,
        iconSize: 28,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withOpacity(0.14),
          foregroundColor: _foam,
          minimumSize: const Size(54, 54),
        ),
        icon: Icon(icon),
      ),
      const SizedBox(height: 2),
      Text(label,
          style: const TextStyle(
              color: _foam, fontSize: 13, fontWeight: FontWeight.w700)),
    ]);
  }

  Widget _boardWidget() {
    return LayoutBuilder(builder: (context, c) {
      final side = min(c.maxWidth, c.maxHeight);
      final cell = side / _size;
      return SizedBox(
        width: side,
        height: side,
        child: Stack(children: [
          for (var i = 0; i < _board.length; i++)
            Positioned(
              left: (i % _size) * cell,
              top: (i ~/ _size) * cell,
              width: cell,
              height: cell,
              child: Padding(
                padding: EdgeInsets.all(cell * 0.045),
                child: _puddle(i, cell),
              ),
            ),
        ]),
      );
    });
  }

  Widget _puddle(int i, double cell) {
    final rings = _board[i];
    final highlighted = i == _hintIndex || i == _idleIndex;
    final splashed = i == _splashIndex;
    final colors = switch (rings) {
      0 => const [Color(0xFF2A4A66), Color(0xFF1D3850)],
      1 => const [Color(0xFF7FD4E8), Color(0xFF2E86AB)],
      2 => const [Color(0xFF4FC3E8), Color(0xFF1B6FA8)],
      _ => const [Color(0xFF2FA8E0), Color(0xFF0F4E8C)],
    };
    return GestureDetector(
      onTap: () => _tap(i),
      child: AnimatedScale(
        scale: splashed ? 1.0 : 1.0,
        duration: const Duration(milliseconds: 200),
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
                center: const Alignment(-0.35, -0.45), colors: colors),
            borderRadius: BorderRadius.all(
                Radius.elliptical(cell * 0.5, cell * 0.42)),
            border: Border.all(
                color: highlighted
                    ? _sun
                    : (rings == 3 ? _coral : Colors.white38),
                width: highlighted ? 4 : 2),
            boxShadow: [
              BoxShadow(
                  color: highlighted ? _sun.withOpacity(0.65) : Colors.black45,
                  blurRadius: highlighted ? 16 : 7,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: CustomPaint(
            painter: _RipplePainter(rings, _pulseAnim.value),
            child: Center(
              child: rings == 0
                  ? Icon(Icons.cloud_outlined,
                      color: Colors.white38, size: cell * 0.3)
                  : Text('$rings',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: cell * 0.34,
                          fontWeight: FontWeight.w900,
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 4)
                          ])),
            ),
          ),
        ),
      ),
    );
  }

  // ---------- popups ----------
  Widget _popupCard(List<Widget> children) {
    return Container(
      color: Colors.black54,
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 30),
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_deep, _ink]),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: _aqua.withOpacity(0.5), width: 2),
            boxShadow: const [
              BoxShadow(color: Colors.black87, blurRadius: 30)
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }

  Widget _pausePopup() {
    return _popupCard([
      const Text('Paused',
          style: TextStyle(
              color: _foam, fontSize: 30, fontWeight: FontWeight.w900)),
      const SizedBox(height: 16),
      _toggleRow(),
      const SizedBox(height: 20),
      _btn('Resume', Icons.play_arrow, () => setState(() => _paused = false),
          bg: _coral),
      const SizedBox(height: 12),
      _btn('Restart', Icons.refresh, () => _startLevel(_level)),
      const SizedBox(height: 12),
      _btn('Home', Icons.home, () {
        setState(() => _paused = false);
        _go(_Screen.home);
      }, bg: _deep),
    ]);
  }

  Widget _endPopup() {
    if (_won) {
      return _popupCard([
        const Icon(Icons.celebration, color: _sun, size: 54),
        const SizedBox(height: 8),
        const Text('Splash Master!',
            style: TextStyle(
                color: _foam, fontSize: 30, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var s = 0; s < 3; s++)
            Icon(Icons.star,
                size: 42, color: s < _earnedStars ? _sun : Colors.white24),
        ]),
        const SizedBox(height: 12),
        Text('Score $_score   •   +$_earnedCoins coin',
            style: const TextStyle(color: _foam, fontSize: 17)),
        const SizedBox(height: 20),
        _btn('Next Level', Icons.arrow_forward, _nextLevel, bg: _coral),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _btn('Replay', Icons.refresh, () => _startLevel(_level)),
          const SizedBox(width: 12),
          _btn('Home', Icons.home, () => _go(_Screen.home), bg: _deep),
        ]),
      ]);
    }
    return _popupCard([
      const Icon(Icons.cloud, color: _aqua, size: 54),
      const SizedBox(height: 8),
      const Text('Tap Sesh!',
          style: TextStyle(
              color: _foam, fontSize: 30, fontWeight: FontWeight.w900)),
      const SizedBox(height: 10),
      Text('Splash $_splashes / $_target  •  Score $_score',
          style: const TextStyle(color: _foam, fontSize: 17)),
      const SizedBox(height: 20),
      if (!_secondChanceUsed)
        _btn('Ad Dekhe +3 Tap', Icons.ondemand_video, () {
          _rewarded(() {
            setState(() {
              _tapsLeft += 3;
              _ended = false;
              _secondChanceUsed = true;
            });
            _armIdle();
          }, 'second_chance');
        }, bg: _coral),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _btn('Retry', Icons.refresh, () => _startLevel(_level)),
        const SizedBox(width: 12),
        _btn('Home', Icons.home, () => _go(_Screen.home), bg: _deep),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final showBanner =
        _screen == _Screen.home || _screen == _Screen.playing;
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: _RainBackground()),
        AnimatedBuilder(
          animation: _rainAnim,
          builder: (_, __) => Positioned.fill(
              child: CustomPaint(painter: _RainPainter(_rainAnim.value))),
        ),
        Column(children: [
          Expanded(
            child: switch (_screen) {
              _Screen.splash => _splash(),
              _Screen.home => _home(),
              _Screen.howTo => _howTo(),
              _Screen.levels => _levels(),
              _Screen.moreGames => _moreGamesScreen(),
              _Screen.playing => _playing(),
            },
          ),
          if (showBanner) const BannerAdBox(),
        ]),
        if (_paused && _screen == _Screen.playing) _pausePopup(),
        if (_ended && _screen == _Screen.playing) _endPopup(),
        if (_ended && _won)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _confettiAnim,
              builder: (_, __) => Positioned.fill(
                  child: CustomPaint(
                      painter: _ConfettiPainter(_confettiAnim.value))),
            ),
          ),
        if (_adBusy)
          Container(
            color: Colors.black45,
            child: const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: _aqua),
                SizedBox(height: 14),
                Text('Ad load hocche...',
                    style: TextStyle(color: _foam, fontSize: 16)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _RainBackground extends StatelessWidget {
  const _RainBackground();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1B5E7E), Color(0xFF0D2B45), Color(0xFF081E33)],
        ),
      ),
      child: Stack(children: [
        Positioned(
            top: -40,
            left: -30,
            child: Icon(Icons.cloud,
                size: 190, color: Colors.white.withOpacity(0.13))),
        Positioned(
            top: 30,
            right: -50,
            child: Icon(Icons.cloud,
                size: 230, color: Colors.white.withOpacity(0.10))),
        Positioned(
            bottom: -60,
            left: 40,
            child: Icon(Icons.umbrella,
                size: 170, color: _coral.withOpacity(0.16))),
      ]),
    );
  }
}

class _RainPainter extends CustomPainter {
  _RainPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.35)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final rng = Random(7);
    for (var i = 0; i < 70; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.6 + rng.nextDouble() * 0.7;
      final y = ((rng.nextDouble() + t * speed) % 1.0) * size.height;
      canvas.drawLine(Offset(x, y), Offset(x - 4, y + 16), paint);
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.t != t;
}

class _RipplePainter extends CustomPainter {
  _RipplePainter(this.rings, this.pulse);
  final int rings;
  final double pulse;
  @override
  void paint(Canvas canvas, Size size) {
    if (rings == 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    for (var r = 1; r <= rings; r++) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white.withOpacity(0.75 - r * 0.14);
      final w = size.width * (0.24 + r * 0.19) * (0.97 + pulse * 0.05);
      canvas.drawOval(
          Rect.fromCenter(center: center, width: w, height: w * 0.72), paint);
    }
    // gloss highlight
    final gloss = Paint()..color = Colors.white.withOpacity(0.35);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(size.width * 0.34, size.height * 0.3),
            width: size.width * 0.34,
            height: size.height * 0.16),
        gloss);
  }

  @override
  bool shouldRepaint(_RipplePainter old) =>
      old.rings != rings || old.pulse != pulse;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    if (t == 0 || t >= 1) return;
    const colors = [_aqua, _sun, _coral, _foam, _sky];
    final rng = Random(11);
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final y = (rng.nextDouble() * 0.4 + t * (0.7 + rng.nextDouble() * 0.5)) *
          size.height;
      final paint = Paint()..color = colors[i % colors.length];
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 6 + i);
      canvas.drawRect(const Rect.fromLTWH(-4, -2.5, 8, 5), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
